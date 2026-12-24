module ApplicationHelper
  # Returns white or near-black depending on the luminance of a hex color,
  # used to keep text legible on colored accents (exposed as --user-fg).
  def contrast_color(hex)
    hex = hex.to_s.sub("#", "")
    return "#ffffff" if hex.length != 6

    r = hex[0, 2].to_i(16)
    g = hex[2, 2].to_i(16)
    b = hex[4, 2].to_i(16)
    luminance = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
    luminance > 0.55 ? "#111827" : "#ffffff"
  rescue StandardError
    "#ffffff"
  end

  # One or two letters for an avatar disc.
  def initials(name)
    parts = name.to_s.split(/[\s_-]+/).reject(&:empty?)
    return "?" if parts.empty?

    parts.first(2).map { |part| part[0] }.join.upcase
  end

  # What goes inside a GM's .person-avatar disc: their photo, else initials.
  def avatar_content(user)
    user.avatar_saved? ? photo_tag(user) : initials(user.display_name)
  end

  # A GM's photo as an <img> (AvatarsController).
  def photo_tag(user)
    image_tag(avatar_path(user, user.avatar_version), alt: "", loading: "lazy", decoding: "async")
  end

  # A GM's disc: their photo, else initials, in their colour.
  def person_avatar(user, class: nil)
    css = [ "person-avatar", binding.local_variable_get(:class) ].compact.join(" ")
    style = "--user-color: #{user.color}; --user-fg: #{contrast_color(user.color)}"
    tag.span(avatar_content(user), class: css, "aria-hidden": "true", style: style)
  end

  # A player's disc: their photo, else initials. Players have no colour of
  # their own; seat colours would hint at nothing, so they share the
  # accent. Works on pages without sign-in (the TV, phones): the photo
  # comes through PlayerPhotosController's expiring link.
  #
  # Drawn once per page for each player and class: the voting page shows
  # every face once per voter, and signing the photo's link is the slow part.
  def player_avatar(player, class: nil)
    css = binding.local_variable_get(:class)
    return build_player_avatar(player, css) unless player.persisted?

    (@player_avatars ||= {})[[ player.id, css ]] ||= build_player_avatar(player, css)
  end

  def build_player_avatar(player, extra)
    css = [ "person-avatar", "player-avatar", extra ].compact.join(" ")
    content = if player.photo_saved?
      image_tag(player_photo_path(PlayerPhotosController.link_id(player), v: player.photo.blob.id), alt: "", decoding: "async")
    else
      initials(player.name)
    end
    tag.span(content, class: css, "aria-hidden": "true", style: player_color_style(player))
  end

  # Players have no account, so no colour of their own: each name gets one
  # from the palette, the same on the TV, the GM's phone and their own.
  def player_color_style(player)
    color = User::PALETTE[Zlib.crc32(player.name.to_s.downcase) % User::PALETTE.size]
    "--user-color: #{color}; --user-fg: #{contrast_color(color)}"
  end

  # The app's main pages, for the top nav (desktop) and the tab bar (phone):
  # [label, icon, path, current?]. Games is the brand on desktop.
  def nav_pages
    current_game = controller_path == "games" && !%w[index new create].include?(action_name)
    [
      [ t("nav.games"), :layers, games_path, controller_path == "games" && action_name == "index" ],
      [ t("nav.new_game"), :plus, new_game_path, controller_path == "games" && %w[new create].include?(action_name) ],
      [ t("nav.tv"), :tv, tv_path(current_user.username), false ],
      [ t("nav.account"), :user, account_root_path, request.path.start_with?("/account", "/admin") && !current_game ]
    ]
  end

  # "Sarah's", "James'".
  def possessive(name)
    name.end_with?("s") ? "#{name}'" : "#{name}'s"
  end

  # The phase as a chip: icon and word ("Night", "Voting").
  def phase_chip(game)
    icons = { "setup" => :users, "night" => :moon, "dawn" => :sunrise, "day" => :sun, "voting" => :vote, "completed" => :trophy }
    kinds = { "setup" => "planned", "night" => "in_progress", "dawn" => "in_progress", "day" => "planned",
              "voting" => "planned", "completed" => "completed" }
    tag.span(safe_join([ icon(icons.fetch(game.status)), t("phases.#{game.status}") ]),
             class: "status-chip status-#{kinds.fetch(game.status)}")
  end

  # The address players type, without the scheme: "werewolf.example.com/play".
  # From the app's address (Admin > Settings), since live updates render
  # without a request to take a host from.
  def play_address
    "#{public_host}#{new_play_path}"
  end

  # The TV's address without the scheme, for saying and typing.
  def tv_address(user)
    "#{public_host}#{tv_path(user.username)}"
  end

  # The QR code the TV shows while a game is being set up: it opens the
  # game's join page, code filled in. Drawn as an inline SVG (no script),
  # dark squares only; the CSS gives it the white box and quiet zone
  # scanners need, in dark mode too.
  def join_qr_code(game)
    base = (AppSettings.app_url.presence || request.base_url).to_s.delete_suffix("/")
    svg = RQRCode::QRCode.new("#{base}#{play_path(game.join_code)}", level: :m)
      .as_svg(use_path: true, viewbox: true, offset: 0, color: "000", fill: "fff",
              svg_attributes: { role: "img", "aria-label": t("tvs.screen.qr_label") })
      .sub(/\A<\?xml[^>]*>/, "")
    svg.html_safe # rubocop:disable Rails/OutputSafety -- rqrcode's own markup, from our own URL
  end

  def public_host
    (AppSettings.app_url.presence || (request.base_url if respond_to?(:request) && request)).to_s
      .sub(%r{\Ahttps?://}, "").delete_suffix("/")
  end
end
