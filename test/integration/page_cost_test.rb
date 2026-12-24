require "test_helper"

# How much each page asks of the database, and that it doesn't grow with the
# table: during a game every phone, the TV and the GM's page are fetched again
# at every step.
class PageCostTest < ActionDispatch::IntegrationTest
  ROLES = %w[mafia mafia doctor investigator jester boxer grandma bomb veteran vigilante silencer mayor].freeze
  PHASES = %w[setup night dawn day voting completed].freeze

  setup do
    games(:weeknight).destroy
    @gm = users(:gm)
    sign_in @gm
    get root_path # settles the browser's language on the account
    @game = @gm.games.create!(name: "Tonight", flavor: "werewolf", role_reveal: "on_death")
  end

  test "a phone's card costs the same few queries whoever else is at the table" do
    phone = open_session
    phone.get play_path(@game.join_code)
    phone.post play_join_path(@game.join_code), params: { player: { name: "Ana" } }
    @game.players.find_by!(name: "Ana").update!(role_key: "doctor")
    seat(11)

    PHASES.each do |phase|
      move_to phase
      assert_queries_at_most(phase.in?(%w[setup completed]) ? 9 : 6, "a phone during #{phase}") { phone.get play_path(@game.join_code) }
      assert_equal 200, phone.response.status
    end
  end

  test "the TV and the GM's page don't ask once per player" do
    seat(6)
    small = PHASES.index_with { |phase| move_to(phase) && costs }
    seat(6)
    PHASES.each do |phase|
      move_to phase
      # The second half brings more roles into play: a query or two each, not
      # one per seat.
      costs.each { |page, count| assert_operator count, :<=, small[phase][page] + 8, "#{page} during #{phase}" }
      assert_operator costs[:tv], :<=, 12, "the TV during #{phase}"
      assert_operator costs[:gm], :<=, 21, "the GM's page during #{phase}"
    end
  end

  test "the list of games costs the same however many there are" do
    before = count_queries { get root_path }
    8.times do |n|
      past = @gm.games.create!(name: "Past #{n}", status: :completed)
      past.players.create!(name: "Ana")
    end
    assert_equal before, count_queries { get root_path }
    assert_select "tbody tr", 9
    assert_select "tbody tr td:last-child", text: "1", count: 8
  end

  test "resolving a night tells every screen once, and the victim's phone no more than the rest" do
    seat(6, claimed: true)
    move_to "night"
    victim = @game.players.find_by!(role_key: "jester")
    pubsub = ActionCable.server.pubsub
    pubsub.clear

    post game_night_resolution_path(@game), params: { targets: { mafia: victim.id } }
    assert_not victim.reload.alive?

    counts = @game.players.to_h { |player| [ player.name, pubsub.broadcasts(stream(*player.card_stream)).size ] }
    assert_equal [ 1 ], counts.values.uniq, "a phone that hears more than the others gives the night away: #{counts}"
    assert_equal 1, pubsub.broadcasts(stream(@gm, :tv)).size
    assert_equal 1, pubsub.broadcasts(stream(@game, :gm)).size
  end

  test "phones hear in seat order, not the night's victim first" do
    seat(6, claimed: true)
    move_to "night"
    victim = @game.players.find_by!(role_key: "jester")
    phones = @game.players.map { |player| stream(*player.card_stream) }

    heard = streams_heard { post game_night_resolution_path(@game), params: { targets: { mafia: victim.id } } }
    assert_not victim.reload.alive?
    assert_equal phones, heard & phones
  end

  test "undoing a death at dawn doesn't tell that phone alone" do
    seat(6, claimed: true)
    move_to "dawn"
    victim = @game.players.find_by!(role_key: "jester")
    victim.update_columns(alive: false, eliminated_how: "night_kill", eliminated_on_day: @game.day_number)
    phones = @game.players.map { |player| stream(*player.card_stream) }

    heard = streams_heard { post game_override_revival_path(@game), params: { player_id: victim.id } }
    assert victim.reload.alive?
    assert_equal phones, heard & phones
  end

  test "a card is never written to the phone's disk, and nothing during a game is public" do
    seat(3)
    get play_path(@game.join_code)
    assert_equal "no-store", response.headers["Cache-Control"]
    [ tv_path("grace"), game_path(@game), new_play_path, root_path ].each do |path|
      get path
      assert_no_match(/public|s-maxage/, response.headers["Cache-Control"], path)
    end
  end

  test "the Link header names only files everyone may have" do
    get game_path(@game)
    links = response.headers["Link"].to_s.scan(/<([^>]+)>/).flatten
    assert links.any?
    links.each { |path| assert_match(%r{\A/assets/}, path) }
  end

  private

  def seat(count, claimed: false)
    start = @game.players.count
    count.times do |n|
      player = @game.players.create!(name: "Player #{start + n}", role_key: ROLES[(start + n) % ROLES.size],
                                     claim_digest: (Player.digest_device("phone-#{n}") if claimed))
      player.photo.attach(fixture_file_upload("avatar.png", "image/png"))
    end
  end

  def move_to(phase)
    @game.update_columns(status: Game.statuses[phase], day_number: phase == "setup" ? 0 : 2, updated_at: Time.current)
  end

  def costs
    { tv: count_queries { get tv_path("grace") }, gm: count_queries { get game_path(@game) } }
      .tap { assert_response :success }
  end

  def assert_queries_at_most(limit, what, &)
    assert_operator count_queries(&), :<=, limit, what
  end

  def count_queries(&)
    count = 0
    counter = ->(event) { count += 1 unless event.payload[:cached] || event.payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    count
  end

  # The streams that hear something, in order.
  def streams_heard
    heard = []
    pubsub = ActionCable.server.pubsub
    pubsub.define_singleton_method(:broadcast) { |channel, message| heard << channel and super(channel, message) }
    yield
    heard
  ensure
    pubsub.singleton_class.remove_method(:broadcast)
  end

  def stream(*streamables) = Turbo::StreamsChannel.send(:stream_name_from, streamables)
end
