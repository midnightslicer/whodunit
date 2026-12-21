require "test_helper"

# Every role at a glance, for the GM and for players, in the game's words.
class CheatsheetTest < ActionDispatch::IntegrationTest
  setup do
    @game = games(:weeknight)
    @ana = @game.players.create!(name: "Ana", role_key: "mafia")
    @game.players.create!(name: "Ben", role_key: "townsperson")
    @game.players.create!(name: "Cy", role_key: "townsperson")
  end

  test "it speaks Werewolf or Mafia, whichever the game is" do
    { "werewolf" => %w[Seer Investigator], "mafia" => %w[Investigator Seer] }.each do |flavor, (said, unsaid)|
      @game.update!(flavor: flavor)
      get play_path("WKND")
      assert_select ".play-header [data-cheatsheet-open]"
      assert_select "#cheatsheet dt", Roles::REGISTRY.size
      sheet = css_select("#cheatsheet").text
      assert_includes sheet, said
      assert_not_includes sheet, unsaid
      assert_no_match(/mafia/i, sheet) if flavor == "werewolf"
    end
  end

  test "a phone's is the same all game long, whatever was dealt" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    sheets = %i[setup night dawn day voting completed].map do |status|
      @game.update!(status: status, day_number: 1)
      get play_path("WKND")
      assert_select "#cheatsheet dt", Roles::REGISTRY.size, "during #{status}"
      assert_select "#cheatsheet .status-chip", 0, "a phone never says what's in play"
      css_select("#cheatsheet").to_html
    end
    assert_equal 1, sheets.uniq.size
  end

  test "the GM's marks the roles in this game, and lists only those while it's played" do
    sign_in users(:gm)
    get game_path(@game)
    assert_select ".nav [data-cheatsheet-open]"
    assert_select "#cheatsheet .status-chip", 2
    assert_select "#cheatsheet dt", text: /Villager\s+In this game × 2/

    @game.update!(status: :night, day_number: 1)
    get game_path(@game)
    assert_select "#cheatsheet dt", 2
    assert_select "#cheatsheet .status-chip", 1
    assert_select "#cheatsheet dt", text: /Villager\s+× 2/

    @ana.eliminate!(how: "gm_override")
    get game_path(@game)
    assert_select "#cheatsheet dt", text: "Werewolf"
  end

  test "switching the game to Mafia tells the phones" do
    post play_seat_path("WKND"), params: { player_id: @ana.id }
    stream = Turbo::StreamsChannel.send(:stream_name_from, @ana.reload.card_stream)
    sign_in users(:gm)
    assert_difference -> { ActionCable.server.pubsub.broadcasts(stream).size }, 1 do
      patch game_path(@game), params: { game: { name: @game.name, flavor: "mafia", role_reveal: "never" } }
    end
  end
end
