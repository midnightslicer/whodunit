module Roles
  # Does nothing at night — but keeps a one-shot shotgun by the door. The
  # first player to visit her (target her with any night action, friend or
  # foe) gets shot: they die a normal night kill and their action is
  # cancelled. The shot respects Doctor protection (a protected visitor
  # survives, but their action is still interrupted and the shell is
  # spent). Once fired she's an ordinary townsperson.
  #
  # "Spent" is derived from the record: an earlier night when she had a
  # visitor and the shotgun fired (its GM-only event, which reopening the
  # night purges, so that reloads it). Visits that didn't set it off (the
  # visitor was silenced first, or it was already empty) don't count, so
  # one GM restore (ability_restores, see Base.one_use_ability) always
  # hands back one shell. A second visitor on the same night finds it empty.
  class Grandma < Base
    def self.team = :town
    def self.one_use_ability = :shot

    def self.intercept_night_action(night, action)
      grandma = action.target_player
      return false unless grandma&.role_key == key && grandma.reload.alive?
      return false unless shotgun_loaded?(night, grandma)

      night.memo[[ :shotgun_fired, grandma.id ]] = true
      night.game.log_event!(
        event_type: "shotgun_fired",
        description: night.game.t("roles.grandma.shot_visitor", grandma: grandma.name, visitor: action.actor_player.name),
        public: false
      )
      night.kill(action.actor_player)
      true
    end

    def self.shotgun_loaded?(night, grandma)
      return false if night.memo[[ :shotgun_fired, grandma.id ]]

      one_use_available?(night.game, grandma)
    end

    def self.one_use_available?(game, grandma)
      fired_on = game.game_events.where(event_type: "shotgun_fired").where("day_number < ?", game.day_number).select(:day_number)
      shots = game.night_actions.where(target_player: grandma, day_number: fired_on).distinct.count(:day_number)
      shots <= grandma.ability_restores
    end
  end
end
