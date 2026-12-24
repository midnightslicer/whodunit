module Roles
  # Passive town role that defends itself when the mafia come knocking: a
  # mafia night kill targeting the Veteran fails (no death, no
  # announcement of one), and the attacker is left too beaten up to speak
  # during the following day and voting — a generic "Silenced" badge, same
  # as the Boxer's punch. The badge and the defense event stay unexplained
  # publicly: only mafia can be beaten by the Veteran, so naming the cause
  # would out the attacker.
  #
  # Both the failed kill and the beating are derived from the recorded
  # mafia kill NightAction plus the night's veteran_defense event, so the
  # effect wears off by itself next night and reopening the night (which
  # purges the event but keeps the action to pre-fill the form) undoes
  # everything with no extra state.
  class Veteran < Base
    def self.team = :town

    def self.intercept_night_action(night, action)
      return false unless action.action_type == Mafia.night_action_type

      veteran = action.target_player
      return false unless veteran&.role_key == key && veteran.reload.alive?

      night.game.log_event!(
        event_type: "veteran_defense",
        description: night.game.t("roles.veteran.defense_announcement"),
        public: false
      )
      true
    end

    def self.status_effects(game)
      # The recorded action alone isn't enough: a reopened night keeps its
      # actions for the pre-filled form but purges its events, so the
      # beating only shows once the night's defense actually resolved —
      # same pattern as the Boxer's punch.
      return {} unless game.game_events.exists?(event_type: "veteran_defense", day_number: game.day_number)

      game.night_actions.where(day_number: game.day_number, action_type: Mafia.night_action_type)
        .joins(:target_player).where(players: { role_key: key })
        .pluck(:actor_player_id).index_with { [ :silenced ] }
    end
  end
end
