# Adding a role

Roles are self-contained classes under `app/models/roles/`. All game
machinery (the GM night form, night resolution, win checking, setup
screens, undo via phase reopen, live-page badges) is generic and driven by
the hooks a role overrides — **adding a role never touches a resolver,
controller, or view.**

A new role is exactly four changes:

1. **Create `app/models/roles/<key>.rb`** — subclass `Roles::Base`,
   override only the hooks you need (see the contract below).
2. **Register it** — add the class to the `REGISTRY` list in
   `app/models/roles.rb` (list order = display order on the setup screen).
3. **Add locale keys** under `roles.<key>.` in `config/locales/en.yml`
   **and every other file in `config/locales/`** (currently `es.yml`, an
   untranslated template — add the English text there too).
   `test/i18n_completeness_test.rb` fails the build if the files drift.
   Include `short`, its one line on the roles cheatsheet.
4. **Add tests** — behavior in `test/models/game_engine_test.rb`, and
   update the night-roles list in `test/models/roles_test.rb` if the role
   acts at night. `roles_test.rb` automatically verifies your locale keys
   exist.

## The `Roles::Base` contract

Roles are stateless classes (never instantiated); every hook is a class
method. `Player#role_key` stores the role's `key`, which is derived from
the class name (`Roles::Boxer` → `"boxer"`) — don't override it.

| Hook | Default | Override when… |
|---|---|---|
| `team` | *required* | Always. `:town`, `:mafia`, or `:neutral`. Drives Mafia parity, town's win check, and the final reveal. |
| `night_action_type` | `nil` | The role acts at night. Any non-nil string (e.g. `"kill"`, `"punch"`) marks the role as night-acting: the GM night form shows its prompt and the target is recorded as a `NightAction` with this `action_type`. |
| `night_action_available?(game)` | `true` | The night action can run out (e.g. the Vigilante's one bullet). When false the GM night form skips the prompt and no `NightAction` is recorded that night. |
| `independent_actors?` | `false` | Multiple holders act solo rather than sharing one group action. By default a role gets one collective action per night, carried out by a random living holder (so actor punishments like the Veteran's beating can hit any member). Independent roles (the Doctor) get one prompt and one `NightAction` per living holder — two Doctors protect two different people. |
| `night_priority` | `50` | Resolution order matters. Lower runs first: 10 protections, 50 kills, 90 aftermath effects. Use a distinct number when order relative to another role matters. |
| `resolve_night(night, action)` | no-op | The recorded action has consequences. `night` is the shared `Roles::NightContext`; `action` is this role's `NightAction` (its `target_player` may be nil). |
| `intercept_night_action(night, action)` | `false` | The role *reacts* to other roles' actions (bodyguard, trap, Grandma's shotgun). Called for every role in play — even ones without night actions — as each action comes up for resolution. Return `true` to cancel the action; the interceptor handles all consequences itself. |
| `status_effects(game)` | `{}` | The role inflicts a lasting, visible condition. Return who has it: `{ player_id => [ :effect_key ] }`, for any player, not just holders of this role. Asked once for the whole table, so answer with one query, not one per player; the dead are dropped for you. Rendered as `t("effects.<key>")` badges on the live page, GM roster, and voting form. |
| `win_condition_met?(game)` | `false` | The role (or its team) has a special win. Checked by `GameOutcome` after each public state change; neutral roles are checked before team wins. A neutral winner is recorded under the role's key — add a `winners.<key>` locale entry. |
| `on_death(game, player)` | no-op | Dying triggers something (runs right after the player is eliminated). |
| `suggested_count(player_count)` | `0` | The role belongs in the default deal on the setup screen. Townsperson is the filler: seats no role claims become Townspeople. |

### `NightContext`

`resolve_night` hooks interact through the context instead of knowing
about each other:

- `night.protect(player)` — shields a player from kills for the rest of
  the night (protection roles must run at a lower priority than the kills
  they block).
- `night.kill(player)` — eliminates the target unless protected and logs
  the public death announcement (honoring the game's role-reveal
  settings). Nil target is a no-op.
- `night.game` — the game, e.g. for `night.game.log_event!(...)` to make
  public announcements. Public night events are shown to the GM on the
  dawn screen to read aloud, and go live when the day begins.
- `night.protected?(player)` / `night.kill_blocked?` / `night.quiet?` —
  what has happened so far.
- `night.memo` — scratch hash for state that must survive across hook
  calls within one night but no longer (key it `[:your_key, player_id]`).

If no role logs a death, `NightResolver` announces a quiet night (or a
lucky save) automatically.

### Persistent state

Prefer **deriving state from recorded `NightAction` rows** over adding
columns (see how the Boxer's punch works below). Recorded actions are
per-night, queryable, and — crucially — `PhaseReopener` deletes them when
the GM reopens a night, so your effect is undone for free. If you add
custom state instead, you must extend `PhaseReopener` to unwind it.

### Locale keys

Under `roles.<key>.` in **every** `config/locales/*.yml`:

| Key | Needed when |
|---|---|
| `name` | Always. |
| `night_prompt` | Night-acting roles — the question on the GM night form. |
| `summary` / `summary_none` | Night-acting roles — the GM-only event-log line (`summary` gets `%{name}`). |
| anything else | Your role's own texts (e.g. the Boxer's `punched_announcement`); keep them in the role's scope, not in `events:`. |

Plus `effects.<key>` for each status-effect key, and `winners.<key>` for
solo-winning neutral roles.

## What you get for free

Registering the role is enough for: the setup screen role picker and
deal-counts form, the suggested distribution, the GM night form prompt
(only while a holder is alive), night-action recording and the permitted
params, the GM event-log summary, status-effect badges everywhere players
are listed, live-page updates, win checking, and phase-reopen undo.

## Worked example: the Boxer

The Boxer (`app/models/roles/boxer.rb`) punches one player each night; the
victim can't speak during the following day and voting but may still vote
by pointing. Everything role-specific sits in one small class:

```ruby
module Roles
  class Boxer < Base
    def self.team = :town
    def self.night_action_type = "punch"
    def self.night_priority = 90 # after kills: punching a corpse announces nothing

    def self.resolve_night(night, action)
      target = action.target_player
      return if target.nil? || !target.reload.alive?

      night.game.log_event!(
        event_type: "player_punched",
        description: I18n.t("roles.boxer.punched_announcement", name: target.name),
        public: true
      )
    end

    def self.status_effects(game)
      game.night_actions.where(day_number: game.day_number, action_type: night_action_type)
        .pluck(:target_player_id).compact.index_with { [ :punched ] }
    end
  end
end
```

Points worth copying:

- **The punch is stored as nothing but its `NightAction`.**
  `status_effects` derives "punched today" from the recorded action for
  the current `day_number` (night N precedes day N), so the effect expires
  by itself next night and phase-reopen undoes it with no extra code.
- **`Player#status_effects` gates visibility.** The role reports the punch
  for the whole day; the badge stays hidden until the GM begins the day
  (`Game#effects_public?`) — same pattern as death announcements.
- **Priority 90** puts the punch after kills so punching the night's
  victim doesn't announce anything.
- Its tests live in `test/models/game_engine_test.rb` (`--- Boxer ---`
  section): effect appears during day/voting only, wears off, victim
  overlap, and reopen-undo.

## Worked example: the Grandma (a reaction role)

The Grandma (`app/models/roles/grandma.rb`) has no night action at all —
she reacts. Her one-shot shotgun kills the first player to target her with
any night action, cancelling that action; after that she's plain town.
She's the template for reaction roles:

- **`intercept_night_action` instead of `night_action_type`.** She never
  appears on the GM night form; she fires when someone else's action
  reaches her. She kills through `night.kill`, so the death announcement,
  role-reveal settings, and reopen-revive all behave like any night kill.
- **One-shot state is derived, not stored.** The shell is spent iff any
  *earlier* night's recorded action targeted her — so reopening a night
  reloads the shotgun with no extra code. Within the current night,
  `night.memo` marks it fired so a second same-night visitor gets through.
- Her tests (`--- Grandma ---` in `game_engine_test.rb`) pin the corner
  cases: cancelled doctor protection, one shot across nights, protected
  visitors surviving but still being interrupted, and reopen-reload.
