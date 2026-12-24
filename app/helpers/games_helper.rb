module GamesHelper
  # Player#role_effects and #status_effects for a page that shows the whole
  # table: what the roles inflict is worked out once per render.
  def role_effects(player) = player.role_effects(inflicted_effects(player.game))

  def status_effects(player)
    player.game.effects_public? ? role_effects(player) : []
  end

  # Everything that has happened in a game, oldest first (the GM's page only:
  # most of it is secret).
  def game_log(game)
    (@game_logs ||= {})[game.id] ||= game.game_events.chronological.to_a
  end

  # Soft warnings only: the GM can house-rule any deal they like.
  def role_setup_warnings(game)
    players = game.players.to_a
    return [] if players.empty? || players.any? { |p| p.role_key.nil? }

    evil = players.count { |p| p.role_class.team == :mafia }
    warnings = []
    warnings << game.t("setup_warnings.no_mafia") if evil.zero?
    warnings << game.t("setup_warnings.mafia_majority", count: evil) if evil.positive? && evil >= players.count - evil
    warnings
  end

  private

  def inflicted_effects(game)
    (@inflicted_effects ||= {})[game.id] ||= game.inflicted_effects
  end
end
