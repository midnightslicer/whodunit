module Roles
  # Shared state threaded through the roles' resolve_night hooks while
  # NightResolver applies a night. Roles interact through it (a Doctor
  # protection blocks a Mafia kill) instead of knowing about each other.
  class NightContext
    # saved: players a kill was aimed at but a protection stopped. Only the
    # GM hears who (NightResolver logs it privately).
    attr_reader :game, :deaths, :saved

    def initialize(game)
      @game = game
      @protected = []
      @deaths = []
      @kill_blocked = false
      @saved = []
      @protections_settled = false
      @pending_kills = []
    end

    # Marks a player as protected from kills for the rest of the night.
    # Protection roles must resolve within the protection band
    # (night_priority <= Roles::Base::PROTECTION_PRIORITY).
    def protect(player)
      @protected |= [ player ] if player
    end

    # Protected players nobody attacked, for the GM's dawn notes. Only
    # protections that really landed: a silenced Doctor's isn't here.
    def protected_in_vain
      (@protected - @saved).reject { |player| @deaths.include?(player) }
    end

    def protected?(player) = @protected.include?(player)

    # Kills the target unless protected, logging the public death
    # announcement. A nil target is a no-op. Kills requested before the
    # protection band has resolved (Grandma shooting a pre-protection
    # visitor like the Silencer) are held until protections_settled!, so
    # a Doctor's save still counts; after that they apply immediately, so
    # a player killed mid-night is dead for every later hook.
    def kill(player, how: "night_kill")
      return if player.nil?
      return @pending_kills << [ player, how ] unless @protections_settled

      apply_kill(player, how)
    end

    # Called by NightResolver once every protection has resolved: flushes
    # the held-back kills through the normal protection check.
    def protections_settled!
      return if @protections_settled

      @protections_settled = true
      @pending_kills.each { |player, how| apply_kill(player, how) }
    end

    def kill_blocked? = @kill_blocked
    def quiet? = @deaths.empty?

    # Scratch space for roles that need state across hook calls within one
    # night (e.g. Grandma marking her one-shot shotgun as fired). Keyed by
    # convention as [:your_key, player_id].
    def memo = @memo ||= {}

    private

    def apply_kill(player, how)
      # Two killers can pick the same person (the Mafia and the Vigilante):
      # they die, and are announced, once.
      return if @deaths.include?(player)

      if protected?(player)
        @kill_blocked = true
        @saved << player unless @saved.include?(player)
        return
      end

      player.eliminate!(how: how)
      @deaths << player
      @game.log_event!(event_type: "player_died", description: death_announcement(player), public: true)
    end

    def death_announcement(player)
      base = @game.t("events.found_dead", name: player.name)
      base += " #{@game.t('events.role_reveal', role: player.role_name)}" if @game.reveal_role_on_night_kill?
      base
    end
  end
end
