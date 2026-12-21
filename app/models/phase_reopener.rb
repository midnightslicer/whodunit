# GM escape hatch for typos: reopens the most recently resolved phase,
# reviving its eliminations and purging everything the resolver derived
# from its inputs (deaths, announcements, events). The raw inputs — the
# phase's NightActions or Votes — are kept so the reopened form comes
# back pre-filled and the GM only fixes the one wrong entry; the
# resolvers replace them wholesale on resubmit.
class PhaseReopener
  Result = Struct.new(:ok, :error, :reopened, keyword_init: true)

  def initialize(game)
    @game = game
  end

  def reopen!
    case @game.status
    when "dawn", "day" then reopen_night
    when "voting" then back_to_day
    when "night" then reopen_previous_voting
    when "completed" then reopen_from_completed
    else Result.new(ok: false, error: I18n.t("resolvers.reopen.nothing_during_setup"))
    end
  end

  private

  def reopen_night(day = @game.day_number)
    Game.transaction do
      revive(day, "night_kill")
      purge_events(day, "night")
      @game.update!(status: :night, day_number: day, winning_team: nil)
    end
    Result.new(ok: true, reopened: I18n.t("resolvers.reopen.night_name", day: day))
  end

  def back_to_day
    @game.update!(status: :day)
    Result.new(ok: true, reopened: I18n.t("resolvers.reopen.day_name", day: @game.day_number))
  end

  def reopen_previous_voting(day = @game.day_number - 1)
    return Result.new(ok: false, error: I18n.t("resolvers.reopen.night_one")) if day < 1

    Game.transaction do
      revive(day, "day_vote")
      purge_events(day, "voting")
      @game.update!(status: :voting, day_number: day, winning_team: nil)
    end
    Result.new(ok: true, reopened: I18n.t("resolvers.reopen.voting_name", day: day))
  end

  def reopen_from_completed
    # Only one game may be in play (Game#only_one_active_game_per_user).
    if @game.user.games.active.exists?
      return Result.new(ok: false, error: I18n.t("resolvers.reopen.another_active"))
    end

    Game.transaction { unwind_ending }
  end

  def unwind_ending
    ended = @game.game_events.where(event_type: "game_ended").order(:id).last
    ended&.destroy

    case ended&.phase
    when "night", "dawn" then reopen_night
    when "day"
      # Only a manual GM ending can land here: natural wins happen at
      # night or vote resolution. Nothing was eliminated, so just resume.
      @game.update!(status: :day, winning_team: nil)
      Result.new(ok: true, reopened: I18n.t("resolvers.reopen.day_name", day: @game.day_number))
    when "voting"
      Game.transaction do
        revive(@game.day_number, "day_vote")
        purge_events(@game.day_number, "voting")
        @game.update!(status: :voting, winning_team: nil)
      end
      Result.new(ok: true, reopened: I18n.t("resolvers.reopen.voting_name", day: @game.day_number))
    else
      Result.new(ok: false, error: I18n.t("resolvers.reopen.unknown_ending"))
    end
  end

  def revive(day, how)
    @game.players.where(eliminated_on_day: day, eliminated_how: how).find_each(&:revive!)
  end

  def purge_events(day, phase)
    @game.game_events.where(day_number: day, phase: phase)
      .where.not(event_type: "game_started").delete_all
  end
end
