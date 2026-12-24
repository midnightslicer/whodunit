class Player < ApplicationRecord
  ELIMINATION_CAUSES = %w[night_kill day_vote gm_override].freeze
  SILENCE_OVERRIDES = %w[silenced unsilenced].freeze

  include SmallPhoto

  # A face for the TV and the GM's screens, added from the player's own
  # phone when they join (or by the GM). Shrunk in the browser. Players have
  # no account, so their photos don't stay: hidden PHOTO_LIFETIME after the
  # upload, and deleted by PlayerPhotoSweepJob. A rematch shares the same
  # upload, so it doesn't extend the clock.
  small_photo :photo
  PHOTO_LIFETIME = 24.hours

  # small_photo defines photo_saved? on this class, so wrap it by name.
  alias_method :photo_stored?, :photo_saved?
  def photo_saved?
    photo_stored? && photo.blob.created_at > PHOTO_LIFETIME.ago
  end

  # Deletes every player photo uploaded more than PHOTO_LIFETIME ago, with
  # every seat that shares it.
  def self.purge_expired_photos!(now: Time.current)
    ActiveStorage::Blob.joins(:attachments)
      .where(active_storage_attachments: { record_type: "Player", name: "photo" })
      .where(active_storage_blobs: { created_at: ...(now - PHOTO_LIFETIME) })
      .distinct.find_each do |blob|
        ActiveStorage::Attachment.where(blob_id: blob.id).delete_all
        blob.purge
      end
  end

  belongs_to :game

  # Votes and night actions hold NOT NULL / nullable FKs onto players, so a
  # player (or a whole game/account teardown, which destroys players) must
  # remove them first or SQLite rejects the delete. A vote or action aimed at
  # a removed player is meaningless, so those go too rather than nullify.
  has_many :votes_cast, class_name: "Vote", foreign_key: :voter_player_id,
    inverse_of: :voter_player, dependent: :destroy
  has_many :votes_received, class_name: "Vote", foreign_key: :target_player_id,
    inverse_of: :target_player, dependent: :destroy
  has_many :night_actions_performed, class_name: "NightAction", foreign_key: :actor_player_id,
    inverse_of: :actor_player, dependent: :destroy
  has_many :night_actions_received, class_name: "NightAction", foreign_key: :target_player_id,
    inverse_of: :target_player, dependent: :destroy

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 40 },
    uniqueness: { scope: :game_id, case_sensitive: false, message: :taken_at_table }
  validates :seat_number, presence: true, uniqueness: { scope: :game_id }
  # Someone new sits at the end of the table, whichever way they joined.
  before_validation(on: :create) { self.seat_number ||= (game.players.maximum(:seat_number) || 0) + 1 if game }
  validates :role_key, inclusion: { in: Roles::REGISTRY.keys }, allow_nil: true
  validates :eliminated_how, inclusion: { in: ELIMINATION_CAUSES }, allow_nil: true
  validates :silence_override, inclusion: { in: SILENCE_OVERRIDES }, allow_nil: true

  scope :alive, -> { where(alive: true) }
  scope :eliminated, -> { where(alive: false) }

  after_update_commit -> { game.broadcast_tv },
    if: -> { saved_change_to_alive? || saved_change_to_silence_override? || saved_change_to_claim_digest? }
  # The player's own phone: a new role, out or back in, a new name. A seat
  # freed or given back tells the phone that held it, which then shows the
  # seat picker.
  after_update_commit :broadcast_card,
    if: -> { saved_change_to_role_key? || saved_change_to_alive? || saved_change_to_name? || saved_change_to_claim_pending? }
  # At dawn nobody knows yet who died tonight, so when the GM undoes a death
  # every phone hears: one hearing alone would know it had been killed.
  after_update_commit -> { game.send_phones_along }, if: -> { saved_change_to_alive? && game.dawn? }
  after_update_commit -> { LiveUpdates.refresh(self, :card, claim_digest_before_last_save) },
    if: -> { saved_change_to_claim_digest? && claim_digest_before_last_save.present? }

  # Taken off the table (or the whole game deleted): the phone finds out now,
  # not whenever it's next opened.
  # A block, not :broadcast_card again: Rails keeps one commit callback per
  # method name, so naming it here would switch off the one above.
  after_destroy_commit -> { broadcast_card }

  # A phone's device token (a random secret in its cookie) as it's stored:
  # only its SHA-256, so the database never holds anything that opens a card.
  def self.digest_device(token)
    Digest::SHA256.hexdigest(token.to_s) if token.present?
  end

  def role_class
    Roles::REGISTRY.fetch(role_key) if role_key
  end

  def role_name = role_class&.display_name(game)

  def claimed? = claim_digest.present?

  # A phone that took this seat after the game started, waiting for the GM
  # to say it's really them. Until then it sees no role (plays/_card).
  def awaiting_approval? = claimed? && claim_pending?

  def claimed_by?(device_token)
    claimed? && ActiveSupport::SecurityUtils.secure_compare(claim_digest, self.class.digest_device(device_token).to_s)
  end

  # This seat's phone hears its card here. The name holds the claim, so a
  # seat the GM frees (or another phone claims) is a new stream: the old
  # phone keeps a stream nobody broadcasts to.
  def card_stream
    [ self, :card, claim_digest ]
  end

  # Tells the player's phone to fetch its card again. Only "refresh" goes
  # over the wire, never a role: the phone asks for its own page, with its
  # own cookie and in its own language. The stream is this seat's and this
  # claim's alone.
  def broadcast_card
    LiveUpdates.refresh(*card_stream) if claimed?
  end

  # Effect keys applied to this player, contributed by any role in play,
  # then patched by the GM's silence override (which lasts until the next
  # night begins, same lifespan as a role-inflicted silence). The GM dawn
  # screen reads this directly to brief the GM before the results go public.
  # inflicted: Game#inflicted_effects, for a page that asks about the whole
  # table (GamesHelper#role_effects works it out once).
  def role_effects(inflicted = game.inflicted_effects)
    effects = alive? ? inflicted.fetch(id, []) : []
    case silence_override
    when "silenced" then effects | [ :silenced ]
    when "unsilenced" then effects - [ :silenced ]
    else effects
    end
  end

  # Public-facing view of role_effects: badges on the TV, GM roster and
  # voting form only show once the night's results are announced, so dawn
  # stays spoiler-free.
  def status_effects
    return [] unless game.effects_public?

    role_effects
  end

  # The player's one-use role ability key (:shot, :decree), or nil for
  # roles without one. Drives the GM roster badge and the restore override.
  def one_use_ability = role_class&.one_use_ability

  def one_use_available?
    role_class.one_use_available?(game, self)
  end

  def eliminate!(how:, day: game.day_number)
    update!(alive: false, eliminated_how: how, eliminated_on_day: day)
    role_class&.on_death(game, self)
  end

  def revive!
    update!(alive: true, eliminated_how: nil, eliminated_on_day: nil)
  end
end
