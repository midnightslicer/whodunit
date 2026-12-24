module Roles
  # Punches one player each night. A punched player can't speak during the
  # following day and voting, but may still vote (by pointing). The effect
  # lasts one day; it's derived from the recorded punch action, so
  # reopening the night undoes it automatically.
  class Boxer < Base
    def self.team = :town
    def self.night_action_type = "punch"
    def self.night_priority = 90 # after kills: punching a corpse announces nothing

    def self.resolve_night(night, action)
      target = action.target_player
      return if target.nil? || !target.reload.alive?

      # GM-only: the public just sees a generic "Silenced" badge, never the
      # cause — an explained badge would let the town tell a punch apart
      # from a Veteran beating (which only mafia can receive).
      night.game.log_event!(
        event_type: "player_punched",
        description: night.game.t("roles.boxer.punched_announcement", name: target.name),
        public: false
      )
    end

    def self.status_effects(game)
      # The recorded action alone isn't enough: an intercepted punch (the
      # Boxer silenced, or shot visiting Grandma) is recorded but never
      # lands, so also require the night's punch event.
      return {} unless game.game_events.exists?(event_type: "player_punched", day_number: game.day_number)

      game.night_actions.where(day_number: game.day_number, action_type: night_action_type)
        .pluck(:target_player_id).compact.index_with { [ :silenced ] }
    end
  end
end
