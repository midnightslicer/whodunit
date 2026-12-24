class Game < ApplicationRecord
  # werewolf or mafia: chosen when the game is made, fixed once it starts.
  # Only the words change (role names, teams, prompts, announcements); the
  # rules are the same. See #t.
  FLAVORS = %w[werewolf mafia].freeze

  # Letters for join codes: no I or O (they read as 1 and 0 on a TV).
  CODE_LETTERS = %w[A B C D E F G H J K L M N P Q R S T U V W X Y Z].freeze
  CODE_LENGTH = 4
  # Codes nobody wants to read out at the table.
  RUDE_CODES = %w[ANAL ARSE BUTT COCK CRAP CUNT DAMN DICK DYKE FAGS FUCK GOOK HELL HOMO JERK
                  KIKE KILL NAZI PAKI PISS POOP PORN PRIC PUSS RAPE SEXY SHAG SHIT SLAG SLUT SPIC
                  SUCK TITS TWAT WANK WHOR].freeze

  belongs_to :user

  has_many :players, -> { order(:seat_number) }, dependent: :destroy, inverse_of: :game
  has_many :night_actions, dependent: :destroy
  has_many :votes, dependent: :destroy
  has_many :game_events, dependent: :destroy

  # dawn sits between night and day: the GM announces the night's results
  # before they go public. It was added after voting=3/completed=4 shipped
  # in Mafia, hence the out-of-order integer.
  enum :status, { setup: 0, night: 1, day: 2, voting: 3, completed: 4, dawn: 5 }, default: :setup

  # What the TV shows when a player dies: nothing, the role on any death,
  # or the role only on day-vote eliminations.
  enum :role_reveal, { never: "never", on_death: "on_death", on_vote: "on_vote" },
    default: :never, prefix: true, validate: true

  validates :name, presence: true, length: { maximum: 80 }
  validates :flavor, inclusion: { in: FLAVORS }
  validate :flavor_fixed_once_started, on: :update

  before_create :assign_join_code

  scope :active, -> { where.not(status: [ :setup, :completed ]) }
  # Games players can still join or follow on their phones.
  scope :unfinished, -> { where.not(status: :completed) }

  # One in-progress game per GM: the TV screen follows "the" active game,
  # so a second one may not start until the first ends.
  validate :only_one_active_game_per_user, if: -> { status_changed? && active? }

  after_update_commit :broadcast_changes,
    if: -> { saved_change_to_status? || saved_change_to_day_number? || saved_change_to_winning_team? }

  # The game being joined at /play: unfinished, by its four letters.
  # The game a code opens: one being set up or played, or one that ended
  # in the last hour (so phones show who won, as the TV does). A code is
  # only unique among unfinished games, so an unfinished one wins.
  def self.find_by_join_code(code)
    code = code.to_s.upcase.gsub(/[^A-Z]/, "")
    return unless code.length == CODE_LENGTH

    unfinished.find_by(join_code: code) ||
      completed.where(join_code: code, updated_at: User::RESULTS_VISIBLE_FOR.ago..).order(updated_at: :desc).first
  end

  def self.unused_join_code
    loop do
      code = Array.new(CODE_LENGTH) { CODE_LETTERS.sample(random: SecureRandom) }.join
      next if RUDE_CODES.include?(code)
      return code unless unfinished.exists?(join_code: code)
    end
  end

  # This game's words: "flavors.werewolf.roles.mafia.name" ("Werewolf") if
  # the flavor has its own, else the shared "roles.mafia.name" ("Mafia").
  # The shared words are Mafia's, so a mafia game finds them all there.
  #
  # Plain words are remembered on this record, by language and flavor: a page
  # names the same few roles for every seat.
  def t(key, **options)
    return translate(key, **options) if options.any?

    ((@words ||= {})[[ I18n.locale, flavor ]] ||= {})[key.to_s] ||= translate(key)
  end

  def werewolf? = flavor == "werewolf"

  def broadcast_changes
    broadcast_tv
    TvExpiryJob.set(wait: User::RESULTS_VISIBLE_FOR + 1.minute).perform_later(user) if completed?
    players.each(&:broadcast_card)
    broadcast_to_gm
  end

  # The TV screen (/watch/<username>) follows whatever game it should be
  # showing (User#tv_game); re-render it in the GM's language.
  # The same people in the same seats as `original`, for the next game:
  # names, photos, and the phones that held each seat. Call
  # original.send_phones_along afterwards (outside the transaction) to move
  # those phones over.
  def seat_players_from!(original)
    original.players.order(:seat_number).each_with_index do |player, index|
      copy = players.create!(name: player.name, seat_number: index + 1, claim_digest: player.claim_digest,
                               claim_pending: player.claim_pending)
      copy.photo.attach(player.photo.blob) if player.photo_saved?
    end
  end

  # Tells each phone on this game to look again; one that holds a seat in
  # the GM's newer game goes there (PlaysController#show).
  def send_phones_along
    players.each(&:broadcast_card)
  end

  # The game the GM would most likely bring the players over from: their
  # latest one with anyone at the table.
  def self.latest_with_players
    joins(:players).distinct.order(created_at: :desc).first
  end

  def broadcast_tv
    user.broadcast_tv
  end

  # The GM's own screen, open on another device (or the same phone after
  # a player joins): a morph refresh, so typed drafts stay (keep_draft).
  def broadcast_to_gm
    LiveUpdates.refresh(self, :gm)
  end

  # In progress: started but not over (night/day/voting/dawn).
  def active?
    !setup? && !completed?
  end

  # winning_team holds a team ("town"/"mafia") or a solo-winning neutral
  # role's key ("jester"); winners.* covers all of them.
  def winning_team_name
    t("winners.#{winning_team}") if winning_team
  end

  def roles_in_play
    players.pluck(:role_key).uniq.compact.filter_map { |key| Roles::REGISTRY[key] }
  end

  # What the roles in play are doing to the living today, by player id:
  # { 12 => [ :silenced ] }. One question per role for the whole table,
  # rather than one per role per player.
  def inflicted_effects
    roles_in_play.map { |role| role.status_effects(self) }
      .reduce({}) { |all, effects| all.merge(effects) { |_, a, b| a | b } }
  end

  # Badges for those effects show once the night's results are announced.
  def effects_public? = day? || voting?

  # Everyone at the table with their photos, fetched in one go, for a page
  # or the TV to go through `players` as often as it likes. Only for
  # showing: a resolver reads players afresh, as they change under it.
  def load_table
    ActiveRecord::Associations::Preloader.new(records: [ self ], associations: { players: { photo_attachment: :blob } }).call
    self
  end

  # Roles that need a night-action prompt this night: has_night_action?,
  # at least one living player holding the role, and the action still
  # available (night_action_available?, e.g. the Vigilante's one bullet).
  # Always in the role list's order (Roles::REGISTRY), so the night screen
  # asks in the same order every night, whoever has died.
  def active_night_roles
    living = players.alive.distinct.pluck(:role_key)
    Roles::REGISTRY.values.select do |role|
      living.include?(role.key) && role.has_night_action? && role.night_action_available?(self)
    end
  end

  # Public-facing view of the game during dawn: the TV shows the dawn phase
  # itself, but anything derived from the night's results (deaths, events,
  # status badges) keeps treating the night as still in progress until the
  # GM has announced them.
  def public_status
    dawn? ? "night" : status
  end

  def publicly_alive?(player)
    player.alive? || (dawn? && player.eliminated_on_day == day_number && player.eliminated_how == "night_kill")
  end

  def public_announced_events
    scope = game_events.public_events
    dawn? ? scope.where.not(day_number: day_number, phase: "night") : scope
  end

  def reveal_role_on_night_kill?
    role_reveal_on_death?
  end

  # Whether this dead player's role is public: with on_vote, only
  # day-vote eliminations reveal (not night kills or GM overrides).
  def reveal_role_for?(player)
    return false if role_reveal_never?
    return true if role_reveal_on_death?
    player.eliminated_how == "day_vote"
  end

  # Puts the players in this seat order (ids, first seat first); anyone
  # missing from the list keeps their order after the rest. Seats are only
  # for display (every list follows them), so this works mid-game too.
  def arrange_seats!(ordered_ids)
    ids = players.ids
    ordered = ordered_ids.map(&:to_i) & ids
    ordered += ids - ordered
    transaction do
      # Negative first: the unique seat index would trip over a swap.
      ordered.each_with_index { |id, index| players.where(id: id).update_all(seat_number: -(index + 1)) }
      players.update_all("seat_number = -seat_number")
    end
    broadcast_tv
  end

  def log_event!(event_type:, description:, public: false, phase: status)
    game_events.create!(
      day_number: day_number,
      phase: phase,
      event_type: event_type,
      description: description,
      public: public
    )
  end

  private

  def translate(key, **options)
    I18n.t("flavors.#{flavor}.#{key}", **options, default: [ :"#{key}", *Array(options[:default]) ])
  end

  def assign_join_code
    self.join_code ||= self.class.unused_join_code
  end

  def flavor_fixed_once_started
    errors.add(:flavor, :fixed) if flavor_changed? && !setup?
  end

  def only_one_active_game_per_user
    return unless user && user.games.active.where.not(id: id).exists?

    errors.add(:base, :another_active_game)
  end
end
