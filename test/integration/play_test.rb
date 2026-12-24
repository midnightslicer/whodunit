require "test_helper"

# Players' phones: no account, a four-letter code, one seat per phone.
class PlayTest < ActionDispatch::IntegrationTest
  setup do
    @game = games(:weeknight) # setup, code WKND, Grace's
    @ana = @game.players.create!(name: "Ana", role_key: "mafia")
    @ben = @game.players.create!(name: "Ben", role_key: "doctor")
  end

  test "the code finds the game in any case or spacing; a wrong one says so" do
    post find_play_path, params: { code: " wk nd " }
    assert_redirected_to play_path("WKND")

    post find_play_path, params: { code: "ZZZZ" }
    assert_redirected_to new_play_path(code: "ZZZZ")
    follow_redirect!
    assert_select ".flash-alert", text: /No game going with the code ZZZZ/
  end

  test "tapping your name takes the seat, and the phone then shows only your role" do
    get play_path("WKND")
    assert_select ".seat-choice", 2
    assert_select ".role-card", 0

    post play_seat_path("WKND"), params: { player_id: @ana.id }
    assert_redirected_to play_path("WKND")
    follow_redirect!
    assert_select "#player_card h1", "Ana"
    # Dealt, but not shown until the night: the GM may still swap roles.
    assert_select ".role-card", 0
    assert_no_match(/Werewolf|werewolves/, css_select("#player_card").text)
    assert_select ".empty-state", text: /when the first night starts/

    @game.update!(status: :night, day_number: 1)
    get play_path("WKND")
    assert_select ".role-card-name", "Werewolf"
    assert_select ".role-card-rules", text: /Each night the werewolves wake up together/
    assert_no_match(/Ben|Healer/, css_select("#player_card").text)
    assert @ana.reload.claimed?
    assert_nil @ana.claim_digest.presence&.then { |d| d if d.length != 64 }, "only a SHA-256 is stored"
  end

  test "a seat holds one phone, and a phone holds one seat" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }

    other = open_session
    other.post play_seat_path("WKND"), params: { player_id: @ana.id }
    other.follow_redirect!
    assert_match(/Someone else just took that seat/, other.response.body)
    assert other.css_select(".role-card").none?, "no card for a seat it didn't get"

    post play_seat_path("WKND"), params: { player_id: @ben.id }
    assert_nil @ben.reload.claim_digest, "already seated: the phone keeps its first seat"
  end

  test "a seat from another game can't be taken through this code" do
    stranger = games(:dinner_party).players.first
    post play_seat_path("WKND"), params: { player_id: stranger.id }
    assert_nil stranger.reload.claim_digest
  end

  test "not on the list: add yourself, with a photo, while setting up" do
    photo = fixture_file_upload("avatar.png", "image/png")
    post play_join_path("WKND"), params: { player: { name: "  Cleo  ", photo: photo } }
    assert_redirected_to play_path("WKND")
    cleo = @game.players.find_by!(name: "Cleo")
    assert cleo.claimed?
    assert cleo.photo.attached?
    assert_equal 3, cleo.seat_number

    follow_redirect!
    assert_select "#player_card h1", "Cleo"
    assert_select ".empty-state", text: /when the first night starts/
  end

  test "a name already at the table is refused with a hint" do
    post play_join_path("WKND"), params: { player: { name: "ana" } }
    assert_response :unprocessable_content
    assert_match(/already at this table/, response.body)
  end

  test "once the game starts, nobody new can add themselves" do
    @game.players.create!(name: "Cy", role_key: "townsperson")
    @game.update!(status: :night, day_number: 1)
    post play_join_path("WKND"), params: { player: { name: "Late" } }
    assert_redirected_to play_path("WKND")
    assert_not @game.players.exists?(name: "Late")
  end

  test "the GM can free a seat; the old phone loses the card and another can take it" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }

    gm = open_session
    gm.sign_in users(:gm)
    gm.delete claim_game_player_path(@game, @ana)
    assert_nil @ana.reload.claim_digest

    get play_path("WKND")
    assert_select ".role-card", 0
    assert_select ".seat-choice", 2
  end

  test "a seat taken after the game starts shows no role until the GM says it's them" do
    @game.update!(status: :night, day_number: 1)
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    follow_redirect!
    assert_select ".flash-notice", text: /Ask the game master/
    assert_select ".role-card", 0
    assert_no_match(/Werewolf|werewolves/, css_select("#player_card").text)
    assert @ana.reload.awaiting_approval?

    gm = open_session
    gm.sign_in users(:gm)
    gm.get game_path(@game)
    gm.assert_select ".claim-banner", text: /A phone just took Ana's seat/
    gm.patch claim_game_player_path(@game, @ana)
    assert_not @ana.reload.awaiting_approval?

    get play_path("WKND")
    assert_select ".role-card-name", "Werewolf"
  end

  test "a phone waiting for the GM's OK can't change the seat's photo" do
    @game.update!(status: :night, day_number: 1)
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    photo = { player: { photo: fixture_file_upload("avatar.png", "image/png") } }

    get play_path("WKND")
    assert_select "form[action='#{play_photo_path("WKND")}']", 0
    patch play_photo_path("WKND"), params: photo
    assert_redirected_to play_path("WKND")
    assert_not @ana.reload.photo.attached?

    @ana.update!(claim_pending: false)
    get play_path("WKND")
    assert_select "form[action='#{play_photo_path("WKND")}']", 1
    patch play_photo_path("WKND"), params: photo
    assert @ana.reload.photo.attached?
  end

  test "the GM can turn away a phone that took the wrong seat mid-game" do
    @game.update!(status: :night, day_number: 1)
    post play_seat_path("WKND"), params: { player_id: @ana.id }

    gm = open_session
    gm.sign_in users(:gm)
    gm.delete claim_game_player_path(@game, @ana)
    assert_not @ana.reload.claimed?
    assert_not @ana.claim_pending?

    get play_path("WKND")
    assert_select ".role-card", 0
    assert_select ".seat-choice", 2
  end

  test "seats taken while setting up need no OK when the game starts" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    @game.update!(status: :night, day_number: 1)
    get play_path("WKND")
    assert_select ".role-card-name", "Werewolf"
  end

  test "another GM can't free a seat in Grace's game" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    other = open_session
    other.sign_in users(:outsider)
    other.delete claim_game_player_path(@game, @ana)
    assert_equal 404, other.response.status
    assert @ana.reload.claimed?
  end

  test "giving a seat back frees it" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    delete play_seat_path("WKND")
    assert_nil @ana.reload.claim_digest
  end

  test "a game that ended an hour ago no longer opens" do
    @game.players.create!(name: "Cy", role_key: "townsperson")
    @game.update!(status: :completed, winning_team: "town")
    get play_path("WKND")
    assert_response :success

    travel 61.minutes do
      get play_path("WKND")
      assert_redirected_to new_play_path
    end
  end

  test "back on /play with a seat in a game still going, the card is one tap away" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    get new_play_path
    assert_select ".invite-banner a[href=?]", play_path("WKND")
  end

  test "a phone speaks its own language" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    @game.update!(status: :night, day_number: 1)
    get play_path("WKND"), headers: { "Accept-Language" => "es-MX,es;q=0.9" }
    assert_select "html[lang=es]"
    assert_select ".role-card-name", "Hombre lobo"
  end

  test "a player's photo is served by a signed link, to anyone, for a while" do
    @ana.photo.attach(io: file_fixture("avatar.png").open, filename: "a.png", content_type: "image/png")
    get tv_path("grace")
    src = css_select(".tv-player img").first["src"]
    get src
    assert_response :success
    assert_equal "image/png", response.media_type

    get player_photo_path("not-signed")
    assert_response :not_found
  end
  test "signed out, / leads to a sign-in page that offers to join a game first" do
    get "/"
    follow_redirect!
    assert_select ".join-game-banner a[href='#{new_play_path}']", text: /Join a game/
  end

  test "signed in, there's no join banner" do
    sign_in users(:gm)
    get new_user_session_path
    follow_redirect! while response.redirect?
    assert_select ".join-game-banner", count: 0
  end
end
