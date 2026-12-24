# AGENTS.md

Guide for AI assistants and humans working in this repo.

## What this is

**Whodunit** (first called Werewolf, a name the session
cookie keeps): a game master's helper for the party game of villagers and
hidden werewolves, played round a table. The GM runs the whole game from
their phone. A TV shows the game at `/watch/<username>` (no sign-in, easy
to type on a remote). Players join on their own phones with a four-letter
code at `/play` (no account) and see their role card with its rules.
Each game is **Werewolf or Mafia**, picked when it's made: same rules,
different names. It's a rebuild of the GM's older Mafia app
(github.com/midnightslicer/mafia), kept separate.

Built in the **Hearth** design system (https://github.com/midnightslicer/hearth,
read `HEARTH.md` there): private, invite-only, small, plain CSS, friendly
language. Sign-in comes from the Hearth Auth gem
(https://github.com/midnightslicer/hearth-auth). Change sign-in there, not
in this app, unless the change is only about this app.

Stack: Rails 8.1, SQLite, propshaft (raw CSS, no framework), esbuild via
jsbundling, Turbo + Stimulus, Hearth Auth (Devise, passkeys, TOTP),
Solid Queue/Cache/**Cable** (live updates), Puma behind Thruster, Docker + Kamal.

**Always runs on http://localhost:3400** in development (`bin/dev`). Use
`localhost`, not 127.0.0.1, or passkeys fail.

## The one rule

**The TV and players' phones never show anything only the GM may know, and
a phone sees only its own seat's role.** No night targets, no "who was
protected", no Seer results (the GM says those out loud), no other
player's role, until the game's reveal setting or the end makes it public.

Guarded by `test/integration/one_rule_test.rb`: it plays a whole game with
six phones and a TV and, after every step, checks every TV render, every
phone render and every live broadcast. How it's kept:

- The TV (`tvs/_screen`) renders only public events
  (`Game#public_announced_events`), public status (`publicly_alive?`) and
  the roles `Game#reveal_role_for?` allows.
- A phone is a random token in a signed, httponly, permanent cookie
  (`PlaysController`). Claiming a seat stores only its SHA-256
  (`Player#claim_digest`). `plays/_card` renders `@me` and nothing else.
- At dawn nobody but the GM knows who died: the TV and the victim's own
  phone both go by `Game#publicly_alive?`, never `player.alive?`.
- A seat claimed after the game has started is `claim_pending`: that phone
  shows no role until the GM taps "Yes, it's them" on the game page
  (`PlayersController#approve_claim`), so nobody can type the code and
  tap someone else's name to read their role.
- Live updates to a phone are **refreshes only** (`Player#broadcast_card`):
  the phone asks for its own page again, with its own cookie. Never
  broadcast a rendered card or role. The stream name includes the claim
  digest (`Player#card_stream`), so a freed seat's old phone hears nothing.
- Every screen hears once per request, at the end and in seat order
  (`LiveUpdates`), and a death undone at dawn tells every phone: a phone
  that heard one refresh more than the others at dawn would give away who
  died. Send phone and GM refreshes with `LiveUpdates.refresh`.
- A phone's page is `no-store`, and nothing a game shows is cached on the
  server or at the edge. If you ever cache a fragment, its key needs who's
  looking, the language and the game's flavor.
- The GM's game page gets refreshes too (`[game, :gm]`). Only the TV's
  stream (`[user, :tv]`) carries rendered HTML, and that's the public screen.

## Words: Werewolf and Mafia

`Game#t(key)` looks up `flavors.<flavor>.<key>` first, then `<key>`. The
plain keys are a Mafia game's words; `flavors.werewolf` overrides what a
werewolf game says differently. Anything a game shows (role names, rules,
prompts, announcements, teams, winners) goes through `game.t`, never `I18n.t`.
Role classes take the game: `display_name(game)`, `night_prompt(game)`,
`rules(game)`, `night_summary(game, action)`. Role keys stay Mafia's
(`mafia`, `investigator`…): they're stored, so don't rename them.

| Key | Mafia | Werewolf |
| --- | --- | --- |
| townsperson | Townsperson | Villager |
| mafia | Mafia | Werewolf |
| doctor | Doctor | Healer |
| investigator | Investigator | Seer |
| jester | Jester | Fool |
| boxer | Boxer | Brawler |
| bomb | Bomb | Alchemist |
| veteran | Veteran | Blacksmith |
| vigilante | Vigilante | Hunter (silver bullet) |
| silencer | Silencer | Hexer |
| grandma, mayor | Grandma, Mayor | same |

English and Spanish (`en.yml`, `es.yml`) must have the same keys:
`test/i18n_completeness_test.rb` fails otherwise. The language is the
user's choice (account page), else the browser's. The TV uses the GM's
(`User#tv_locale`: their choice, else the browser they last ran a game in).
A player's phone uses its own browser's. Hearth Auth's sign-in pages are
English only (`hearth_auth.en.yml`). The admin pages are English too.

The roles cheatsheet (`games/_cheatsheet`, a dialog on the GM's page and
players' phones) gives each role its `short` line. A phone's always lists every
role and never says which are in play (the GM never calls the Fool or Grandma
at night, so it would give them away). The GM's lists only the game's roles
while it's played, with how many of each.

Adding a role: `docs/adding-a-role.md`, plus `rules`, `short` and a
`flavors.werewolf.roles.<key>` entry in both locales.

## How a game runs

`Game` statuses: setup → night → dawn → day → voting → night… → completed.
One active game per GM (`only_one_active_game_per_user`).

- **Setup**: players are added by the GM or join from phones (`/play/CODE`,
  setup only). Seats go in table order: drag on desktop (`sortable`) or
  "Tap in seat order" on phones (`seat_tap`), both via `Game#arrange_seats!`.
  The deck builder deals; Start begins night 1. The flavor is fixed from then.
- **Night** (`games/_night`): one card per night role, always in
  `Roles::REGISTRY` order (`Game#active_night_roles`), each a row of tap
  tiles in seat order. A role with nobody left says whether they were
  voted out or killed at night, and whether the table saw the role, so
  the GM knows whether to keep calling it. `NightResolver` resolves it.
- **Dawn**: the GM reads the announcements out; the TV still shows night.
- **Voting**: every ballot starts on **Skip**; an empty ballot counts as
  Skip (`VoteResolver`). Skip is counted like a candidate: the leader goes
  out only with more votes than Skip; any tie at the top means nobody does.
  Anyone may vote for themselves. `vote_tally_controller` previews the count.
- **Undo**: `PhaseReopener` goes back one step with what was entered.
- `GameOutcome.check!` decides winners. Rematch keeps people, seats and phones.

## Hearth rules (don't break these)

- **Tokens only.** Every colour comes from a custom property on `:root`;
  light and dark differ only in token values inside
  `@media (prefers-color-scheme: dark)`. Never hard-code a hex elsewhere.
  Per-person colour is `--user-color` / `--user-fg` and `ColorTheme`. Teams
  borrow status colours (`.team-town`, `.team-mafia`, `.team-neutral`).
  Players have no account: `player_color_style` picks a palette colour from
  the name.
- **Reuse the class vocabulary** in `hearth.css`, from the `hearth_ui` gem
  (shell, `form-card`, `btn-*`, `person-card`, `status-chip`, `empty-state`,
  …). `app/assets/stylesheets/application.css` holds only
  Whodunit's own pieces and loads after it. A change every Hearth app
  should have goes in the gem (github.com/midnightslicer/hearth).
- **Icons**: `icon(:name)` / `icon_label(:name, "Text")`; add Lucide paths to
  `IconsHelper::ICONS`.
- **Motion**: `--ease-spring`, `--ease-out`, `--fast`, `--medium`;
  entrances use fill-mode `backwards`; hover movement only inside
  `(hover: hover)`. Everything that moves has a reduced-motion version (a
  fade, or still), at the end of `application.css`; `ReducedMotionTest` finds
  what's missing.
- **Voice**: say what will happen, say what happened by name, "Never mind"
  not Cancel, errors say what didn't change. No jargon.
- **Accounts by invitation only** (Devise `:registerable` off). First run is
  `/setup` behind a setup code. Sign in with a passkey, an emailed link or a
  password; optional TOTP. Never sign anyone in before the two-step check.
- **Scope everything** to the signed-in GM (`current_user.games.find`);
  other GMs' games are 404s. Never interpolate user text into HTML strings.
- **Private**: `noindex`, `robots.txt` disallows all, `referrer same-origin`.
  The TV and `/play` are public by design and stay `noindex` too.
- No CSS framework, web fonts, icon fonts or third-party scripts.
  **Deliberately left out:** PWA (no manifest or service worker), push
  notifications, the old Mafia data, Mafia's billing. Don't add them back
  without being asked.

## Speed and caching

- `test/integration/page_cost_test.rb` holds each page's query count, with a
  growing table. Pages load the table once (`Game#load_table`) and go through
  `game.players`; ask what roles inflict with the helpers `role_effects` and
  `status_effects` (once per page, not per player). Resolvers read players
  afresh: never have them rely on loaded ones.
- **JavaScript** is split: `application.js` for every page, and
  `app/javascript/bundles` for the GM's table, signing in and the account,
  and photos, fetched when a page has one of their controllers
  (`controllers/lazy.js`). A page that will need one says so with
  `script_preload_tag`. Source maps are only built by `bin/dev`.
- **Files**: digested ones under `/assets` are kept for a year, a missing one
  never (`AssetCacheHeaders`); the rest of `public/` for an hour. Photos are
  `private`, with an address that changes with the photo.
- **Behind Cloudflare**: `config/deploy.yml` lists its addresses
  (`TRUSTED_PROXIES`), so limits count the visitor (`ClientIpTest`).

## Versions

`AppVersion::CURRENT`, shown on the account page, and an entry at the top of
`config/changelog.yml`, in plain words for the people who run games. The
"What's new" dialog is only in a page when it will open by itself, or on the
account page.

## Conventions

- **Keep packages to a minimum: write it yourself.** No new gem or npm
  package without the go-ahead, backed by evidence (what it does that we
  can't reasonably write, its dependencies, release history and open
  issues, checked, not guessed).
- **Never make up an external API.** Find each endpoint in the provider's
  reference first.
- **Every input keeps its draft** through refreshes (`keep_draft` on
  `<body>`). Live refreshes arrive mid-typing here all the time.
- **Phone first.** The GM runs games from a phone. Check every page at
  360px and 412px wide before calling it done; the main step of a phase is
  a big sticky button at the bottom (`.sticky-actions`).
- **Quiet buttons for rare actions** (`btn btn-quiet btn-small`, icon +
  label). Per-player overrides live in each player's menu.
- **No browser `confirm()` pop-ups or notifications.** `data-turbo-confirm`
  opens the app's own dialog (`lib/confirm.js`).
- **No drag where it fights scrolling** on phones: tap modes instead.
- **One wide page column**; card grids share `--card-min`.

## Security model

- Open without sign-in, on purpose: `/up`, `/setup` (first run, behind the
  setup code outside development), Hearth Auth's sign-in pages,
  `/invitations/:token`, **the TV** (`/watch/:username`), **joining**
  (`/play`, `/play/:code/*`, wrong codes limited per IP; never limit plain
  page loads, as a whole table shares one address) and **player photos**
  (`/photos/:signed_id`, signed for 12 hours). Everything else needs sign-in.
- Action Cable connections are anonymous (`ApplicationCable::Connection`);
  streams are authorized by Turbo's signed stream names, which only the
  page that may follow a stream ever gets.
- A join code is four letters (no I or O, rude ones skipped), unique among
  unfinished games. A finished game's code opens its card for an hour.
- **Two-factor must not be bypassable.** Filters that read the signed-in
  user go in `config.skip_before_password_sign_in`. `switch_locale` is an
  around filter (that list can't skip it), so it reads the user with
  `warden.user(:user)`, which never runs the password strategy.
- Photos are shrunk and cropped in the browser (EXIF stripped);
  `SmallPhoto` accepts only JPEG/PNG/WebP up to 2 MB, sniffed.
- Production: `FORCE_SSL` defaults to true; `APP_URL` / `APP_HOSTS` turn on
  host authorization. `SECRET_KEY_BASE` (or `storage/.secret_key_base`)
  must persist: it signs sessions, device cookies and photo links.

## Backups

`Backup.write` / `Backup.restore`: a zip with `manifest.json`, the
database and every photo. Admin > Backup, the setup page on a fresh
server, or `bin/rails backup:create[path]` / `backup:restore[path]`.
A backup holds every role ever dealt.

## Running locally

```sh
bin/setup         # gems, npm packages, database
bin/dev           # http://localhost:3400
bin/rails db:seed # on an empty dev database: a GM and a game (see db/seeds.rb)
```

Ruby comes from mise (`.ruby-version`); prefix commands with
`mise exec ruby@4.0.10 --` if the shell's Ruby is older.

## Testing

```sh
bin/rails test
bin/ci            # rubocop, bundler-audit, npm audit, brakeman, tests, seeds
```

Fixtures: `admin`; `gm` (Grace, `/watch/grace`) owns `dinner_party`
(a finished Mafia game) and `weeknight` (Werewolf, setting up, code WKND);
`outsider` (Olivia) is another GM. The game engine's tests are in
`test/models/game_engine_test.rb` (Mafia's words); the bugs fixed in the
rebuild (Skip counts, self-votes, night order, seats) in
`test/models/table_fixes_test.rb`. Devise's test login lands on the next
request in *any* session: sign in before `open_session` with care
(`OtherGmTest`). Rate limits don't count in tests (null cache).
