# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_23_000000) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "game_events", force: :cascade do |t|
    t.integer "game_id", null: false
    t.integer "day_number", null: false
    t.string "phase"
    t.string "event_type", null: false
    t.text "description", null: false
    t.boolean "public", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["game_id"], name: "index_game_events_on_game_id"
  end

  create_table "games", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "name", null: false
    t.integer "status", default: 0, null: false
    t.integer "day_number", default: 0, null: false
    t.string "role_reveal", default: "never", null: false
    t.string "flavor", default: "werewolf", null: false
    t.string "join_code"
    t.string "winning_team"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["join_code"], name: "index_games_on_join_code"
    t.index ["user_id"], name: "index_games_on_user_id"
  end

  create_table "invitations", force: :cascade do |t|
    t.integer "invited_by_id"
    t.string "email"
    t.string "note"
    t.string "token", null: false
    t.datetime "expires_at", null: false
    t.datetime "accepted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_invitations_on_email"
    t.index ["invited_by_id"], name: "index_invitations_on_invited_by_id"
    t.index ["token"], name: "index_invitations_on_token", unique: true
  end

  create_table "night_actions", force: :cascade do |t|
    t.integer "game_id", null: false
    t.integer "day_number", null: false
    t.integer "actor_player_id", null: false
    t.string "action_type", null: false
    t.integer "target_player_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_player_id"], name: "index_night_actions_on_actor_player_id"
    t.index ["game_id"], name: "index_night_actions_on_game_id"
    t.index ["target_player_id"], name: "index_night_actions_on_target_player_id"
  end

  create_table "passkeys", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "external_id", null: false
    t.binary "public_key", null: false
    t.integer "algorithm", null: false
    t.integer "sign_count", default: 0, null: false
    t.string "transports"
    t.boolean "backed_up", default: false, null: false
    t.string "name", null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["external_id"], name: "index_passkeys_on_external_id", unique: true
    t.index ["user_id"], name: "index_passkeys_on_user_id"
  end

  create_table "players", force: :cascade do |t|
    t.integer "game_id", null: false
    t.string "name", null: false
    t.string "role_key"
    t.boolean "alive", default: true, null: false
    t.integer "seat_number", null: false
    t.integer "eliminated_on_day"
    t.string "eliminated_how"
    t.string "silence_override"
    t.integer "ability_restores", default: 0, null: false
    t.string "claim_digest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "claim_pending", default: false, null: false
    t.index ["claim_digest"], name: "index_players_on_claim_digest"
    t.index ["game_id", "claim_digest"], name: "index_players_on_game_id_and_claim_digest", unique: true
    t.index ["game_id", "seat_number"], name: "index_players_on_game_id_and_seat_number", unique: true
    t.index ["game_id"], name: "index_players_on_game_id"
  end

  create_table "settings", force: :cascade do |t|
    t.string "key", null: false
    t.text "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_settings_on_key", unique: true
  end

  create_table "sign_in_links", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "token_digest", null: false
    t.string "code_digest"
    t.integer "code_attempts", default: 0, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_digest"], name: "index_sign_in_links_on_token_digest", unique: true
    t.index ["user_id"], name: "index_sign_in_links_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.string "remember_token"
    t.string "session_token"
    t.string "first_name", null: false
    t.string "last_name"
    t.string "color", default: "#6366f1", null: false
    t.string "username", null: false
    t.string "locale"
    t.boolean "admin", default: false, null: false
    t.string "last_seen_version"
    t.string "webauthn_id"
    t.text "otp_secret"
    t.datetime "otp_enabled_at"
    t.integer "otp_last_used_step"
    t.text "otp_recovery_codes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "browser_locale"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["username"], name: "index_users_on_username", unique: true
    t.index ["webauthn_id"], name: "index_users_on_webauthn_id", unique: true
  end

  create_table "votes", force: :cascade do |t|
    t.integer "game_id", null: false
    t.integer "day_number", null: false
    t.integer "voter_player_id", null: false
    t.integer "target_player_id"
    t.boolean "mayor_decree", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["game_id", "day_number", "voter_player_id"], name: "index_votes_on_game_id_and_day_number_and_voter_player_id", unique: true
    t.index ["game_id"], name: "index_votes_on_game_id"
    t.index ["target_player_id"], name: "index_votes_on_target_player_id"
    t.index ["voter_player_id"], name: "index_votes_on_voter_player_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "game_events", "games"
  add_foreign_key "games", "users"
  add_foreign_key "invitations", "users", column: "invited_by_id", on_delete: :nullify
  add_foreign_key "night_actions", "games"
  add_foreign_key "night_actions", "players", column: "actor_player_id"
  add_foreign_key "night_actions", "players", column: "target_player_id"
  add_foreign_key "passkeys", "users"
  add_foreign_key "players", "games"
  add_foreign_key "sign_in_links", "users"
  add_foreign_key "votes", "games"
  add_foreign_key "votes", "players", column: "target_player_id"
  add_foreign_key "votes", "players", column: "voter_player_id"
end
