class GamesController < GmController
  before_action :set_game, only: %i[show edit update destroy]

  # The GM's screen follows the game without reloading: players joining from
  # their phones, a second device moving the phase on (Game#broadcast_to_gm).
  # Morph, so the page patches in place and half-typed fields stay.
  def index
    @active_games = current_user.games.unfinished.order(updated_at: :desc)
    @past_games = current_user.games.completed.order(updated_at: :desc).limit(50)
    @player_counts = Player.where(game_id: @active_games.map(&:id) + @past_games.map(&:id)).group(:game_id).count
  end

  # Opening a game that's being set up puts it on the TV, so its join code
  # is there for anyone who still needs it; unless another game is being
  # played right now.
  def show
    current_user.show_on_tv(@game) if @game.setup? && !current_user.tv_game&.active?
    @game.load_table
  end

  def new
    @game = current_user.games.new(flavor: current_user.games.order(:created_at).last&.flavor || "werewolf",
                                   name: default_name)
    @previous = current_user.games.latest_with_players
  end

  def create
    @game = current_user.games.new(game_params)
    # "Same people as last time": the GM's own game, or nobody.
    @previous = current_user.games.find_by(id: params[:bring_players_from].presence)
    on_tv = current_user.tv_game

    saved = Game.transaction do
      @game.save && (@previous.nil? || @game.seat_players_from!(@previous) || true)
    end
    if saved
      current_user.show_on_tv(@game, replacing: on_tv)
      @previous&.send_phones_along unless @previous == on_tv
      redirect_to @game, notice: t("flash.games.created", name: @game.name)
    else
      @previous = current_user.games.latest_with_players
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @game.update(game_params)
      @game.broadcast_tv
      # Werewolf to Mafia, or a new name: phones show both.
      @game.send_phones_along
      redirect_to @game, notice: t("flash.games.updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @game.active?
      redirect_to @game, alert: t("flash.games.cannot_delete_active")
      return
    end

    @game.destroy!
    current_user.broadcast_tv
    redirect_to games_path, notice: t("flash.games.deleted", name: @game.name), status: :see_other
  end

  private

  def set_game
    @game = current_user.games.find(params[:id])
  end

  def game_params
    params.expect(game: [ :name, :role_reveal, :flavor ])
  end

  # "Saturday night", so the GM can just tap Create.
  def default_name
    t("games.new.default_name", day: l(Date.current, format: "%A"))
  end
end
