require "test_helper"

# The version on the account page and "What's new" (AppVersion).
class ChangelogTest < ActionDispatch::IntegrationTest
  setup do
    @gm = users(:gm)
    @gm.update_column(:last_seen_version, "1.0")
    sign_in @gm
  end

  test "the version is the changelog's newest entry" do
    newest = AppVersion.changelog.first
    assert_equal AppVersion::CURRENT, newest[:version]
    assert newest[:changes].any?
    versions = AppVersion.changelog.map { |release| Gem::Version.new(release[:version]) }
    assert_equal versions.sort.reverse, versions
  end

  test "after an update What's new opens by itself, until it's been seen" do
    get root_path
    assert_select "#changelog[data-changelog-auto-value=true] h3", text: /Version #{Regexp.escape(AppVersion::CURRENT)}/

    post seen_account_changelog_path
    get root_path
    assert_select "#changelog", 0
  end

  test "the account page always has the version and its changelog" do
    post seen_account_changelog_path
    get account_root_path
    assert_select ".app-version [data-changelog-open]", text: /#{Regexp.escape(AppVersion::CURRENT)}/
    assert_select "#changelog[data-changelog-auto-value=false]"
  end
end
