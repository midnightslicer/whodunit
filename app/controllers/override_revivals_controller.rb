# GM manual override: bring an eliminated player back to life outside
# the normal flow (mis-recorded death, house rule). No explanation is
# recorded — the player simply becomes alive again.
class OverrideRevivalsController < GmController
  def create
    game = current_user.games.find(params[:game_id])

    unless game.night? || game.dawn? || game.day? || game.voting?
      redirect_to game, alert: t("flash.override_revivals.active_only")
      return
    end

    player = game.players.eliminated.find_by(id: params[:player_id])
    unless player
      redirect_to game, alert: t("flash.override_revivals.pick_eliminated")
      return
    end

    Game.transaction do
      # Killed tonight and not announced yet: coming back is tonight's news
      # too, so it stays off the TV until the day starts, like the death.
      phase = game.publicly_alive?(player) ? "night" : game.status
      player.revive!
      game.log_event!(event_type: "player_revived",
        description: game.t("events.gm_revived", name: player.name), public: true, phase: phase)
      GameOutcome.check!(game)
    end

    redirect_to game, notice: t("flash.override_revivals.revived", name: player.name)
  end
end
