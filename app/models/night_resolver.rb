# Resolves a night from GM-entered targets: records the active night
# roles' NightActions, then applies them via each role's resolve_night
# hook, in night_priority order (protections before kills). Group roles
# get one collective action; independent roles (Doctor) one per living
# holder. Runs synchronously in the GM's request so results are visible
# immediately.
class NightResolver
  Result = Struct.new(:ok, :error, keyword_init: true)

  def initialize(game)
    @game = game
  end

  # targets: one entry per active night role — { role_key => player_id or
  # blank }, except independent roles take a per-actor hash:
  # { role_key => { actor_player_id => player_id or blank } }
  def resolve!(targets)
    return Result.new(ok: false, error: I18n.t("resolvers.night.not_night_phase")) unless @game.night?

    Game.transaction do
      # A reopened night keeps its recorded actions so the form comes back
      # pre-filled (PhaseReopener); resubmitting replaces them wholesale.
      # A fresh night has none, so this is a no-op.
      @game.night_actions.where(day_number: @game.day_number).delete_all
      actions = record_actions(targets)
      log_gm_summary(actions)
      apply_actions(actions)
      # Win checks wait for the dawn→day advance so the GM announces the
      # night's results before anything (including a game end) goes public.
      @game.update!(status: :dawn)
    end

    Result.new(ok: true)
  end

  private

  # Returns [role, action] pairs — a role appears once per recorded action.
  def record_actions(targets)
    @game.active_night_roles.flat_map do |role|
      if role.independent_actors?
        actor_targets = targets[role.key] || {}
        @game.players.alive.where(role_key: role.key).map do |actor|
          [ role, record_action(role, actor, actor_targets[actor.id.to_s]) ]
        end
      else
        # A random living holder carries out the group's action, so actor
        # punishments (Bomb/Grandma blasts, the Veteran's beating) land on
        # any member of the group, not always the lowest-seated one.
        actor = @game.players.alive.where(role_key: role.key).sample
        [ [ role, record_action(role, actor, targets[role.key]) ] ]
      end
    end
  end

  def record_action(role, actor, target_id)
    target_id = target_id.presence
    @game.night_actions.create!(
      day_number: @game.day_number,
      actor_player: actor,
      action_type: role.night_action_type,
      target_player: target_id && @game.players.alive.find(target_id)
    )
  end

  def apply_actions(actions)
    night = Roles::NightContext.new(@game)
    # In night_priority order too, then seat order: a silenced player's
    # action must be stopped before anyone they visit reacts to it, however
    # the table is seated. (sort_by alone doesn't keep ties in order.)
    interceptors = @game.roles_in_play.sort_by.with_index { |role, index| [ role.night_priority, index ] }
    actions.sort_by.with_index { |(role, _), index| [ role.night_priority, index ] }.each do |role, action|
      # Past the protection band every save is in: apply any kills held
      # back for it (e.g. Grandma shooting a pre-protection visitor).
      night.protections_settled! if role.night_priority > Roles::Base::PROTECTION_PRIORITY
      next if interceptors.any? { |r| r.intercept_night_action(night, action) }

      role.resolve_night(night, action)
    end
    night.protections_settled!

    # Who a protection saved, for the GM alone: some tables announce saves,
    # some don't, so the public news never says (events.player_saved
    # reads like a quiet night). The dawn screen shows these to the GM.
    night.saved.each do |player|
      @game.log_event!(event_type: "saved", description: @game.t("events.saved_private", name: player.name), public: false)
    end
    night.protected_in_vain.each do |player|
      @game.log_event!(event_type: "protected", description: @game.t("events.protected_private", name: player.name), public: false)
    end

    # No role logged a death: tell the town the night was survivable.
    if night.quiet?
      key = night.kill_blocked? ? "player_saved" : "quiet_night"
      @game.log_event!(event_type: key, description: @game.t("events.#{key}"), public: true)
    end
  end

  def log_gm_summary(actions)
    @game.log_event!(
      event_type: "night_actions",
      description: actions.map { |role, action| role.night_summary(@game, action) }.join(" "),
      public: false
    )
  end
end
