require "test_helper"

class InvitationJoinTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
  end

  def invite(email: "sam@example.com", **options)
    Invitation.create!(email: email, invited_by: @admin, **options)
  end

  test "joining with a password makes an account with the colour picked" do
    invitation = invite
    get invitation_path(invitation.raw_token)
    assert_response :success
    assert_select "h1", "Join Who Done It"
    assert_select "input[name='user[email]'][readonly][value=?]", "sam@example.com"

    post join_invitation_path(invitation.raw_token),
         params: { user: { first_name: "Sam", email: "hacker@example.com", password: "long enough pw", color: "#f97316", custom_color: "" } }
    assert_redirected_to games_path

    user = User.find_by!(email: "sam@example.com")
    assert_equal "#f97316", user.color
    assert_equal "sam", user.username
    assert_not user.admin?
    assert invitation.reload.accepted?
  end

  test "admin can't be granted from the form" do
    invitation = invite
    post join_invitation_path(invitation.raw_token),
         params: { user: { first_name: "Sam", password: "long enough pw", admin: "1" } }
    user = User.find_by!(email: "sam@example.com")
    assert_not user.admin?
  end

  test "joining with a passkey needs no password" do
    invitation = invite
    authenticator = new_authenticator
    fields = { user: { first_name: "Sam", color: "#22c55e" } }
    post invitation_passkey_options_path(invitation.raw_token), params: fields
    assert_response :success

    credential = authenticator.create(challenge: response.parsed_body["challenge"])
    post join_invitation_path(invitation.raw_token), params: fields.merge(passkey_credential: credential.to_json)
    assert_redirected_to games_path

    user = User.find_by!(email: "sam@example.com")
    assert_not user.password_set?
    assert_equal 1, user.passkeys.count
  end

  test "a link-only invitation lets the person enter their email" do
    invitation = invite(email: "")
    assert_nil invitation.email
    post join_invitation_path(invitation.raw_token),
         params: { user: { first_name: "Kid", email: "kid@example.com", password: "long enough pw" } }
    assert_redirected_to games_path
    assert User.exists?(email: "kid@example.com")
  end

  test "an invitation works once" do
    invitation = invite
    token = invitation.raw_token
    post join_invitation_path(token), params: { user: { first_name: "Sam", password: "long enough pw" } }
    delete destroy_user_session_path

    get invitation_path(token)
    assert_response :not_found
    post join_invitation_path(token), params: { user: { first_name: "Sam 2", password: "long enough pw" } }
    assert_response :not_found
    assert_equal 1, User.where(email: "sam@example.com").count
  end

  test "a failed join doesn't use up the invitation" do
    invitation = invite
    post join_invitation_path(invitation.raw_token), params: { user: { first_name: "", password: "short" } }
    assert_response :unprocessable_content
    assert invitation.reload.pending?
  end

  test "an expired invitation can't be used" do
    invitation = invite
    travel HearthAuth.config.invitation_ttl + 1.minute do
      get invitation_path(invitation.raw_token)
      assert_response :not_found
    end
  end

  test "someone signed in can't use an invitation (one account each)" do
    invitation = invite(email: "")
    sign_in users(:gm)
    get invitation_path(invitation.raw_token)
    assert_select "h1", "You're already signed in"
    post join_invitation_path(invitation.raw_token), params: { user: { first_name: "x", email: "x@example.com", password: "long enough pw" } }
    assert_redirected_to invitation_path(invitation.raw_token)
    assert_not User.exists?(email: "x@example.com")
    assert invitation.reload.pending?
  end

  test "an address that already has an account can't be invited" do
    invitation = Invitation.new(email: users(:gm).email)
    assert_not invitation.valid?
    assert_includes invitation.errors[:email], "already has an account here"
  end
end
