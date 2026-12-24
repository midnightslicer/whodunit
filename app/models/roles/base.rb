module Roles
  # Superclass for all roles. A role is a stateless class (never
  # instantiated); Player#role_key points at its REGISTRY entry.
  #
  # To add a role, subclass Base in its own file under app/models/roles/,
  # override only the hooks it needs, and list it in Roles::REGISTRY.
  # See docs/adding-a-role.md for the full walkthrough.
  class Base
    # Derived from the class name: Roles::Boxer -> "boxer". Used as the
    # Player#role_key value and the i18n scope (roles.<key>.*).
    def self.key = name.demodulize.underscore

    # :town, :mafia, or :neutral. Drives Mafia parity counts, town's win
    # check, and the final reveal screen.
    def self.team = raise NotImplementedError

    # --- Night action -------------------------------------------------

    # Non-nil marks the role as acting at night: the GM night form shows a
    # target prompt, and the choice is recorded as a NightAction with this
    # action_type. The value is also how other code finds the action (e.g.
    # status_effects looking up "punch" actions).
    def self.night_action_type = nil
    def self.has_night_action? = !night_action_type.nil?

    # Whether the night action can still be used (e.g. one-shot abilities
    # with ammo left, like the Vigilante's bullet). When false the GM night
    # form skips the prompt and no NightAction is recorded that night.
    def self.night_action_available?(game) = true

    # Group roles (the default) share one collective action per night —
    # the mafia's single kill — carried out by a random living holder.
    # Independent roles act solo: every living holder gets their own
    # prompt on the GM night form and their own NightAction, so two
    # Doctors can protect two different people.
    def self.independent_actors? = false

    # Order resolve_night hooks run in (lower first). Convention:
    # PROTECTION_PRIORITY (10) protections, 50 kills, 90
    # after-the-dust-settles effects. Pick a distinct number when order
    # relative to another role matters. NightResolver holds back kills
    # triggered at or below PROTECTION_PRIORITY until the whole
    # protection band has resolved, so protections apply to them too.
    PROTECTION_PRIORITY = 10
    def self.night_priority = 50

    # Applies this role's recorded action. `night` is the shared
    # Roles::NightContext (kills, protections, what happened so far);
    # `action` is this role's NightAction (target may be nil). Log public
    # announcements from here via night.game.log_event!.
    def self.resolve_night(night, action) = nil

    # Chance to react to another role's action before it resolves; called
    # for every role in play (even ones without night actions) as each
    # action comes up. Return true to cancel the action — the reacting
    # role handles all consequences itself (e.g. Grandma shooting the
    # visitor). Night-scoped scratch state goes in night.memo.
    def self.intercept_night_action(night, action) = false

    # GM-only event-log line describing the recorded action.
    def self.night_summary(game, action)
      target = action&.target_player
      target ? game.t("roles.#{key}.summary", name: target.name) : game.t("roles.#{key}.summary_none")
    end

    # --- Ongoing effects and endings ----------------------------------

    # Effect keys this role currently inflicts, by the id of the player who
    # has them: { player_id => [ :silenced ] } (any player, not just holders
    # of this role). Asked once for the whole table, so answer with one query,
    # not one per player. Rendered as badges on the live page, GM roster, and
    # voting form via t("effects.<key>"). Report the effect for the whole day
    # it applies to — Player hides it until the night's results are
    # announced, and drops it for the dead.
    def self.status_effects(game) = {}

    # Once-per-game powers (Vigilante bullet, Grandma shell, Mayor decree)
    # expose a key here — the label lives at abilities.<key> — so the GM
    # roster can badge holders and the GM override menu can restore a
    # spent use. "Spent" stays derived from the recorded actions/votes;
    # Player#ability_restores offsets that count, refunding one use per
    # restore without rewriting history (so reopen-refunds still work).
    def self.one_use_ability = nil
    def self.one_use_available?(game, player) = true

    # Solo/team win check, evaluated by GameOutcome after each public state
    # change. Neutral-team winners are recorded under the role's key (add a
    # winners.<key> locale entry); town/mafia wins under the team name.
    def self.win_condition_met?(game) = false

    # Hook for special death effects; runs after the player is eliminated.
    def self.on_death(game, player) = nil

    # This role's share of Roles.suggested_distribution for a table of
    # `player_count`. Townsperson is the filler: leftover seats go to it.
    def self.suggested_count(player_count) = 0

    # --- Presentation -------------------------------------------------

    # Words come from the game (Game#t): werewolf and mafia games name
    # every role differently.
    def self.display_name(game) = game.t("roles.#{key}.name")
    def self.night_prompt(game) = has_night_action? ? game.t("roles.#{key}.night_prompt") : nil
    # The rules on a player's own card (plays/_card): what they do, how
    # they win.
    def self.rules(game) = game.t("roles.#{key}.rules")
    # What they do in one line, for the cheatsheet (games/_cheatsheet).
    def self.short(game) = game.t("roles.#{key}.short")
  end
end
