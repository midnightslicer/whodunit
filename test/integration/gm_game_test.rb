require "test_helper"

# The GM's side, on their phone: making a game, Werewolf or Mafia, seats,
# the night screen and the vote. Another GM's games are a 404.
class GmGameTest < ActionDispatch::IntegrationTest
  setup do
    @gm = users(:gm)
    sign_in @gm
  end

  test "a new game is Werewolf or Mafia, and the words follow" do
    get new_game_path
    assert_select "input[type=radio][name='game[flavor]'][value=werewolf][checked]"
    assert_select "input[type=radio][name='game[flavor]'][value=mafia]"

    post games_path, params: { game: { name: "Old school", flavor: "mafia", role_reveal: "never" } }
    game = @gm.games.order(:id).last
    assert_equal "mafia", game.flavor
    %w[A B C D E].each { |name| game.players.create!(name: name) }

    get game_path(game)
    assert_select ".deck-role-name", text: /Investigator/
    assert_select ".deck-role-name", text: /Seer/, count: 0

    patch game_path(game), params: { game: { flavor: "werewolf" } }
    get game_path(game)
    assert_select ".deck-role-name", text: /Seer/
  end

  test "the flavor is fixed once the game starts" do
    game = games(:weeknight)
    %w[A B C].each { |name| game.players.create!(name: name, role_key: "townsperson") }
    post game_start_path(game)
    assert game.reload.night?

    patch game_path(game), params: { game: { flavor: "mafia" } }
    assert_equal "werewolf", game.reload.flavor
    get edit_game_path(game)
    assert_select "input[name='game[flavor]']", 0
  end

  test "people join from the GM's phone too, and can be put in seat order" do
    game = games(:weeknight)
    %w[Ana Ben Cleo].each { |name| post game_players_path(game), params: { player: { name: name } } }
    ana, ben, cleo = game.players.order(:seat_number).to_a
    assert_equal %w[Ana Ben Cleo], [ ana, ben, cleo ].map(&:name)

    get game_path(game)
    assert_select ".seat-list[data-controller=sortable] .seat-row", 3
    assert_select "button[data-action='seat-tap#start']"

    # The tap-in-order form (order[]) and the drag (ids[], JSON) both work.
    patch game_seating_path(game), params: { order: [ cleo.id, ana.id, ben.id ] }
    assert_redirected_to game_path(game)
    assert_equal %w[Cleo Ana Ben], game.players.reload.map(&:name)

    patch game_seating_path(game), params: { ids: [ ben.id, cleo.id, ana.id ] }, as: :json
    assert_response :success
    assert_equal %w[Ben Cleo Ana], game.players.reload.map(&:name)

    get tv_path("grace")
    assert_equal %w[Ben Cleo Ana], css_select(".tv-player-name").map(&:text)
  end

  test "the night screen tells a role voted out from one killed at night, and keeps its place" do
    game = @gm.games.create!(name: "Night", flavor: "werewolf", status: :night, day_number: 3, role_reveal: "on_vote")
    game.players.create!(name: "Wolf", role_key: "mafia")
    game.players.create!(name: "Dora", role_key: "doctor", alive: false, eliminated_how: "day_vote", eliminated_on_day: 2)
    game.players.create!(name: "Ivo", role_key: "investigator", alive: false, eliminated_how: "night_kill", eliminated_on_day: 1)
    game.players.create!(name: "Tess", role_key: "townsperson")
    game.players.create!(name: "Tom", role_key: "townsperson")

    get game_path(game)
    assert_response :success
    assert_select ".night-note.is-skip", text: /Dora was voted out on day 2\..*Everyone saw their role.*/m
    assert_select ".night-note.is-skip", text: /Skip this one/
    assert_select ".night-note.is-call.team-town", text: /Ivo was killed on night 1\..*keep calling it/m
    assert_select ".night-note.is-call", text: /Call it anyway/

    order = css_select(".night-prompt .night-role, .night-note .night-role").map { |node| node.text.strip }
    assert_equal %w[Werewolf Healer Seer], order, "the role list's order, alive or not"
    assert_select ".night-prompt .target-tile input[type=radio]", 3 + 1 # Wolf, Tess and Tom, and No one
  end

  test "dawn tells the GM alone who was saved, who was protected for nothing, and who can't speak" do
    game = @gm.games.create!(name: "Dawn", flavor: "werewolf", status: :night, day_number: 1)
    wolf = game.players.create!(name: "Wolf", role_key: "mafia")
    healer = game.players.create!(name: "Hana", role_key: "doctor")
    levi = game.players.create!(name: "Levi", role_key: "townsperson")
    game.players.create!(name: "Tess", role_key: "townsperson")
    game.players.create!(name: "Tom", role_key: "townsperson")

    post game_night_resolution_path(game), params: { targets: { "mafia" => levi.id, "doctor" => { healer.id => levi.id } } }
    follow_redirect!
    assert_select ".announce-card .announcement", text: game.t("events.quiet_night")
    assert_select ".gm-notes .gm-notes-label", text: /Only you see this/
    assert_select ".gm-notes .gm-note.is-save", text: /Levi was attacked, but protected\. Tell the table if your house rules announce saves\./
    assert_select ".gm-notes .gm-note", count: 1
    assert_no_match(/lucky/i, response.body)

    # Nothing about the save reaches the TV.
    get tv_path(@gm.username)
    assert_no_match(/Levi was attacked|protected/i, response.body)

    # A protection with no attack is its own note.
    PhaseReopener.new(game.reload).reopen!
    post game_night_resolution_path(game), params: { targets: { "mafia" => "", "doctor" => { healer.id => wolf.id } } }
    follow_redirect!
    assert_select ".gm-notes .gm-note.is-save", count: 0
    assert_select ".gm-notes .gm-note", text: /Wolf was protected, but no one attacked them\./
  end

  test "in play, the table sits apart from the step forward, under its own heading" do
    game = @gm.games.create!(name: "Apart", status: :day, day_number: 1)
    3.times { |i| game.players.create!(name: "P#{i}", role_key: "townsperson") }
    get game_path(game)
    assert_select ".sticky-actions + .table-section, .sticky-actions ~ .table-section, form ~ .table-section, section ~ .table-section"
    assert_select ".table-section .table-section-heading", text: /The table and fixes/
    assert_select ".table-section .roster"
  end

  test "the vote starts everyone on Skip and lists themselves too" do
    game = @gm.games.create!(name: "Vote", flavor: "werewolf", status: :voting, day_number: 1)
    players = %w[Ana Ben Cleo].map { |name| game.players.create!(name: name, role_key: "townsperson") }

    get game_path(game)
    players.each do |voter|
      assert_select ".ballot-row[data-voter='#{voter.id}']" do
        assert_select ".ballot-current", text: /Skip/
        assert_select "input[type=radio][name='ballots[#{voter.id}]']", players.size + 1
        assert_select "input[type=radio][name='ballots[#{voter.id}]'][value=''][checked]"
        assert_select "input[type=radio][name='ballots[#{voter.id}]'][checked]", 1
        assert_select ".target-tile:has(input[value='#{voter.id}']) .target-name", /\A#{voter.name}/
        assert_select ".target-tile:has(input[value='#{voter.id}']) .target-self", "themselves"
        # What the ballot's button says once it's picked (vote_tally_controller).
        assert_select "input[value='#{voter.id}'][data-label='#{voter.name} (themselves)']", 1
        assert_select "input[data-label]", 1
      end
    end
    assert_select "[data-controller=vote-tally] .vote-tally"
  end

  test "a reopened vote shows each ballot's choice, with the face, on its button" do
    game = @gm.games.create!(name: "Vote", flavor: "werewolf", status: :voting, day_number: 1)
    ana, ben, = %w[Ana Ben Cleo].map { |name| game.players.create!(name: name, role_key: "townsperson") }
    game.votes.create!(day_number: 1, voter_player: ana, target_player: ben)

    get game_path(game)
    assert_select ".ballot-row[data-voter='#{ana.id}']" do
      assert_select ".ballot-current .player-avatar"
      assert_select ".ballot-current .ballot-current-name", "Ben"
      assert_select "input[name='ballots[#{ana.id}]'][value='#{ben.id}'][checked]"
      assert_select "input[name='ballots[#{ana.id}]'][value=''][checked]", 0
    end
  end

  test "a finished game can be played again with the same people, seats and phones" do
    game = games(:dinner_party)
    game.players.first.update_column(:claim_digest, Player.digest_device("phone"))
    post game_rematch_path(game)
    rematch = @gm.games.order(:id).last
    assert rematch.setup?
    assert_equal "mafia", rematch.flavor
    assert_equal game.players.order(:seat_number).map(&:name), rematch.players.map(&:name)
    assert_equal Player.digest_device("phone"), rematch.players.first.claim_digest
    assert rematch.players.all? { |p| p.role_key.nil? }
  end
end

# Kept apart from GmGameTest: nobody is signed in to start with, so Devise's
# test login (it lands on the next request, in any session) is Olivia's.
# Grace's games are hers alone.
class OtherGmTest < ActionDispatch::IntegrationTest
  test "another GM's game is a 404, page and actions alike" do
    olivia = open_session
    olivia.sign_in users(:outsider)
    olivia.get games_path # signed in for real (a 404's response doesn't keep the test login's session)
    assert_no_match(/Weeknight/, olivia.response.body)
    game = games(:weeknight)
    olivia.get game_path(game)
    assert_equal 404, olivia.response.status
    olivia.post game_players_path(game), params: { player: { name: "Mallory" } }
    assert_equal 404, olivia.response.status
    olivia.patch game_seating_path(game), params: { order: [] }
    assert_equal 404, olivia.response.status
    olivia.post game_start_path(game)
    assert_equal 404, olivia.response.status
    assert_not game.players.exists?(name: "Mallory")
  end
end
