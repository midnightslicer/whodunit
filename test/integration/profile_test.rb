require "test_helper"

class ProfileTest < ActionDispatch::IntegrationTest
  setup do
    @member = users(:gm) # color #22c55e, a palette colour
    sign_in @member
  end

  # Regression: the custom box used to post user[color] too, prefilled with
  # the old colour, and as the later field it overrode the chosen swatch.
  test "only the swatches post user[color]; the custom box starts empty" do
    get account_root_path
    assert_response :success
    assert_select "input[name='user[color]']:not([type=radio])", count: 0
    assert_select "input[name='user[color]'][type=radio][checked][value='#22c55e']"
    assert_select "input[name='user[custom_color]']:not([value])"
  end

  test "the app takes its accent from the signed-in person's colour" do
    get account_root_path
    theme = ColorTheme.for("#22c55e")
    assert_select "style#theme-tokens", text: /--accent:#{theme.light["--accent"]}.*prefers-color-scheme: dark.*--accent:#{theme.dark["--accent"]}/
    assert_select "meta[name=theme-color][content='#{theme.surface(:dark)}']"

    @member.update!(color: "#ec4899")
    get account_root_path
    assert_select "style#theme-tokens", text: /--accent:#{ColorTheme.for("#ec4899").light["--accent"]}/
  end

  test "signed-out pages keep the default colours" do
    sign_out @member
    get new_user_session_path
    assert_select "style#theme-tokens", count: 0
  end

  test "a swatch sets the colour, and a custom colour wins over it" do
    { [ "#ec4899", "" ] => "#ec4899", [ "#22c55e", "123ABC" ] => "#123abc" }.each do |(color, custom), expected|
      patch account_profile_path, params: profile_params(color: color, custom_color: custom)
      assert_redirected_to account_root_path
      assert_equal expected, @member.reload.color
    end
  end

  test "a custom colour off the palette is shown in the custom box" do
    @member.update!(color: "#123abc")
    get account_root_path
    assert_select "details.custom-color[open] input[name='user[custom_color]'][value='#123abc']"
    assert_select "input[name='user[color]'][checked]", count: 0
  end

  test "uploading a photo shows it in the account menu" do
    patch account_profile_path, params: profile_params(avatar: fixture_file_upload("avatar.png", "image/png"))
    assert_redirected_to account_root_path
    assert @member.reload.avatar.attached?

    get games_path
    photo = css_select(".nav-avatar img").first["src"]
    get photo
    assert_response :success
    assert_match "private", response.headers["Cache-Control"]
    assert_match "immutable", response.headers["Cache-Control"], "the browser keeps it; no shared cache does"

    # Another GM can't open it; an admin (the people list) can.
    sign_out @member
    get photo
    assert_response :redirect
    sign_in users(:outsider)
    get photo
    assert_response :not_found
    sign_out users(:outsider)
    sign_in users(:admin)
    get photo
    assert_response :success
  end

  test "the TV address can be changed, and the old one stops working" do
    patch account_profile_path, params: profile_params(username: "Gracie")
    assert_redirected_to account_root_path
    assert_equal "gracie", @member.reload.username
    get tv_path("gracie")
    assert_response :success
    get tv_path("grace")
    assert_response :not_found
  end

  test "a TV address someone else has is refused" do
    patch account_profile_path, params: profile_params(username: "olivia")
    assert_response :unprocessable_content
    assert_equal "grace", @member.reload.username
  end

  test "the language can be set, and the pages follow it" do
    patch account_profile_path, params: profile_params(locale: "es")
    get games_path
    assert_select "html[lang=es]"
    assert_select "h1", "Tus partidas"
  end

  test "a file that isn't a picture is refused, whatever it claims to be" do
    fake = Rack::Test::UploadedFile.new(StringIO.new("<svg onload=alert(1)>"), "image/png", original_filename: "x.png")
    patch account_profile_path, params: profile_params(avatar: fake)
    assert_response :unprocessable_content
    assert_match "Photo must be a JPEG, PNG or WebP image", response.body
    assert_not @member.reload.avatar.attached?
  end

  test "a photo can be removed" do
    @member.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    patch account_profile_path, params: profile_params(remove_avatar: "1")
    assert_not @member.reload.avatar.attached?
  end

  private

  def profile_params(**user)
    { user: { first_name: @member.first_name }.merge(user) }
  end
end
