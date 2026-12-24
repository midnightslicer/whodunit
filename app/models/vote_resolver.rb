# Resolves the day vote: one ballot per living player. A ballot names a
# living player (anyone, themselves included) or Skip; a ballot left empty
# counts as Skip too, like in Among Us. Skip is counted like a candidate:
# the player with the most votes goes out only if they have more votes
# than Skip. Skip winning, or tying for the most, means no one goes out,
# and so does a tie between players. House rule: a Jester voted out wins
# solo (GameOutcome).
#
# A living Mayor with their once-per-game decree still available may
# invoke it (ballots["mayor_decree"]): their target is eliminated
# regardless of the tally. A decree on a Skip ballot falls through to
# the normal tally and doesn't spend the power.
class VoteResolver
  Result = Struct.new(:ok, :error, keyword_init: true)

  def initialize(game)
    @game = game
  end

  # ballots: { voter_player_id => target_player_id or "skip"/blank },
  # plus an optional "mayor_decree" flag.
  def resolve!(ballots)
    return Result.new(ok: false, error: I18n.t("resolvers.vote.not_voting_phase")) unless @game.voting?

    Game.transaction do
      record_votes(ballots)
      eliminate_decree_target || eliminate_majority_target
      GameOutcome.check!(@game)
      unless @game.completed?
        # GM silence overrides last one day, like the role effects they patch.
        @game.players.where.not(silence_override: nil).update_all(silence_override: nil)
        @game.update!(status: :night, day_number: @game.day_number + 1)
      end
    end

    Result.new(ok: true)
  end

  private

  def record_votes(ballots)
    # A reopened voting phase keeps its vote rows so the form comes back
    # pre-filled (PhaseReopener); resubmitting replaces them wholesale.
    # A fresh vote has none, so this is a no-op.
    @game.votes.where(day_number: @game.day_number).delete_all
    decree_invoked = ballots["mayor_decree"].present? && Roles::Mayor.decree_available?(@game)
    living = @game.players.alive.index_by(&:id)
    # One insert for the whole table. Nothing for Vote's validations to catch:
    # one ballot per living voter, and the day's old ones are gone.
    votes = living.values.map do |voter|
      target_id = ballots[voter.id.to_s].presence
      # A name that isn't a living player (gone since the form loaded) is a skip.
      target = target_id && living[target_id.to_i]
      { day_number: @game.day_number, voter_player_id: voter.id, target_player_id: target&.id,
        mayor_decree: decree_invoked && voter.role_key == Roles::Mayor.key && target.present? }
    end
    @game.votes.insert_all!(votes) if votes.any?
  end

  def eliminate_decree_target
    victim = @game.votes.find_by(day_number: @game.day_number, mayor_decree: true)&.target_player
    return false unless victim

    victim.eliminate!(how: "day_vote")
    @game.log_event!(
      event_type: "player_died",
      description: decree_announcement(victim),
      public: true
    )
    true
  end

  def eliminate_majority_target
    ballots = @game.votes.where(day_number: @game.day_number)
    tally = ballots.where.not(target_player_id: nil).group(:target_player_id).count
    skips = ballots.where(target_player_id: nil).count

    if tally.empty?
      @game.log_event!(event_type: "no_elimination", description: @game.t("events.no_decision"), public: true)
      return
    end

    top_count = tally.values.max
    leaders = tally.select { |_, count| count == top_count }.keys

    # Skip level with the leader is a tie (no one goes out), not a win for Skip.
    if skips > top_count
      @game.log_event!(event_type: "no_elimination", description: @game.t("events.skipped", count: skips), public: true)
      return
    end

    if leaders.size > 1 || skips == top_count
      @game.log_event!(event_type: "no_elimination", description: @game.t("events.tie"), public: true)
      return
    end

    victim = @game.players.find(leaders.first)
    victim.eliminate!(how: "day_vote")
    @game.log_event!(
      event_type: "player_died",
      description: elimination_announcement(victim, top_count),
      public: true
    )
  end

  def elimination_announcement(player, count)
    with_role_reveal(@game.t("events.voted_out", name: player.name, count: count), player)
  end

  def decree_announcement(player)
    with_role_reveal(@game.t("roles.mayor.decree_announcement", name: player.name), player)
  end

  def with_role_reveal(base, player)
    # Both eliminations here are day votes, so on_death and on_vote reveal.
    base += " #{@game.t('events.role_reveal', role: player.role_name)}" unless @game.role_reveal_never?
    base
  end
end
