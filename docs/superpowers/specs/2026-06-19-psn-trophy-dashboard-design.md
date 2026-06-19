# PSN Trophy Dashboard — Design

**Date:** 2026-06-19
**Status:** Approved (brainstorming)

## Purpose

A local, single-user dashboard for a trophy hunter who owns multiple PlayStation
Network accounts. It caches trophy data from every account into a local database
and presents a **game-centric comparison grid** plus a **per-game trophy
drill-down** that doubles as a checklist for the user's newest account.

Two concrete jobs to be done:

1. **Compare** trophy progress for the same game across accounts, side by side.
2. **Checklist** — when starting fresh on a new account, see which trophies
   remain and which the user has already earned on another account.

## Scope

- **Local personal tool.** Runs on the user's machine only. No in-app user
  login or multi-tenant concerns. SQLite. NPSSO tokens stored locally (encrypted).
- Single user (the owner). No public deployment.

Out of scope: scheduled/background auto-sync, public hosting, multi-user
accounts, a user-search endpoint to resolve PSN online IDs to account IDs.

## Tech stack

- Rails 8.1, Ruby 3.4, SQLite
- `psn-client` gem from RubyGems (`gem "psn-client"`)
- Solid Queue (Rails built-in) for background sync jobs
- Propshaft + importmap + Turbo + Stimulus (Rails defaults)
- Tailwind CSS (`tailwindcss-rails`)
- RSpec for tests; WebMock + VCR for stubbing PSN HTTP; Factory Bot for fixtures
- RuboCop configured to mirror the `psn-client` gem's rules (see below) — not
  rubocop-rails-omakase

### RuboCop configuration

Mirror the `psn-client` gem's setup, adapted for a Rails app:

- Plugins: `rubocop-performance`, `rubocop-rake`, `rubocop-rspec`, plus
  `rubocop-rails` (the one Rails-specific addition, since this is a Rails app).
- `AllCops`: `NewCops: enable`, `TargetRubyVersion: 3.4`.
- RSpec relaxations carried over from psn-client: `RSpec/ExampleLength` Max 15,
  `RSpec/MultipleExpectations` Max 3, `RSpec/MultipleMemoizedHelpers` Max 10,
  `RSpec/NestedGroups` Max 4.
- Exclude generated Rails files (`db/schema.rb`, `db/migrate/*`, `bin/*`,
  `config/**/*` as needed) the way a Rails RuboCop setup normally does.

## Architecture overview

Server-rendered ERB + Hotwire/Turbo, no SPA. All PSN access goes through the
`psn-client` gem, wrapped by a small set of service objects. Trophy data is
**cached** in SQLite; pages read from the cache, never live from PSN.

### Two-tier sync strategy (key efficiency decision)

A full eager sync of every trophy for every title would be ~1,600 API calls for
an 800-title account (1 `trophy_titles` + 2 calls per title). Instead:

- **Account sync** (the "Sync now" button): calls `trophy_summary` +
  `trophy_titles` only. Cheap (~a couple calls). Populates the grid: game list
  and per-account completion %/counts.
- **Game sync** (lazy, on first drill-down): calls `title_trophies` once for the
  trophy definitions + `earned_trophies` per owning account, then caches the
  result into `trophies`/`account_trophies`. Subsequent views read the cache.

This keeps syncs fast and well clear of rate limits, and the detailed fetch
happens exactly when the user needs the checklist.

## Authentication model

**Hybrid.** Each account is one of two auth modes:

- `own_npsso`: the user supplies an NPSSO token for that account. The app
  authenticates *as* that account — full data including hidden trophies, no
  privacy limits.
- `public`: no token for that account. The app fetches its trophies by calling
  `trophy_titles(user_id: <account_id>)` / `earned_trophies(user_id: <account_id>)`
  using one of the `own_npsso` accounts as the **reader**. Limited to whatever
  the target account's privacy settings make public.

### Token handling

- `PSN_BASIC_TOKEN` and `PSN_CLIENT_ID` are constant, stored in env/Rails
  credentials.
- NPSSO tokens are per-account, stored **encrypted** (`encrypts`) on the
  `accounts` row.
- A `PsnSession` service sets the NPSSO for the target account, calls
  `PSN::Client::Auth.authenticate`, and caches the short-lived access token in
  memory for the duration of a sync.
- NPSSO tokens expire. On an auth failure the account is flagged
  **"needs re-auth"** in the UI; the user re-pastes the NPSSO.

### Known gap — public account IDs

`public` accounts require the target's **numeric `account_id`**. The
`psn-client` gem currently exposes no user-search endpoint to turn an online ID
into an account ID, so the user enters the numeric account ID manually when
adding a public account. Adding a search method to the gem later would remove
this friction (out of scope here).

## Data model

Two "global" entities (a trophy set is identical regardless of who earned it),
with per-account progress layered on top via join tables.

### `accounts` — one row per tracked PSN account
- `label` (user's nickname, e.g. "Main", "Newest")
- `online_id` (PSN username), `account_id` (numeric PSN accountId)
- `auth_mode`: `own_npsso` | `public`
- `npsso` (nullable, encrypted), `needs_reauth` (bool), `last_synced_at`
- cached summary: `trophy_level`, `trophy_points`, earned `platinum`, `gold`,
  `silver`, `bronze` counts

### `games` — global trophy sets (one per `np_communication_id`)
- `np_communication_id` (unique), `np_service_name` (`trophy` | `trophy2`)
- `title_name`, `platform`, `icon_url`
- defined counts: `total_platinum`, `total_gold`, `total_silver`,
  `total_bronze`, `trophy_set_version`
- PS4 and PS5 versions of the same game have different `np_communication_id`s
  and therefore stay as **separate rows** (intentional — separate stacks/platinums).

### `account_games` — per-account progress (account ↔ game)
- `account_id`, `game_id`
- `progress` (0–100), earned `platinum`/`gold`/`silver`/`bronze`
- `last_played_at`, `hidden`
- The grid cells read from this table.

### `trophies` — global trophy definitions (one set per game; lazy-fetched)
- `game_id`, `psn_trophy_id` (PSN's index within the set), `group_id`
- `trophy_type` (bronze/silver/gold/platinum), `name`, `detail`, `icon_url`,
  `hidden`

### `account_trophies` — per-account earned status (account ↔ trophy)
- `account_id`, `trophy_id` (FK → `trophies.id`)
- `earned` (bool), `earned_at`

Relationships: the **grid** = `games` × `account_games`; the
**drill-down/checklist** = `trophies` × `account_trophies` across accounts.

## Services & jobs

- **`PsnSession`** — wraps `psn-client` auth for a given account; yields an
  authenticated `PSN::Client::Trophies` instance. Resolves reader token for
  `public` accounts. Injectable/testable in isolation.
- **`AccountSyncJob`** (Solid Queue, triggered by the Sync button) —
  1. obtain a `PsnSession` for the account
  2. `trophy_summary` → update account summary fields
  3. `trophy_titles` → upsert `games` + `account_games`
  4. stamp `last_synced_at`; Turbo updates the account/grid row
  5. on auth failure → set `needs_reauth`
- **`GameSyncService`** (on first view of a game) — `title_trophies` once for
  definitions + `earned_trophies` per owning account → upsert
  `trophies`/`account_trophies`, then render.

## UI & views

### `/` — Game grid (home)
- Sticky header: one column per account (label + trophy level / platinum count).
- One row per game: icon + title + platform badge, then a cell per account
  showing completion (e.g. `87%` with a small bronze/silver/gold/plat
  breakdown, or "—" if not owned).
- Sort: by name, by newest-account progress, by completion gap.
- Filter: platform, "owned by newest account", "incomplete", "platinum earned".
- Title search box.

### `/games/:id` — Game drill-down / checklist
- Game header with defined trophy counts.
- One row per trophy (icon, name, detail, type, hidden flag), then a ✓/✗ cell
  per account, earned date on hover.
- **Checklist mode toggle:** focus a chosen "target" account (the newest) —
  grey out trophies it has already earned, highlight what remains, and mark
  which *other* account already has each remaining trophy.
- First visit triggers `GameSyncService` (Turbo shows "loading trophies…" then
  fills in).

### `/accounts` — Account management
- List accounts with last-synced time, a per-account **Sync now** button, and an
  **all-accounts** sync button.
- Add/edit account: label, auth mode, NPSSO paste field (`own_npsso`) or numeric
  account ID (`public`).
- "Needs re-auth" badge when a token has expired.

### Styling
- Tailwind, clean and functional.
- Trophy/game icons hotlinked from PSN's CDN URLs.

## Error handling

- **Auth failure / expired NPSSO:** flag account `needs_reauth`, surface a badge,
  keep last-cached data intact.
- **Rate limiting / transient HTTP errors:** sync job retries with backoff
  (Solid Queue); on persistent failure, record the error and leave cached data
  untouched.
- **Public account privacy-blocked:** surface a clear "data not public" state on
  the account rather than failing the whole sync.
- Partial sync failures never wipe existing cached rows (upsert, don't replace).

## Testing strategy

- **RSpec** for models, services, request specs.
- **WebMock + VCR** — recorded PSN JSON fixtures; no live API calls in the suite.
- **TDD** for the comparison/grid logic and sync services (where bugs hide).
- Factory Bot for fixtures.
- **SimpleCov** for coverage tracking, mirroring the `psn-client` setup: started
  at the top of `spec_helper`, filtering `/spec/` and grouping by Rails layer
  (models, services, jobs, controllers). Adds the `simplecov` gem to the test
  group.
- `PsnSession`, `AccountSyncJob`, `GameSyncService` are isolated, injectable
  units, each testable without the others.

## Build order (high level — full plan to follow)

1. `rails new` with the chosen stack; add `psn-client` from RubyGems; set up
   the RuboCop config mirroring psn-client.
2. Migrations + models for the six tables.
3. `PsnSession` + account CRUD + NPSSO encryption.
4. `AccountSyncJob` (summary + titles) → grid populated.
5. Game grid view (sort/filter/search).
6. `GameSyncService` + drill-down view.
7. Checklist mode on the drill-down.
8. Polish: needs-reauth flow, error states, Turbo progress.
