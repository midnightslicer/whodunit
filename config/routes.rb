Rails.application.routes.draw do
  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  # Sign-in (password, passkey, email link, two-step), first-run setup,
  # invitation links and the account's security actions: Hearth Auth.
  hearth_auth_routes controllers: { setup: "setup", invitations: "invitations" }
  post "setup/restore", to: "setup#restore", as: :setup_restore

  # --- No sign-in: the TV and the players' phones -------------------------
  # The TV screen: the GM's game as the table should see it, live.
  get "watch/:username", to: "tvs#show", as: :tv, constraints: { username: /[^\/]+/ }
  # Players join with the game's four-letter code, take their seat, and see
  # their own role (and only theirs) on their phone.
  get "play", to: "plays#new", as: :new_play
  post "play", to: "plays#find", as: :find_play
  scope "play/:code", constraints: { code: /[A-Za-z]{4}/ } do
    get "/", to: "plays#show", as: :play
    post "seat", to: "plays#claim", as: :play_seat
    delete "seat", to: "plays#leave"
    post "join", to: "plays#join", as: :play_join
    patch "photo", to: "plays#photo", as: :play_photo
  end
  # Players' photos for pages without sign-in, by an expiring signed link.
  get "photos/:signed_id", to: "player_photos#show", as: :player_photo

  # --- Signed in: running your games --------------------------------------
  root to: "games#index"

  resources :games do
    resources :players, only: %i[create update destroy] do
      delete :claim, on: :member, to: "players#unclaim"
      patch :claim, on: :member, to: "players#approve_claim"
    end
    resource :seating, only: :update
    resource :role_assignment, only: :create
    resource :start, only: :create, controller: "game_starts"
    resource :ending, only: :create, controller: "game_endings"
    resource :night_resolution, only: :create
    resource :phase_advance, only: :create
    resource :vote_resolution, only: :create
    resource :override_elimination, only: :create
    resource :override_revival, only: :create
    resource :override_silence, only: :create
    resource :override_unsilence, only: :create
    resource :override_restoration, only: :create
    resource :phase_reopen, only: :create
    resource :rematch, only: :create
  end

  # A GM's profile photo. The version changes with the photo.
  get "avatars/:user_id/:version", to: "avatars#show", as: :avatar, constraints: { user_id: /\d+/, version: /\d+-\d+/ }

  # Everyone's own account: profile, the TV address, language. Password,
  # passkeys and two-step verification come from hearth_auth_routes.
  namespace :account do
    root to: "profiles#show"
    resource :profile, only: :update
    resource :changelog, only: [] do
      post :seen
    end
  end

  # Admin namespace (admin check in Admin::BaseController)
  namespace :admin do
    root to: "users#index", as: :root
    resources :invitations, only: [ :index, :new, :create, :show, :destroy ] do
      post :resend, on: :member
    end
    resources :users, only: [ :index, :update, :destroy ] do
      post :reset_security, on: :member
      post :password_link, on: :member
    end
    resource :settings, only: [ :show, :update ] do
      post :test_email, on: :collection
    end
    # The whole app as a zip (Backup). Restoring is on a fresh server's setup
    # page, or here over everything.
    resource :backup, only: [ :show, :create ]
    post "backup/restore", to: "backups#restore", as: :backup_restore
  end
end
