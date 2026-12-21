require "test_helper"

# The admin screens are plain index/edit pages with no model logic of their
# own, so they regress silently. These assert they render, and that an
# admin manages accounts without opening anyone's games.
class AdminPagesTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
    sign_in @admin
  end

  test "invitations are listed newest first, with their status" do
    old = Invitation.create!(email: "old@example.com", invited_by: @admin)
    old.update_column(:created_at, 2.days.ago)
    recent = Invitation.create!(email: "recent@example.com", invited_by: @admin)

    get admin_invitations_path
    assert_response :success
    assert_equal [ recent.email, old.email ], css_select("tbody tr td:first-child").map { |td| td.text.strip }
    assert_select ".status-chip", text: "pending", count: 2
  end

  test "settings, people, invitations, backup and account pages render" do
    [ admin_settings_path, admin_users_path, admin_invitations_path, new_admin_invitation_path,
      admin_backup_path, account_root_path ].each do |path|
      get path
      assert_response :success, "#{path} returned #{response.status}"
    end
  end

  test "people are listed with their TV address and how many games they've run" do
    get admin_users_path
    assert_select "td", text: /Grace Miller/
    assert_select "a[href=?]", tv_path("grace")
    assert_no_match(/Dinner Party|Weeknight/, response.body, "game names stay with their GM")
  end

  test "an admin can't open another GM's game" do
    get game_path(games(:dinner_party))
    assert_response :not_found
  end

  test "inviting someone needs only an address, or none for a link" do
    post admin_invitations_path, params: { invitation: { email: "", note: "Friday!" } }
    invitation = Invitation.order(:id).last
    assert_redirected_to admin_invitation_path(invitation)
    assert_equal "Friday!", invitation.note
  end

  test "deleting an account takes its games" do
    game = games(:dinner_party).id
    delete admin_user_path(users(:gm))
    assert_not User.exists?(users(:gm).id)
    assert_not Game.exists?(game)
    assert_not Player.exists?(game_id: game)
  end

  test "admins make and unmake admins" do
    patch admin_user_path(users(:gm)), params: { user: { admin: "1" } }
    assert users(:gm).reload.admin?
    patch admin_user_path(users(:gm)), params: { user: { admin: "0" } }
    assert_not users(:gm).reload.admin?
  end

  test "game masters can't reach the admin area" do
    sign_in users(:gm)
    [ admin_users_path, admin_settings_path, admin_invitations_path, admin_backup_path ].each do |path|
      get path
      assert_response :forbidden, path
    end
  end

  test "invitation emails name the app and the link" do
    invitation = Invitation.create!(email: "sam@example.com", invited_by: @admin)
    mail = HearthAuth::InvitationMailer.invite(invitation, "https://werewolf.example.com/invitations/abc")
    assert_equal "You're invited to Who Done It", mail.subject
    assert_includes mail.text_part.body.to_s, "https://werewolf.example.com/invitations/abc"
    assert_includes mail.html_part.body.to_s, "Who Done It"
  end
end
