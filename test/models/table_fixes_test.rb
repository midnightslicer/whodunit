require "test_helper"

# The bugs found playing Mafia, each pinned down: Skip counts (an empty
# ballot is a Skip), people can vote for themselves, the night calls roles
# in a fixed order, and seats follow the table.
class TableFixesTest < ActiveSupport::TestCase
  setup do
    @game = users(:gm).games.create!(name: "Fixes", status: :voting, day_number: 1, flavor: "werewolf")
    @players = %w[townsperson townsperson townsperson mafia doctor townsperson townsperson townsperson].each_with_index.map do |role, index|
      @game.players.create!(name: "P#{index + 1}", seat_number: index + 1, role_key: role)
    end
  end

  def vote!(ballots)
    VoteResolver.new(@game).resolve!(ballots.transform_keys { |p| p.id.to_s }.transform_values { |t| t&.id&.to_s.to_s })
  end

  test "Skip beats a smaller pile of votes: 3 for one person, 5 left empty, nobody goes out" do
    sam = @players[0]
    result = vote!(@players[1..3].index_with { sam })

    assert result.ok
    assert sam.reload.alive?, "5 skips (empty ballots) beat 3 votes"
    event = @game.game_events.order(:id).last
    assert_equal "no_elimination", event.event_type
    assert_equal "Skip won with 5 votes. No one was voted out.", event.description
    assert_equal 5, @game.votes.where(day_number: 1, target_player_id: nil).count, "every empty ballot was recorded as a Skip"
  end

  test "a tie between Skip and a person means nobody goes out" do
    sam = @players[0]
    vote!(@players[0..3].index_with { sam })
    assert sam.reload.alive?, "4 votes against 4 skips is a tie"
    event = @game.game_events.where(event_type: "no_elimination").last
    assert_equal "The vote was a tie. No one was voted out.", event.description, "a tie, not a win for Skip"
  end

  test "more votes than Skip puts them out" do
    sam = @players[0]
    vote!(@players[0..4].index_with { sam })
    assert_not sam.reload.alive?
    assert_equal "day_vote", sam.eliminated_how
  end

  test "anyone can vote for themselves, and it counts" do
    sam = @players[0]
    vote!(@players[0..4].index_with { sam }) # Sam's own ballot is one of the five

    assert_equal sam, @game.votes.find_by(voter_player: sam).target_player
    assert_not sam.reload.alive?, "5 votes, Sam's own among them, beat 3 skips"
  end

  test "the night calls roles in the role list's order, whoever sits where" do
    @game.update!(status: :completed)
    game = users(:gm).games.create!(name: "Order", status: :night, day_number: 1, flavor: "werewolf")
    %w[silencer investigator boxer doctor mafia townsperson townsperson].each_with_index do |role, index|
      game.players.create!(name: "N#{index}", seat_number: index + 1, role_key: role)
    end
    expected = %w[mafia doctor investigator boxer silencer]
    assert_equal expected, game.active_night_roles.map(&:key)

    game.arrange_seats!(game.players.reverse.map(&:id))
    game.players.find_by(role_key: "boxer").update!(alive: false, eliminated_how: "day_vote", eliminated_on_day: 1)
    assert_equal expected - [ "boxer" ], game.reload.active_night_roles.map(&:key), "same order after reseating and a death"
  end

  test "seats can be put in table order, and anyone left out keeps their place after" do
    game = users(:gm).games.create!(name: "Seats", flavor: "werewolf")
    a, b, c, d = %w[A B C D].map { |name| game.players.create!(name: name) }
    assert_equal [ 1, 2, 3, 4 ], [ a, b, c, d ].map { |p| p.reload.seat_number }

    game.arrange_seats!([ c.id, a.id ])
    assert_equal %w[C A B D], game.players.reload.map(&:name)
    assert_equal [ 1, 2, 3, 4 ], game.players.map(&:seat_number)
  end

  test "seat order ignores players from another game" do
    game = users(:gm).games.create!(name: "Seats", flavor: "werewolf")
    a, b = %w[A B].map { |name| game.players.create!(name: name) }
    game.arrange_seats!([ @players.first.id, b.id, a.id ])
    assert_equal %w[B A], game.players.reload.map(&:name)
    assert_equal 1, @players.first.reload.seat_number
  end

  test "silenced twice in one night (punched, and beaten by the Veteran) is one badge" do
    game = users(:outsider).games.create!(name: "Twice", flavor: "mafia", status: :day, day_number: 1)
    mafia, boxer, veteran = %w[mafia boxer veteran].map { |role| game.players.create!(name: role, role_key: role) }
    game.night_actions.create!(day_number: 1, actor_player: mafia, action_type: "kill", target_player: veteran)
    game.night_actions.create!(day_number: 1, actor_player: boxer, action_type: "punch", target_player: mafia)
    %w[player_punched veteran_defense].each { |type| game.log_event!(event_type: type, description: type) }

    assert_equal [ :silenced ], mafia.status_effects
    assert_empty boxer.status_effects
    assert_empty veteran.status_effects
  end
end
