require "test_helper"

class RolesTest < ActiveSupport::TestCase
  test "registry keys match their classes" do
    Roles::REGISTRY.each do |key, role|
      assert_equal key, role.key
      assert_includes %i[town mafia neutral], role.team
    end
  end

  test "suggested distribution always totals the player count" do
    (3..20).each do |count|
      distribution = Roles.suggested_distribution(count)
      assert_equal count, distribution.values.sum, "off for #{count} players"
      assert_operator distribution["mafia"], :>=, 1
    end
  end

  test "suggested distribution is empty below 3 players" do
    assert_empty Roles.suggested_distribution(2)
  end

  test "only mafia, doctor, investigator, boxer, vigilante, and silencer have night actions" do
    night_roles = Roles::REGISTRY.values.select(&:has_night_action?).map(&:key)
    assert_equal %w[mafia doctor investigator boxer vigilante silencer], night_roles
  end

  # Guards the contract in docs/adding-a-role.md: every role needs a name,
  # and night-acting roles need their prompt and GM summary texts, in every
  # locale (key parity across locales is enforced by I18nCompletenessTest).
  test "every role has its required locale keys" do
    Roles::REGISTRY.each_value do |role|
      assert_nothing_raised { I18n.t("roles.#{role.key}.name", raise: true) }
      assert_nothing_raised { I18n.t("roles.#{role.key}.rules", raise: true) }
      assert_nothing_raised { I18n.t("roles.#{role.key}.short", raise: true) }
      next unless role.has_night_action?

      assert_nothing_raised { I18n.t("roles.#{role.key}.night_prompt", raise: true) }
      assert_nothing_raised { I18n.t("roles.#{role.key}.summary", name: "x", raise: true) }
      assert_nothing_raised { I18n.t("roles.#{role.key}.summary_none", raise: true) }
    end
  end

  # A werewolf game has its own name and rules for every role (shared names
  # like Mayor fall back to the plain key), and never says "Mafia".
  test "every role reads as a werewolf role in a werewolf game" do
    game = Game.new(flavor: "werewolf")
    Roles::REGISTRY.each_value do |role|
      %i[en es].each do |locale|
        I18n.with_locale(locale) do
          words = [ role.display_name(game), role.rules(game), role.short(game) ]
          words += [ role.night_prompt(game) ] if role.has_night_action?
          words.each { |text| assert_no_match(/mafia/i, text, "#{locale} #{role.key}: #{text}") }
        end
      end
    end
    assert_equal "Werewolf", Roles::Mafia.display_name(game)
    assert_equal "Seer", Roles::Investigator.display_name(game)
    assert_equal "Investigator", Roles::Investigator.display_name(Game.new(flavor: "mafia"))
  end
end
