# Players' phones, no account needed (like typing a party game's room code):
#
#   /play         type the game's four-letter code
#   /play/KQWX    tap your name (or, during setup, add yourself), then your
#                 card: your role, covered until you tap it, with its rules
#
# A phone is known by a random device token in a signed, permanent cookie.
# Claiming a seat stores only the token's SHA-256 on the player
# (Player#claim_digest). One seat per phone per game, one phone per seat;
# the GM can free a seat (PlayersController#unclaim).
#
# The one rule: a phone only ever sees its own seat's role. Nothing here
# renders another player's role, and the card's live stream is named by the
# seat's claim (Player#card_stream).
class PlaysController < ApplicationController
  DEVICE_COOKIE = :device

  # Guessing codes is slow on purpose: after this many wrong ones in a
  # minute, an address can't open any game it isn't already seated in. Only
  # wrong codes count. Everyone at the table is on the same wifi, so one
  # address, and every phone fetches its card at every step of the game.
  WRONG_CODES_PER_MINUTE = 20
  # Taking seats, for a whole table at once.
  rate_limit to: 60, within: 1.minute, only: %i[claim join photo leave], name: "play-seat", with: -> { turn_away }

  before_action :set_game, except: %i[new find]
  before_action :set_me, except: %i[new find]

  layout "play"

  def new
    # Back on /play with a seat in a game still going: straight to the card.
    @recent = recent_game
  end

  def find
    game = Game.find_by_join_code(params[:code])
    count_wrong_code unless game
    if too_many_wrong_codes?
      turn_away
    elsif game
      redirect_to play_path(game.join_code)
    else
      redirect_to new_play_path(code: params[:code].to_s.upcase.first(8)),
        alert: t("plays.flash.no_game", code: params[:code].to_s.upcase.strip.first(8))
    end
  end

  def show
    # Never written to the phone's disk: it may show a role, and phones get
    # passed round the table.
    response.headers["Cache-Control"] = "no-store"
    # The GM has moved on to a new game: go there. To this phone's seat if
    # it was brought along (a rematch, or "bring the people"), where it
    # waits for the first night; otherwise to the join page.
    if (next_game = next_game_for_phone)
      redirect_to play_path(next_game.join_code)
      return
    end
    return if @me

    @open_seats = @game.players.where(claim_digest: nil).with_attached_photo
    @player = @game.players.new
  end

  # "That's me": take an open seat.
  def claim
    if @me
      redirect_to play_path(@game.join_code)
      return
    end

    player = @game.players.find_by(id: params[:player_id])
    # Once roles are dealt and the game is going, anyone could type the code
    # and tap someone else's name to read their role: the GM says it's
    # really them first.
    pending = !@game.setup?
    taken = player && Player.where(id: player.id, claim_digest: nil)
      .update_all(claim_digest: device_digest, claim_pending: pending, updated_at: Time.current)
    if taken == 1
      player.reload
      @game.broadcast_to_gm
      @game.broadcast_tv
      notice = pending ? t("plays.flash.ask_gm", name: player.name) : t("plays.flash.welcome", name: player.name)
      redirect_to play_path(@game.join_code), notice: notice
    else
      redirect_to play_path(@game.join_code), alert: t("plays.flash.seat_taken")
    end
  end

  # Not on the GM's list yet: add yourself (setup only).
  def join
    if @me
      redirect_to play_path(@game.join_code)
      return
    end
    unless @game.setup?
      redirect_to play_path(@game.join_code), alert: t("plays.flash.started")
      return
    end

    @player = @game.players.new(name: params.dig(:player, :name), photo: params.dig(:player, :photo).presence,
                                claim_digest: device_digest)
    begin
      @player.save
    rescue ActiveRecord::RecordNotUnique
      # Two phones joining at once took the same seat (or this phone
      # already holds one): try once more for a fresh seat.
      @player.seat_number = nil
      @player.save rescue ActiveRecord::RecordNotUnique
    end
    if @player.persisted?
      @game.broadcast_to_gm
      @game.broadcast_tv
      redirect_to play_path(@game.join_code), notice: t("plays.flash.welcome", name: @player.name)
    else
      @open_seats = @game.players.where(claim_digest: nil).with_attached_photo
      render :show, status: :unprocessable_content
    end
  end

  # A new face (or none) for your seat.
  def photo
    return redirect_to(play_path(params[:code])) unless @me
    # It goes on the TV: not until the GM says this phone is really them.
    return redirect_to(play_path(@game.join_code), alert: t("plays.flash.photo_after_ok")) if @me.awaiting_approval?

    if @me.update(params.expect(player: [ :photo, :remove_photo ]))
      @game.broadcast_to_gm
      @game.broadcast_tv
      redirect_to play_path(@game.join_code), notice: t(@me.photo_saved? ? "plays.flash.photo_saved" : "plays.flash.photo_removed")
    else
      redirect_to play_path(@game.join_code), alert: @me.errors.full_messages.to_sentence
    end
  end

  # "That's not me": give the seat back.
  def leave
    if @me
      @me.update!(claim_digest: nil, claim_pending: false)
      @game.broadcast_to_gm
    end
    redirect_to play_path(@game.join_code), notice: t("plays.flash.left"), status: :see_other
  end

  private

  def set_game
    @game = Game.find_by_join_code(params[:code])
    return if @game

    count_wrong_code
    return turn_away if too_many_wrong_codes?

    redirect_to new_play_path, alert: t("plays.flash.no_game", code: params[:code].to_s.upcase)
  end

  def set_me
    token = cookies.signed[DEVICE_COOKIE]
    @me = @game.players.find_by(claim_digest: Player.digest_device(token)) if token.present?
    return turn_away if @me.nil? && too_many_wrong_codes?

    device_token # a new phone gets its cookie now, before it takes a seat
  end

  # Past a limit, a right code has to look exactly like a wrong one, or
  # guessing goes on at full speed: no device cookie, and never in the GM's
  # language (switch_locale finds it from the code).
  def turn_away
    message = I18n.with_locale(browser_locale || I18n.default_locale) { t("plays.flash.too_many") }
    redirect_to new_play_path, alert: message
  end

  def count_wrong_code
    self.class.cache_store.increment(wrong_codes_key, 1, expires_in: 1.minute)
  end

  def too_many_wrong_codes?
    self.class.cache_store.read_counter(wrong_codes_key).to_i > WRONG_CODES_PER_MINUTE
  end

  # By network for IPv6: one home (or one guesser) has a whole /64 to pick
  # addresses from.
  def wrong_codes_key
    ip = IPAddr.new(request.remote_ip).native
    "play-wrong-codes:#{ip.ipv6? ? ip.mask(64) : ip}"
  end

  # The phone's token, made the first time it's needed. httponly: no script
  # on the page can read it.
  def device_token
    cookies.signed[DEVICE_COOKIE].presence || begin
      token = SecureRandom.urlsafe_base64(32)
      cookies.permanent.signed[DEVICE_COOKIE] = { value: token, httponly: true, same_site: :lax }
      token
    end
  end

  def device_digest
    @device_digest ||= Player.digest_device(device_token)
  end

  # This GM's newer, unfinished game in which this phone holds a seat; or,
  # once this game is off the TV, the newer game the TV shows for joining.
  # A game in play keeps its phones: they move on once it's over.
  def next_game_for_phone
    return if @game.active?

    newer = @game.user.games.unfinished.where(created_at: @game.created_at..).where.not(id: @game.id)
    return if newer.none? # nearly always, and every phone asks

    token = cookies.signed[DEVICE_COOKIE]
    seated = token.present? &&
      newer.joins(:players).where(players: { claim_digest: Player.digest_device(token) }).order(created_at: :desc).first
    return seated if seated

    on_tv = @game.user.tv_game
    on_tv if on_tv && on_tv != @game && on_tv.setup? && newer.exists?(on_tv.id)
  end

  # The newest unfinished game this phone holds a seat in.
  def recent_game
    token = cookies.signed[DEVICE_COOKIE]
    return if token.blank?

    Player.joins(:game).merge(Game.unfinished).where(claim_digest: Player.digest_device(token))
      .order(updated_at: :desc).first&.game
  end

  # A player's phone speaks its own browser's language; the GM's when the
  # browser's isn't one the app has.
  def switch_locale(&)
    I18n.with_locale(browser_locale || Game.find_by_join_code(params[:code])&.user&.locale.presence || I18n.default_locale, &)
  end
end
