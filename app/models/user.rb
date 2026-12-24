class User < ApplicationRecord
  # Devise, passkeys, two-step verification and sign-in links. No
  # :registerable: accounts come only from setup and invitations.
  include HearthAuth::Authenticatable

  PALETTE = %w[
    #6366f1 #8b5cf6 #ec4899 #f43f5e #ef4444 #f97316 #f59e0b #eab308
    #84cc16 #22c55e #10b981 #14b8a6 #06b6d4 #0ea5e9 #3b82f6 #64748b
    #a8a29e #d97706 #9333ea #0f766e
  ].freeze

  # The TV screen's address is /watch/<username>: short, typed on a TV
  # remote, so lowercase letters, digits and dashes only.
  USERNAME = /\A[a-z0-9](?:[a-z0-9-]{1,28}[a-z0-9])\z/
  # Paths a username would shadow or confuse.
  RESERVED_USERNAMES = %w[admin account play watch setup users invitations games up assets rails].freeze

  # How long the TV keeps a finished game's results up before it goes back
  # to waiting for the next game.
  RESULTS_VISIBLE_FOR = 1.hour
  # A game being set up shows its join code on the TV while it's fresh.
  SETUP_VISIBLE_FOR = 12.hours

  include SmallPhoto

  small_photo :avatar

  has_many :games, dependent: :destroy
  has_many :invitations_sent, class_name: "Invitation", foreign_key: :invited_by_id, dependent: :nullify

  normalizes :first_name, with: ->(name) { name.squish }
  normalizes :last_name, with: ->(name) { name.squish.presence }
  normalizes :username, with: ->(name) { name.strip.downcase }

  validates :first_name, presence: true, length: { maximum: 60 }
  validates :last_name, length: { maximum: 60 }
  validates :color, format: { with: /\A#[0-9a-fA-F]{6}\z/, message: "must be a 6-digit hex color" }
  validates :username, presence: true, uniqueness: true,
    format: { with: USERNAME, message: "can only use lowercase letters, numbers and dashes (3 to 30)" },
    exclusion: { in: RESERVED_USERNAMES, message: "is taken" }
  validates :locale, inclusion: { in: %w[en es] }, allow_blank: true

  # The colour picker's "Custom color" box. It has its own name so it can't
  # override the palette swatch (both used to post user[color], and the box,
  # prefilled with the old colour, came last and won). Filled in, it wins.
  attr_accessor :custom_color

  before_validation :apply_custom_color
  before_validation :normalize_color
  before_validation :suggest_username, on: :create
  # Someone new has nothing to catch up on: "What's new" waits for the next version.
  before_create { self.last_seen_version ||= AppVersion::CURRENT }

  scope :by_name, -> { order(:first_name, :last_name) }

  def self.suggested_color
    (PALETTE - pluck(:color)).sample || PALETTE.sample
  end

  # A free username from a first name: "sam", else "sam-2", "sam-3"...
  def self.suggested_username(from)
    base = from.to_s.unicode_normalize(:nfkd).downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")[0, 24]
    base = "gm" if base.length < 3 || RESERVED_USERNAMES.include?(base)
    candidates = [ base, *(2..99).map { |n| "#{base}-#{n}" } ]
    candidates.find { |name| !exists?(username: name) } || "#{base}-#{SecureRandom.hex(3)}"
  end

  # The name shown around the app: first names, as the family says them.
  def display_name = first_name

  def full_name = [ first_name, last_name ].compact_blank.join(" ")

  # What the TV screen shows right now: the game in play, if there is one.
  # Otherwise whichever the GM touched last: a game that ended within the
  # hour (its result), or one being set up today (its join code). So a new
  # game (or the GM opening one still being set up) takes over the TV, even
  # straight after another game's result, but never mid-game.
  def tv_game
    games.active.first || games.completed.where(updated_at: RESULTS_VISIBLE_FOR.ago..)
      .or(games.setup.where(updated_at: SETUP_VISIBLE_FOR.ago..))
      .order(updated_at: :desc, id: :desc).first
  end

  # Puts `game` on the TV and tells the phones on the game it replaces to
  # look again: they move to the new game (PlaysController#show).
  def show_on_tv(game, replacing: tv_game)
    return if replacing == game

    game.touch if game.setup? && tv_game != game
    broadcast_tv
    replacing&.send_phones_along
  end

  # The language the TV speaks: the one picked on the account page, else the
  # one this GM's own browser last ran a game in (GmController).
  def tv_locale = locale.presence || browser_locale.presence

  # Re-renders the TV for whatever tv_game is now, in the GM's language.
  def broadcast_tv
    LiveUpdates.send_once([ :tv, id ]) { broadcast_tv_now }
  end

  private

  def broadcast_tv_now
    I18n.with_locale(tv_locale || I18n.default_locale) do
      # Morphed, not swapped: the photos and the roster's fitted layout
      # (tv_fit_controller.js) stay put, and only what changed updates.
      broadcast_replace_to [ self, :tv ], target: "tv", partial: "tvs/screen", locals: { user: self, game: tv_game&.load_table },
        attributes: { method: :morph }
    end
  end

  def apply_custom_color
    self.color = custom_color if custom_color.present?
  end

  def normalize_color
    self.color = color.to_s.strip.downcase.presence || PALETTE.first
    self.color = "##{color}" unless color.start_with?("#")
  end

  def suggest_username
    self.username = self.class.suggested_username(first_name) if username.blank?
  end
end
