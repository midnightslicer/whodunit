require "test_helper"

# Bugs found by reviewing the whole app at once: each of these went wrong
# at a real table before it was fixed.
class ReviewFixesTest < ActionDispatch::IntegrationTest
  setup do
    @gm = users(:gm)
    games(:weeknight).destroy
  end

  test "two killers picking the same person: they die, and are announced, once" do
    game, players = play("mafia", "vigilante", "townsperson", "townsperson", "townsperson")
    NightResolver.new(game).resolve!("mafia" => players[2].id, "vigilante" => players[2].id)
    assert_equal 1, game.game_events.where(event_type: "player_died").count
  end

  test "a silenced wolf never reaches Grandma, however the table is seated" do
    [ %w[silencer grandma mafia], %w[grandma silencer mafia] ].each do |seats|
      game, players = play(*seats, "townsperson", "townsperson", "townsperson")
      by_role = players.index_by(&:role_key)
      NightResolver.new(game).resolve!("silencer" => by_role["mafia"].id, "mafia" => by_role["grandma"].id)
      assert by_role["mafia"].reload.alive?, "seated #{seats.join(', ')}"
      game.update!(day_number: 2)
      assert by_role["grandma"].reload.one_use_available?, "nobody reached her, so the shotgun is still loaded"
      game.destroy
    end
  end

  test "giving Grandma her shot back works however many visitors she's had since" do
    game, players = play("grandma", "mafia", "doctor", "townsperson", "townsperson", "townsperson")
    grandma, wolf, healer = players
    NightResolver.new(game).resolve!("mafia" => grandma.id, "doctor" => { healer.id.to_s => wolf.id })
    game.update!(status: :night, day_number: 2)
    NightResolver.new(game).resolve!("doctor" => { healer.id.to_s => grandma.id })
    game.update!(status: :day, day_number: 3)
    assert_not grandma.reload.one_use_available?

    sign_in @gm
    post game_override_restoration_path(game), params: { player_id: grandma.id }
    assert grandma.reload.one_use_available?
  end

  test "a silenced healer protected nobody, and the GM's notes don't say otherwise" do
    game, players = play("silencer", "doctor", "townsperson", "townsperson", "townsperson")
    sign_in @gm
    post game_night_resolution_path(game), params: { targets: {
      silencer: players[1].id, doctor: { players[1].id => players[2].id }
    } }
    follow_redirect!
    assert_no_match(/was protected/, css_select(".announce-card").text)
  end

  test "reopening a finished game while another is being played says no, and changes nothing" do
    sign_in @gm
    game, = play("mafia", "townsperson", "townsperson")
    post game_ending_path(game)
    other, = play("mafia", "townsperson", "townsperson")

    post game_phase_reopen_path(game)
    assert_redirected_to game_path(game)
    assert_match(/still being played/, flash[:alert])
    assert game.reload.completed?

    post game_ending_path(other)
    post game_phase_reopen_path(game)
    assert game.reload.night?, "how it ended is still known, so it can be reopened later"
  end

  test "someone killed at night doesn't learn it from their phone before the GM says so" do
    game, players = play("mafia", "townsperson", "townsperson", "townsperson")
    take_seat(game, players[1])
    NightResolver.new(game).resolve!("mafia" => players[1].id)

    get play_path(game.join_code)
    assert_no_match(/dead/i, css_select("#player_card .profile-heading").text)
    game.update!(status: :day)
    get play_path(game.join_code)
    assert_match(/dead/i, css_select("#player_card .profile-heading").text)
  end

  test "bringing back someone killed tonight stays off the TV until the day" do
    game, players = play("mafia", "townsperson", "townsperson", "townsperson", "townsperson")
    NightResolver.new(game).resolve!("mafia" => players[1].id)
    sign_in @gm
    post game_override_revival_path(game), params: { player_id: players[1].id }
    get tv_path("grace")
    assert_no_match(/#{players[1].name} is back/, css_select("#tv").text)

    post game_phase_advance_path(game)
    get tv_path("grace")
    assert_match(/#{players[1].name} is back/, css_select("#tv").text)
  end

  test "making the next game early leaves the TV and the phones on the one being played" do
    game, players = play("mafia", "townsperson", "townsperson", "townsperson")
    take_seat(game, players[1])
    sign_in @gm
    post games_path, params: { game: { name: "Next", flavor: "werewolf", role_reveal: "never" }, bring_players_from: game.id }
    assert_equal game, @gm.reload.tv_game
    get play_path(game.join_code)
    assert_response :success
  end

  test "a player taken off the table: their phone hears it straight away" do
    game, players = play("mafia", "townsperson")
    game.update_columns(status: 0, day_number: 0)
    take_seat(game, players[1])
    stream = Turbo::StreamsChannel.send(:stream_name_from, players[1].reload.card_stream)
    sign_in @gm
    before = ActionCable.server.pubsub.broadcasts(stream).size
    delete game_player_path(game, players[1])
    assert_operator ActionCable.server.pubsub.broadcasts(stream).size, :>, before
  end

  test "a phone hears it when the GM lets it in, when its role changes and when it's out" do
    game, players = play("mafia", "townsperson", "townsperson", "townsperson")
    post play_seat_path(game.join_code), params: { player_id: players[1].id }
    player = players[1].reload
    stream = Turbo::StreamsChannel.send(:stream_name_from, player.card_stream)
    heard = -> { ActionCable.server.pubsub.broadcasts(stream).size }
    sign_in @gm

    assert_difference(heard, 1) { patch claim_game_player_path(game, player) }
    assert_difference(heard, 1) { player.reload.update!(role_key: "doctor") }
    assert_difference(heard, 1) { player.eliminate!(how: "gm_override") }
  end

  test "a whole table on one wifi can refresh as often as it likes; guessing codes is still slow" do
    with_counting_cache do
      game, players = play("mafia", "townsperson", "townsperson")
      take_seat(game, players[1])
      60.times { get play_path(game.join_code) }
      assert_response :success

      guesser = open_session
      21.times { guesser.post find_play_path, params: { code: "ZZZZ" } }
      guesser.get play_path(game.join_code)
      guesser.assert_redirected_to new_play_path
      guesser.post find_play_path, params: { code: game.join_code }
      guesser.assert_redirected_to new_play_path

      get play_path(game.join_code)
      assert_response :success, "a phone already in its seat isn't shut out by someone else's guesses"
    end
  end

  test "past the limit, a right code looks just like a wrong one" do
    @gm.update_columns(locale: "es")
    game, = play("mafia", "townsperson")
    with_counting_cache do
      right, wrong = [ game.join_code, "QQQQ" ].map do |code|
        guesser = open_session
        21.times { guesser.post find_play_path, params: { code: "ZZZZ" } }
        [ -> { guesser.get play_path(code) }, -> { guesser.post find_play_path, params: { code: code } } ].map do |try|
          try.call
          cookies_set = Array(guesser.response.headers["Set-Cookie"]).flat_map(&:lines).map { |line| line[/\A[^=]+/] }
          answer = [ guesser.response.status, guesser.response.location, cookies_set ]
          guesser.follow_redirect!
          answer << Nokogiri::HTML(guesser.response.body).css(".flash-alert").text.squish
        end
      end
      assert_equal wrong, right
      assert_not_includes right.flatten, "device"
    end
  end

  test "an IPv6 guesser can't start again from the next address along" do
    game, = play("mafia", "townsperson")
    with_counting_cache do
      from = ->(ip) { { "REMOTE_ADDR" => ip } }
      21.times { |n| post find_play_path, params: { code: "ZZZZ" }, env: from["2001:db8:1:2::#{n + 1}"] }
      post find_play_path, params: { code: game.join_code }, env: from["2001:db8:1:2::ffff"]
      assert_redirected_to new_play_path
      post find_play_path, params: { code: game.join_code }, env: from["2001:db8:1:3::1"]
      assert_redirected_to play_path(game.join_code), "the house next door isn't shut out"
    end
  end

  test "a new game is named for the evening it is where the GM is" do
    sign_in @gm
    travel_to Time.utc(2026, 12, 20, 2) do # Saturday, 8pm in Chicago
      cookies["tz"] = "America/Chicago"
      get new_game_path
      assert_select "#game_name[value=?]", "Saturday night"
      cookies["tz"] = "Not/AZone"
      get new_game_path
      assert_response :success
    end
  end

  test "the TV's live updates speak the language of the GM's browser when none is picked" do
    sign_in @gm
    get games_path, headers: { "Accept-Language" => "es" }
    assert_equal "es", @gm.reload.tv_locale
    get tv_path("grace"), headers: { "Accept-Language" => "en" }
    assert_select "html[lang=es]"
    @gm.update!(locale: "en")
    assert_equal "en", @gm.tv_locale
  end

  private

  def play(*roles)
    game = @gm.games.create!(name: "Review", flavor: "werewolf", status: :night, day_number: 1)
    [ game, roles.each_with_index.map { |role, index| game.players.create!(name: "Player#{index}", role_key: role) } ]
  end

  # This session's phone takes the seat, with the GM's OK.
  def take_seat(game, player)
    post play_seat_path(game.join_code), params: { player_id: player.id }
    player.reload.update!(claim_pending: false)
  end

  # Tests run on a null cache, where nothing is ever counted.
  def with_counting_cache
    original = PlaysController.cache_store
    PlaysController.cache_store = :memory_store
    yield
  ensure
    PlaysController.cache_store = original
  end
end
