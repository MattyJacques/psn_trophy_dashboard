# PSN Trophy Dashboard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A local Rails 8 dashboard that caches trophy data from multiple PSN accounts and renders a game-centric comparison grid plus a per-game trophy drill-down that doubles as a checklist for the newest account.

**Architecture:** Server-rendered Rails + Hotwire/Turbo over SQLite. All PSN access goes through the `psn-client` gem, wrapped by `PsnSession` (auth per account) and two sync services. A cheap "account sync" (`trophy_summary` + `trophy_titles`) populates the grid; a lazy "game sync" (`title_trophies` + `earned_trophies`) fills trophy detail on first drill-down. Syncs run as Solid Queue background jobs.

**Tech Stack:** Rails 8.1, Ruby 3.4, SQLite, `psn-client` (RubyGems), Solid Queue, Propshaft + importmap + Turbo + Stimulus, Tailwind (`tailwindcss-rails`), RSpec + FactoryBot + WebMock + VCR + SimpleCov.

## Global Constraints

- Ruby 3.4, Rails 8.1, SQLite. Single-user local tool — no in-app login.
- `psn-client` from RubyGems: `gem "psn-client"` (currently `0.1.0`; trophy + auth endpoints only, no user search).
- PSN credentials via env: `PSN_BASIC_TOKEN`, `PSN_CLIENT_ID` are constant (loaded at boot). `PSN_NPSSO` is set per-account by `PsnSession` at call time.
- NPSSO tokens stored encrypted (`encrypts :npsso`). On auth failure flag the account `needs_reauth` and keep cached data intact (upsert, never replace).
- Two-tier sync. Account sync = `trophy_summary` + `trophy_titles` only.
- PS4 and PS5 versions are separate `games` rows (distinct `np_communication_id`). Sync identifies a game by `np_communication_id`.
- RuboCop mirrors `psn-client`: plugins `rubocop-performance`, `rubocop-rake`, `rubocop-rspec`, plus `rubocop-rails`; `NewCops: enable`; `TargetRubyVersion: 3.4`; RSpec relaxations `ExampleLength` 15, `MultipleExpectations` 3, `MultipleMemoizedHelpers` 10, `NestedGroups` 4.
- TDD throughout. Commit at the end of every task. No live PSN calls in the suite.

## PSN JSON shapes (reference for all sync code)

`trophy_summary` → `{ "trophyLevel" => 437, "progress" => 40, "earnedTrophies" => { "bronze"=>…, "silver"=>…, "gold"=>…, "platinum"=>… } }`

`trophy_titles` → `{ "trophyTitles" => [ { "npServiceName"=>"trophy2", "npCommunicationId"=>"NPWR21575_00", "trophyTitleName"=>"Destiny 2", "trophyTitleIconUrl"=>"https://…", "trophyTitlePlatform"=>"PS5", "definedTrophies"=>{bronze,silver,gold,platinum}, "progress"=>53, "earnedTrophies"=>{bronze,silver,gold,platinum}, "hiddenFlag"=>false, "lastUpdatedDateTime"=>"2021-03-17T21:58:18Z" } ] }`

`title_trophies` → `{ "trophySetVersion"=>"01.00", "trophies" => [ { "trophyId"=>0, "trophyHidden"=>false, "trophyType"=>"platinum", "trophyName"=>"…", "trophyDetail"=>"…", "trophyIconUrl"=>"https://…", "trophyGroupId"=>"default" } ] }`

`earned_trophies` → `{ "trophies" => [ { "trophyId"=>0, "trophyType"=>"platinum", "earned"=>true, "earnedDateTime"=>"2020-11-20T23:53:13Z", "trophyEarnedRate"=>"8.0" } ] }` (`earnedDateTime` present only when `earned` is true; definitions like name/detail are NOT in this response — match to `title_trophies` by `trophyId`).

The gem returns parsed JSON (string keys) and raises `PSN::Client::Error` on HTTP failure.

## File Structure

- `app/models/account.rb` — tracked PSN account; encryption, `auth_mode` enum, summary fields, reader scope.
- `app/models/game.rb` — global trophy set (one per `np_communication_id`).
- `app/models/account_game.rb` — per-account progress join.
- `app/models/trophy.rb` — global trophy definition (lazy-fetched).
- `app/models/account_trophy.rb` — per-account earned status join.
- `app/services/psn_session.rb` — authenticates `psn-client` for an account, exposes `#trophies` and `#user_id`.
- `app/services/account_sync_service.rb` — summary + titles upsert.
- `app/services/game_sync_service.rb` — title_trophies + earned_trophies upsert.
- `app/jobs/account_sync_job.rb` — wraps `AccountSyncService`, handles `needs_reauth`.
- `app/controllers/accounts_controller.rb` — account CRUD + sync triggers.
- `app/controllers/games_controller.rb` — grid (index) + drill-down (show).
- `app/views/accounts/*`, `app/views/games/*` — ERB + Tailwind.
- `spec/` — mirrors the above; `spec/support/` for FactoryBot, VCR, helpers.

---

### Task 1: Project scaffold & tooling

**Files:**
- Create: the Rails app in `psn_trophy_dashboard/` (run from the existing repo root, which already contains `docs/` and `.git/`)
- Create: `.rubocop.yml`, `.rspec`, `spec/spec_helper.rb`, `spec/rails_helper.rb`, `spec/support/factory_bot.rb`, `spec/support/vcr.rb`
- Modify: `Gemfile`

**Interfaces:**
- Produces: a booting Rails app; `bundle exec rspec` and `bundle exec rubocop` both run green.

- [ ] **Step 1: Generate the app into the existing repo directory**

From `psn_trophy_dashboard/` (the dir already has `.git` and `docs/`):

```bash
gem install rails -v '~> 8.1.3'
rails new . --database=sqlite3 --css=tailwind --skip-test --force --skip-git
```

`--skip-test` drops Minitest; `--force` lets it write alongside `docs/`; `--skip-git` keeps our existing repo.

- [ ] **Step 2: Add gems**

Append to `Gemfile`:

```ruby
gem "psn-client"

group :development, :test do
  gem "rspec-rails"
  gem "factory_bot_rails"
  gem "rubocop", require: false
  gem "rubocop-rails", require: false
  gem "rubocop-performance", require: false
  gem "rubocop-rake", require: false
  gem "rubocop-rspec", require: false
end

group :test do
  gem "webmock"
  gem "vcr"
  gem "simplecov", require: false
end
```

Run:

```bash
bundle install
bundle exec rails generate rspec:install
```

- [ ] **Step 3: Configure SimpleCov (must load before app code)**

Replace the top of `spec/spec_helper.rb` with:

```ruby
require "simplecov"
SimpleCov.start "rails" do
  add_filter "/spec/"
  add_group "Services", "app/services"
  add_group "Jobs", "app/jobs"
end
```

- [ ] **Step 4: Configure RSpec support (FactoryBot, VCR, WebMock)**

`spec/support/factory_bot.rb`:

```ruby
RSpec.configure do |config|
  config.include FactoryBot::Syntax::Methods
end
```

`spec/support/vcr.rb`:

```ruby
require "vcr"
require "webmock/rspec"

VCR.configure do |config|
  config.cassette_library_dir = "spec/fixtures/vcr_cassettes"
  config.hook_into :webmock
  config.configure_rspec_metadata!
  config.default_cassette_options = { record: :none }
end
```

In `spec/rails_helper.rb`, uncomment/add the support loader line:

```ruby
Dir[Rails.root.join("spec/support/**/*.rb")].sort.each { |f| require f }
```

- [ ] **Step 5: Write `.rubocop.yml`**

```yaml
plugins:
  - rubocop-rails
  - rubocop-performance
  - rubocop-rake
  - rubocop-rspec

AllCops:
  TargetRubyVersion: 3.4
  NewCops: enable
  Exclude:
    - "db/schema.rb"
    - "db/migrate/*"
    - "bin/*"
    - "config/**/*"
    - "vendor/**/*"

RSpec/ExampleLength:
  Max: 15
RSpec/MultipleExpectations:
  Max: 3
RSpec/MultipleMemoizedHelpers:
  Max: 10
RSpec/NestedGroups:
  Max: 4
```

- [ ] **Step 6: Smoke-test a trivial spec**

Create `spec/smoke_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe "smoke" do
  it "boots" do
    expect(Rails.application).to be_present
  end
end
```

- [ ] **Step 7: Run the suite and linter**

Run: `bundle exec rspec spec/smoke_spec.rb`
Expected: `1 example, 0 failures`
Run: `bundle exec rubocop`
Expected: no offenses (fix any generated-file offenses via the Exclude list).

- [ ] **Step 8: Commit**

```bash
git add -A
git commit -m "chore: scaffold Rails app with RSpec, RuboCop, SimpleCov"
```

---

### Task 2: Account model

**Files:**
- Create: `db/migrate/XXXX_create_accounts.rb`, `app/models/account.rb`, `spec/factories/accounts.rb`, `spec/models/account_spec.rb`

**Interfaces:**
- Produces:
  - `Account` with columns `label`, `online_id`, `account_id` (string), `auth_mode` (enum: `own_npsso`/`public`), `npsso` (encrypted text), `needs_reauth` (boolean, default false), `last_synced_at`, and summary fields `trophy_level` (int), `level_progress` (int), `earned_platinum/gold/silver/bronze` (int, default 0).
  - `Account.own_npsso` / `Account.public_account` enum scopes; `Account.default_reader` → first `own_npsso` account or `nil`.
  - Validations: `label` present + unique; `account_id` present + unique; `public` accounts require `account_id`; `own_npsso` accounts require `npsso`.

- [ ] **Step 1: Set up encryption keys for the test/dev env**

Run:

```bash
bin/rails db:encryption:init
```

Copy the printed keys into `config/credentials.yml.enc` via `bin/rails credentials:edit` (active_record_encryption block). For test, add to `config/environments/test.rb`:

```ruby
config.active_record.encryption.primary_key = "test" * 8
config.active_record.encryption.deterministic_key = "test" * 8
config.active_record.encryption.key_derivation_salt = "test" * 8
```

- [ ] **Step 2: Write the migration**

Generate then replace contents:

```bash
bin/rails generate migration CreateAccounts
```

```ruby
class CreateAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :accounts do |t|
      t.string :label, null: false
      t.string :online_id
      t.string :account_id, null: false
      t.integer :auth_mode, null: false, default: 0
      t.text :npsso
      t.boolean :needs_reauth, null: false, default: false
      t.datetime :last_synced_at
      t.integer :trophy_level
      t.integer :level_progress
      t.integer :earned_platinum, null: false, default: 0
      t.integer :earned_gold, null: false, default: 0
      t.integer :earned_silver, null: false, default: 0
      t.integer :earned_bronze, null: false, default: 0
      t.timestamps
    end
    add_index :accounts, :label, unique: true
    add_index :accounts, :account_id, unique: true
  end
end
```

Run: `bin/rails db:migrate`

- [ ] **Step 3: Write the factory**

`spec/factories/accounts.rb`:

```ruby
FactoryBot.define do
  factory :account do
    sequence(:label) { |n| "Account #{n}" }
    sequence(:account_id) { |n| "100000000000000#{n}" }
    online_id { "tester" }
    auth_mode { :own_npsso }
    npsso { "npsso-token" }

    trait :public_account do
      auth_mode { :public }
      npsso { nil }
    end
  end
end
```

- [ ] **Step 4: Write the failing model spec**

`spec/models/account_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe Account do
  it "requires a unique label" do
    create(:account, label: "Main")
    dup = build(:account, label: "Main")
    expect(dup).not_to be_valid
  end

  it "requires npsso for own_npsso accounts" do
    account = build(:account, auth_mode: :own_npsso, npsso: nil)
    expect(account).not_to be_valid
  end

  it "allows public accounts without npsso" do
    account = build(:account, :public_account)
    expect(account).to be_valid
  end

  it "encrypts the npsso at rest" do
    account = create(:account, npsso: "secret-token")
    raw = Account.connection.select_value("SELECT npsso FROM accounts WHERE id = #{account.id}")
    expect(raw).not_to include("secret-token")
  end

  it "exposes the first own_npsso account as the default reader" do
    create(:account, :public_account)
    reader = create(:account, auth_mode: :own_npsso)
    expect(Account.default_reader).to eq(reader)
  end
end
```

- [ ] **Step 5: Run to verify it fails**

Run: `bundle exec rspec spec/models/account_spec.rb`
Expected: FAIL (`uninitialized constant` / validations missing).

- [ ] **Step 6: Write the model**

`app/models/account.rb`:

```ruby
class Account < ApplicationRecord
  encrypts :npsso

  enum :auth_mode, { own_npsso: 0, public: 1 }, prefix: true

  has_many :account_games, dependent: :destroy
  has_many :games, through: :account_games
  has_many :account_trophies, dependent: :destroy

  validates :label, presence: true, uniqueness: true
  validates :account_id, presence: true, uniqueness: true
  validates :npsso, presence: true, if: :auth_mode_own_npsso?

  scope :default_reader, -> { auth_mode_own_npsso.first }
end
```

Note: `enum` with `public` as a value needs `prefix: true` (gives `auth_mode_public?`) to avoid clashing with Ruby's `public`. Adjust the `:public_account` factory/test names accordingly if the predicate is `auth_mode_public?`.

- [ ] **Step 7: Run to verify it passes**

Run: `bundle exec rspec spec/models/account_spec.rb`
Expected: PASS (all 5 examples).

- [ ] **Step 8: Commit**

```bash
git add -A
git commit -m "feat: add Account model with encrypted npsso and auth modes"
```

---

### Task 3: Game and AccountGame models

**Files:**
- Create: `db/migrate/XXXX_create_games.rb`, `db/migrate/XXXX_create_account_games.rb`, `app/models/game.rb`, `app/models/account_game.rb`, `spec/factories/games.rb`, `spec/factories/account_games.rb`, `spec/models/game_spec.rb`, `spec/models/account_game_spec.rb`

**Interfaces:**
- Produces:
  - `Game` columns: `np_communication_id` (string, unique), `np_service_name`, `title_name`, `platform`, `icon_url`, `total_platinum/gold/silver/bronze` (int default 0), `trophy_set_version`. `has_many :account_games`, `has_many :trophies`.
  - `AccountGame` columns: `account_id` (fk), `game_id` (fk), `progress` (int default 0), `earned_platinum/gold/silver/bronze` (int default 0), `last_played_at`, `hidden` (bool default false). Unique index on `[account_id, game_id]`.

- [ ] **Step 1: Write the migrations**

```ruby
class CreateGames < ActiveRecord::Migration[8.1]
  def change
    create_table :games do |t|
      t.string :np_communication_id, null: false
      t.string :np_service_name, null: false
      t.string :title_name, null: false
      t.string :platform
      t.string :icon_url
      t.integer :total_platinum, null: false, default: 0
      t.integer :total_gold, null: false, default: 0
      t.integer :total_silver, null: false, default: 0
      t.integer :total_bronze, null: false, default: 0
      t.string :trophy_set_version
      t.timestamps
    end
    add_index :games, :np_communication_id, unique: true
  end
end
```

```ruby
class CreateAccountGames < ActiveRecord::Migration[8.1]
  def change
    create_table :account_games do |t|
      t.references :account, null: false, foreign_key: true
      t.references :game, null: false, foreign_key: true
      t.integer :progress, null: false, default: 0
      t.integer :earned_platinum, null: false, default: 0
      t.integer :earned_gold, null: false, default: 0
      t.integer :earned_silver, null: false, default: 0
      t.integer :earned_bronze, null: false, default: 0
      t.datetime :last_played_at
      t.boolean :hidden, null: false, default: false
      t.timestamps
    end
    add_index :account_games, %i[account_id game_id], unique: true
  end
end
```

Run: `bin/rails db:migrate`

- [ ] **Step 2: Write the factories**

`spec/factories/games.rb`:

```ruby
FactoryBot.define do
  factory :game do
    sequence(:np_communication_id) { |n| "NPWR#{10_000 + n}_00" }
    np_service_name { "trophy2" }
    title_name { "Astro's Playroom" }
    platform { "PS5" }
    total_platinum { 1 }
    total_gold { 2 }
    total_silver { 5 }
    total_bronze { 20 }
  end
end
```

`spec/factories/account_games.rb`:

```ruby
FactoryBot.define do
  factory :account_game do
    account
    game
    progress { 50 }
  end
end
```

- [ ] **Step 3: Write the failing specs**

`spec/models/game_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe Game do
  it "requires a unique np_communication_id" do
    create(:game, np_communication_id: "NPWR20188_00")
    dup = build(:game, np_communication_id: "NPWR20188_00")
    expect(dup).not_to be_valid
  end

  it "has many account_games" do
    game = create(:game)
    create(:account_game, game: game)
    expect(game.account_games.count).to eq(1)
  end
end
```

`spec/models/account_game_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe AccountGame do
  it "is unique per account and game" do
    existing = create(:account_game)
    dup = build(:account_game, account: existing.account, game: existing.game)
    expect(dup).not_to be_valid
  end
end
```

- [ ] **Step 4: Run to verify they fail**

Run: `bundle exec rspec spec/models/game_spec.rb spec/models/account_game_spec.rb`
Expected: FAIL.

- [ ] **Step 5: Write the models**

`app/models/game.rb`:

```ruby
class Game < ApplicationRecord
  has_many :account_games, dependent: :destroy
  has_many :accounts, through: :account_games
  has_many :trophies, dependent: :destroy

  validates :np_communication_id, presence: true, uniqueness: true
  validates :title_name, presence: true
end
```

`app/models/account_game.rb`:

```ruby
class AccountGame < ApplicationRecord
  belongs_to :account
  belongs_to :game

  validates :account_id, uniqueness: { scope: :game_id }
end
```

- [ ] **Step 6: Run to verify they pass**

Run: `bundle exec rspec spec/models/game_spec.rb spec/models/account_game_spec.rb`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: add Game and AccountGame models"
```

---

### Task 4: Trophy and AccountTrophy models

**Files:**
- Create: `db/migrate/XXXX_create_trophies.rb`, `db/migrate/XXXX_create_account_trophies.rb`, `app/models/trophy.rb`, `app/models/account_trophy.rb`, `spec/factories/trophies.rb`, `spec/factories/account_trophies.rb`, `spec/models/trophy_spec.rb`, `spec/models/account_trophy_spec.rb`

**Interfaces:**
- Produces:
  - `Trophy` columns: `game_id` (fk), `psn_trophy_id` (int — PSN index within set), `group_id`, `trophy_type`, `name`, `detail`, `icon_url`, `hidden` (bool default false). Unique index `[game_id, psn_trophy_id]`. `belongs_to :game`, `has_many :account_trophies`.
  - `AccountTrophy` columns: `account_id` (fk), `trophy_id` (fk → trophies.id), `earned` (bool default false), `earned_at`. Unique index `[account_id, trophy_id]`.

- [ ] **Step 1: Write the migrations**

```ruby
class CreateTrophies < ActiveRecord::Migration[8.1]
  def change
    create_table :trophies do |t|
      t.references :game, null: false, foreign_key: true
      t.integer :psn_trophy_id, null: false
      t.string :group_id
      t.string :trophy_type
      t.string :name
      t.text :detail
      t.string :icon_url
      t.boolean :hidden, null: false, default: false
      t.timestamps
    end
    add_index :trophies, %i[game_id psn_trophy_id], unique: true
  end
end
```

```ruby
class CreateAccountTrophies < ActiveRecord::Migration[8.1]
  def change
    create_table :account_trophies do |t|
      t.references :account, null: false, foreign_key: true
      t.references :trophy, null: false, foreign_key: true
      t.boolean :earned, null: false, default: false
      t.datetime :earned_at
      t.timestamps
    end
    add_index :account_trophies, %i[account_id trophy_id], unique: true
  end
end
```

Run: `bin/rails db:migrate`

- [ ] **Step 2: Write the factories**

`spec/factories/trophies.rb`:

```ruby
FactoryBot.define do
  factory :trophy do
    game
    sequence(:psn_trophy_id) { |n| n }
    group_id { "default" }
    trophy_type { "bronze" }
    name { "First Steps" }
    detail { "Do the thing." }
    hidden { false }
  end
end
```

`spec/factories/account_trophies.rb`:

```ruby
FactoryBot.define do
  factory :account_trophy do
    account
    trophy
    earned { false }
  end
end
```

- [ ] **Step 3: Write the failing specs**

`spec/models/trophy_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe Trophy do
  it "is unique per game and psn_trophy_id" do
    existing = create(:trophy)
    dup = build(:trophy, game: existing.game, psn_trophy_id: existing.psn_trophy_id)
    expect(dup).not_to be_valid
  end
end
```

`spec/models/account_trophy_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe AccountTrophy do
  it "is unique per account and trophy" do
    existing = create(:account_trophy)
    dup = build(:account_trophy, account: existing.account, trophy: existing.trophy)
    expect(dup).not_to be_valid
  end
end
```

- [ ] **Step 4: Run to verify they fail**

Run: `bundle exec rspec spec/models/trophy_spec.rb spec/models/account_trophy_spec.rb`
Expected: FAIL.

- [ ] **Step 5: Write the models**

`app/models/trophy.rb`:

```ruby
class Trophy < ApplicationRecord
  belongs_to :game
  has_many :account_trophies, dependent: :destroy

  validates :psn_trophy_id, uniqueness: { scope: :game_id }
end
```

`app/models/account_trophy.rb`:

```ruby
class AccountTrophy < ApplicationRecord
  belongs_to :account
  belongs_to :trophy

  validates :account_id, uniqueness: { scope: :trophy_id }
end
```

- [ ] **Step 6: Run to verify they pass**

Run: `bundle exec rspec spec/models/trophy_spec.rb spec/models/account_trophy_spec.rb`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: add Trophy and AccountTrophy models"
```

---

### Task 5: PsnSession service

**Files:**
- Create: `app/services/psn_session.rb`, `spec/services/psn_session_spec.rb`

**Interfaces:**
- Consumes: `Account` (Task 2); `PSN::Client::Auth.authenticate`, `PSN::Client::Trophies` (gem).
- Produces:
  - `PsnSession.new(account, reader: nil)`
  - `#trophies` → memoized `PSN::Client::Trophies` authenticated as the right account. For `own_npsso`: authenticates with the account's own NPSSO. For `public`: authenticates with `reader` (defaults to `Account.default_reader`); raises `PsnSession::NoReaderError` if none.
  - `#user_id` → `"me"` for `own_npsso`, `account.account_id` for `public`.
  - Authentication failures propagate as `PSN::Client::Error`.

- [ ] **Step 1: Write the failing spec**

`spec/services/psn_session_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe PsnSession do
  let(:trophies_client) { instance_double(PSN::Client::Trophies) }

  before do
    allow(PSN::Client::Trophies).to receive(:new).and_return(trophies_client)
  end

  it "authenticates with the account's own npsso for own_npsso accounts" do
    account = create(:account, auth_mode: :own_npsso, npsso: "my-token")
    allow(PSN::Client::Auth).to receive(:authenticate) do
      expect(ENV.fetch("PSN_NPSSO")).to eq("my-token")
      "access-token"
    end

    session = described_class.new(account)

    expect(session.trophies).to eq(trophies_client)
    expect(session.user_id).to eq("me")
    expect(PSN::Client::Trophies).to have_received(:new).with("access-token")
  end

  it "authenticates with a reader and uses the account_id for public accounts" do
    reader = create(:account, auth_mode: :own_npsso, npsso: "reader-token")
    account = create(:account, :public_account, account_id: "555")
    allow(PSN::Client::Auth).to receive(:authenticate) do
      expect(ENV.fetch("PSN_NPSSO")).to eq("reader-token")
      "access-token"
    end

    session = described_class.new(account, reader: reader)

    expect(session.user_id).to eq("555")
    expect(session.trophies).to eq(trophies_client)
  end

  it "raises when a public account has no reader" do
    account = create(:account, :public_account)
    expect { described_class.new(account).trophies }
      .to raise_error(PsnSession::NoReaderError)
  end
end
```

- [ ] **Step 2: Run to verify it fails**

Run: `bundle exec rspec spec/services/psn_session_spec.rb`
Expected: FAIL (`uninitialized constant PsnSession`).

- [ ] **Step 3: Write the service**

`app/services/psn_session.rb`:

```ruby
class PsnSession
  class NoReaderError < StandardError; end

  def initialize(account, reader: nil)
    @account = account
    @reader = reader
  end

  def trophies
    @trophies ||= PSN::Client::Trophies.new(access_token)
  end

  def user_id
    @account.auth_mode_public? ? @account.account_id : "me"
  end

  private

  def access_token
    npsso = authenticating_account.npsso
    previous = ENV.fetch("PSN_NPSSO", nil)
    ENV["PSN_NPSSO"] = npsso
    PSN::Client::Auth.authenticate
  ensure
    ENV["PSN_NPSSO"] = previous
  end

  def authenticating_account
    return @account if @account.auth_mode_own_npsso?

    reader = @reader || Account.default_reader
    raise NoReaderError, "no own_npsso account available to read public data" unless reader

    reader
  end
end
```

Note: `ENV["PSN_NPSSO"]` is mutated globally, so syncs must run sequentially — enforced by a single Solid Queue worker (Task 7 note). The `ensure` restores any prior value.

- [ ] **Step 4: Run to verify it passes**

Run: `bundle exec rspec spec/services/psn_session_spec.rb`
Expected: PASS (3 examples).

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: add PsnSession to authenticate psn-client per account"
```

---

### Task 6: AccountSyncService

**Files:**
- Create: `app/services/account_sync_service.rb`, `spec/services/account_sync_service_spec.rb`

**Interfaces:**
- Consumes: `Account`, `Game`, `AccountGame` (Tasks 2–3); a session responding to `#trophies` and `#user_id` (Task 5).
- Produces:
  - `AccountSyncService.new(account, session: PsnSession.new(account))`
  - `#call` → updates the account summary from `trophy_summary`, upserts `Game` + `AccountGame` from `trophy_titles`, sets `last_synced_at`, returns the account. Upserts never delete existing rows. Raises `PSN::Client::Error` on API failure (caller handles).

- [ ] **Step 1: Write the failing spec**

`spec/services/account_sync_service_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe AccountSyncService do
  let(:account) { create(:account) }
  let(:client) { instance_double(PSN::Client::Trophies) }
  let(:session) { instance_double(PsnSession, trophies: client, user_id: "me") }

  let(:summary) do
    { "trophyLevel" => 437, "progress" => 40,
      "earnedTrophies" => { "bronze" => 10, "silver" => 5, "gold" => 2, "platinum" => 1 } }
  end

  let(:titles) do
    { "trophyTitles" => [
      { "npServiceName" => "trophy2", "npCommunicationId" => "NPWR21575_00",
        "trophyTitleName" => "Destiny 2", "trophyTitleIconUrl" => "https://icon",
        "trophyTitlePlatform" => "PS5",
        "definedTrophies" => { "bronze" => 30, "silver" => 10, "gold" => 4, "platinum" => 1 },
        "progress" => 53,
        "earnedTrophies" => { "bronze" => 15, "silver" => 5, "gold" => 2, "platinum" => 0 },
        "hiddenFlag" => false, "lastUpdatedDateTime" => "2021-03-17T21:58:18Z" }
    ] }
  end

  before do
    allow(client).to receive(:trophy_summary).with(user_id: "me").and_return(summary)
    allow(client).to receive(:trophy_titles).with(user_id: "me").and_return(titles)
  end

  it "updates the account summary" do
    described_class.new(account, session: session).call
    expect(account.reload).to have_attributes(
      trophy_level: 437, level_progress: 40,
      earned_platinum: 1, earned_gold: 2, earned_silver: 5, earned_bronze: 10
    )
  end

  it "creates the game and the account_game progress row" do
    described_class.new(account, session: session).call
    game = Game.find_by(np_communication_id: "NPWR21575_00")
    expect(game).to have_attributes(title_name: "Destiny 2", platform: "PS5", total_bronze: 30)
    expect(account.account_games.find_by(game: game).progress).to eq(53)
  end

  it "is idempotent and updates progress on re-sync" do
    described_class.new(account, session: session).call
    titles["trophyTitles"][0]["progress"] = 80
    described_class.new(account, session: session).call
    game = Game.find_by(np_communication_id: "NPWR21575_00")
    expect(Game.count).to eq(1)
    expect(account.account_games.find_by(game: game).progress).to eq(80)
  end

  it "sets last_synced_at" do
    expect { described_class.new(account, session: session).call }
      .to change { account.reload.last_synced_at }.from(nil)
  end
end
```

- [ ] **Step 2: Run to verify it fails**

Run: `bundle exec rspec spec/services/account_sync_service_spec.rb`
Expected: FAIL (`uninitialized constant AccountSyncService`).

- [ ] **Step 3: Write the service**

`app/services/account_sync_service.rb`:

```ruby
class AccountSyncService
  def initialize(account, session: PsnSession.new(account))
    @account = account
    @session = session
  end

  def call
    sync_summary
    sync_titles
    @account.update!(last_synced_at: Time.current, needs_reauth: false)
    @account
  end

  private

  def client = @session.trophies
  def user_id = @session.user_id

  def sync_summary
    data = client.trophy_summary(user_id: user_id)
    earned = data.fetch("earnedTrophies", {})
    @account.update!(
      trophy_level: data["trophyLevel"],
      level_progress: data["progress"],
      earned_platinum: earned["platinum"].to_i,
      earned_gold: earned["gold"].to_i,
      earned_silver: earned["silver"].to_i,
      earned_bronze: earned["bronze"].to_i
    )
  end

  def sync_titles
    client.trophy_titles(user_id: user_id).fetch("trophyTitles", []).each do |title|
      game = upsert_game(title)
      upsert_account_game(game, title)
    end
  end

  def upsert_game(title)
    defined = title.fetch("definedTrophies", {})
    game = Game.find_or_initialize_by(np_communication_id: title["npCommunicationId"])
    game.update!(
      np_service_name: title["npServiceName"],
      title_name: title["trophyTitleName"],
      platform: title["trophyTitlePlatform"],
      icon_url: title["trophyTitleIconUrl"],
      total_platinum: defined["platinum"].to_i,
      total_gold: defined["gold"].to_i,
      total_silver: defined["silver"].to_i,
      total_bronze: defined["bronze"].to_i
    )
    game
  end

  def upsert_account_game(game, title)
    earned = title.fetch("earnedTrophies", {})
    ag = @account.account_games.find_or_initialize_by(game: game)
    ag.update!(
      progress: title["progress"].to_i,
      earned_platinum: earned["platinum"].to_i,
      earned_gold: earned["gold"].to_i,
      earned_silver: earned["silver"].to_i,
      earned_bronze: earned["bronze"].to_i,
      last_played_at: title["lastUpdatedDateTime"],
      hidden: title["hiddenFlag"] || false
    )
  end
end
```

- [ ] **Step 4: Run to verify it passes**

Run: `bundle exec rspec spec/services/account_sync_service_spec.rb`
Expected: PASS (4 examples).

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: add AccountSyncService for summary and titles"
```

---

### Task 7: AccountSyncJob

**Files:**
- Create: `app/jobs/account_sync_job.rb`, `spec/jobs/account_sync_job_spec.rb`
- Modify: `config/environments/development.rb` (Solid Queue single worker note)

**Interfaces:**
- Consumes: `AccountSyncService` (Task 6), `PsnSession` (Task 5), `Account`.
- Produces: `AccountSyncJob.perform_later(account.id)` — runs the sync; on `PSN::Client::Error` sets `account.needs_reauth = true` and swallows the error (cached data stays intact).

- [ ] **Step 1: Write the failing spec**

`spec/jobs/account_sync_job_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe AccountSyncJob do
  let(:account) { create(:account) }

  it "runs the sync service for the account" do
    service = instance_double(AccountSyncService, call: account)
    allow(AccountSyncService).to receive(:new).and_return(service)

    described_class.perform_now(account.id)

    expect(service).to have_received(:call)
  end

  it "flags needs_reauth when authentication fails" do
    service = instance_double(AccountSyncService)
    allow(AccountSyncService).to receive(:new).and_return(service)
    allow(service).to receive(:call).and_raise(PSN::Client::Error)

    described_class.perform_now(account.id)

    expect(account.reload.needs_reauth).to be(true)
  end
end
```

- [ ] **Step 2: Run to verify it fails**

Run: `bundle exec rspec spec/jobs/account_sync_job_spec.rb`
Expected: FAIL.

- [ ] **Step 3: Write the job**

`app/jobs/account_sync_job.rb`:

```ruby
class AccountSyncJob < ApplicationJob
  queue_as :default

  def perform(account_id)
    account = Account.find(account_id)
    AccountSyncService.new(account).call
  rescue PSN::Client::Error
    account&.update!(needs_reauth: true)
  end
end
```

- [ ] **Step 4: Run to verify it passes**

Run: `bundle exec rspec spec/jobs/account_sync_job_spec.rb`
Expected: PASS (2 examples).

- [ ] **Step 5: Enforce sequential syncs**

Because `PsnSession` mutates `ENV["PSN_NPSSO"]`, the Solid Queue worker must process one job at a time. In `config/queue.yml` set the default worker `threads: 1` and a single process. Add a comment explaining why.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat: add AccountSyncJob with needs_reauth handling"
```

---

### Task 8: Accounts controller and views

**Files:**
- Create: `app/controllers/accounts_controller.rb`, `app/views/accounts/index.html.erb`, `app/views/accounts/_form.html.erb`, `app/views/accounts/new.html.erb`, `app/views/accounts/edit.html.erb`, `spec/requests/accounts_spec.rb`
- Modify: `config/routes.rb`

**Interfaces:**
- Consumes: `Account` (Task 2), `AccountSyncJob` (Task 7).
- Produces routes: `resources :accounts` plus `post "accounts/:id/sync"` (member, `sync`) and `post "accounts/sync_all"` (collection, `sync_all`). `sync` enqueues `AccountSyncJob` for one account; `sync_all` enqueues for every account.

- [ ] **Step 1: Add routes**

In `config/routes.rb`:

```ruby
resources :accounts do
  member { post :sync }
  collection { post :sync_all }
end
root "games#index"
```

- [ ] **Step 2: Write the failing request spec**

`spec/requests/accounts_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe "Accounts" do
  it "lists accounts" do
    create(:account, label: "Main")
    get accounts_path
    expect(response.body).to include("Main")
  end

  it "creates an account" do
    expect do
      post accounts_path, params: { account: {
        label: "Newest", account_id: "999", auth_mode: "own_npsso", npsso: "tok"
      } }
    end.to change(Account, :count).by(1)
  end

  it "enqueues a sync job for one account" do
    account = create(:account)
    expect { post sync_account_path(account) }
      .to have_enqueued_job(AccountSyncJob).with(account.id)
  end

  it "enqueues sync jobs for all accounts" do
    create_list(:account, 2)
    expect { post sync_all_accounts_path }
      .to have_enqueued_job(AccountSyncJob).twice
  end
end
```

- [ ] **Step 3: Run to verify it fails**

Run: `bundle exec rspec spec/requests/accounts_spec.rb`
Expected: FAIL.

- [ ] **Step 4: Write the controller**

`app/controllers/accounts_controller.rb`:

```ruby
class AccountsController < ApplicationController
  before_action :set_account, only: %i[edit update destroy sync]

  def index = (@accounts = Account.order(:label))
  def new = (@account = Account.new)
  def edit; end

  def create
    @account = Account.new(account_params)
    if @account.save
      redirect_to accounts_path, notice: "Account added."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def update
    if @account.update(account_params)
      redirect_to accounts_path, notice: "Account updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @account.destroy
    redirect_to accounts_path, notice: "Account removed."
  end

  def sync
    AccountSyncJob.perform_later(@account.id)
    redirect_to accounts_path, notice: "Syncing #{@account.label}…"
  end

  def sync_all
    Account.find_each { |a| AccountSyncJob.perform_later(a.id) }
    redirect_to accounts_path, notice: "Syncing all accounts…"
  end

  private

  def set_account = (@account = Account.find(params[:id]))

  def account_params
    params.require(:account).permit(:label, :online_id, :account_id, :auth_mode, :npsso)
  end
end
```

- [ ] **Step 5: Write the views**

`app/views/accounts/index.html.erb`:

```erb
<div class="p-6 max-w-4xl mx-auto">
  <div class="flex items-center justify-between mb-4">
    <h1 class="text-2xl font-bold">Accounts</h1>
    <div class="flex gap-2">
      <%= button_to "Sync all", sync_all_accounts_path, class: "px-3 py-2 bg-blue-600 text-white rounded" %>
      <%= link_to "Add account", new_account_path, class: "px-3 py-2 bg-gray-800 text-white rounded" %>
    </div>
  </div>

  <table class="w-full text-left border-collapse">
    <thead><tr class="border-b">
      <th class="py-2">Label</th><th>Mode</th><th>Last synced</th><th></th>
    </tr></thead>
    <tbody>
      <% @accounts.each do |account| %>
        <tr class="border-b">
          <td class="py-2">
            <%= account.label %>
            <% if account.needs_reauth %>
              <span class="ml-2 text-xs bg-red-100 text-red-700 px-2 py-1 rounded">needs re-auth</span>
            <% end %>
          </td>
          <td><%= account.auth_mode.humanize %></td>
          <td><%= account.last_synced_at&.strftime("%Y-%m-%d %H:%M") || "never" %></td>
          <td class="flex gap-2 py-2">
            <%= button_to "Sync", sync_account_path(account), class: "px-2 py-1 bg-blue-600 text-white rounded" %>
            <%= link_to "Edit", edit_account_path(account), class: "px-2 py-1 bg-gray-200 rounded" %>
          </td>
        </tr>
      <% end %>
    </tbody>
  </table>
</div>
```

`app/views/accounts/_form.html.erb`:

```erb
<%= form_with model: account, class: "p-6 max-w-md mx-auto space-y-4" do |f| %>
  <% if account.errors.any? %>
    <div class="bg-red-100 text-red-700 p-3 rounded">
      <%= account.errors.full_messages.to_sentence %>
    </div>
  <% end %>
  <div><%= f.label :label %><%= f.text_field :label, class: "w-full border rounded p-2" %></div>
  <div><%= f.label :online_id %><%= f.text_field :online_id, class: "w-full border rounded p-2" %></div>
  <div><%= f.label :account_id, "Numeric account ID" %><%= f.text_field :account_id, class: "w-full border rounded p-2" %></div>
  <div><%= f.label :auth_mode %><%= f.select :auth_mode, Account.auth_modes.keys.map { |k| [k.humanize, k] }, {}, class: "w-full border rounded p-2" %></div>
  <div><%= f.label :npsso, "NPSSO (own_npsso only)" %><%= f.text_field :npsso, class: "w-full border rounded p-2" %></div>
  <%= f.submit "Save", class: "px-4 py-2 bg-blue-600 text-white rounded" %>
<% end %>
```

`app/views/accounts/new.html.erb`:

```erb
<h1 class="text-2xl font-bold p-6 max-w-md mx-auto">Add account</h1>
<%= render "form", account: @account %>
```

`app/views/accounts/edit.html.erb`:

```erb
<h1 class="text-2xl font-bold p-6 max-w-md mx-auto">Edit account</h1>
<%= render "form", account: @account %>
```

- [ ] **Step 6: Run to verify it passes**

Run: `bundle exec rspec spec/requests/accounts_spec.rb`
Expected: PASS (4 examples).

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: add account management UI with sync triggers"
```

---

### Task 9: Game grid (home page)

**Files:**
- Create: `app/controllers/games_controller.rb`, `app/views/games/index.html.erb`, `app/helpers/games_helper.rb`, `spec/requests/games_index_spec.rb`
- (`root "games#index"` already added in Task 8)

**Interfaces:**
- Consumes: `Game`, `AccountGame`, `Account` (Tasks 2–3).
- Produces:
  - `GamesController#index` assigns `@accounts` (ordered by label) and `@games` filtered/sorted/searched, plus a progress lookup. Query params: `q` (title search), `platform`, `filter` (`incomplete` | `platinum` | `owned_by_newest`), `sort` (`name` | `progress`).
  - `games_helper#progress_for(account, game)` → the `AccountGame` for a pair, or `nil`.

- [ ] **Step 1: Write the failing request spec**

`spec/requests/games_index_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe "Games index" do
  it "shows a game owned by an account" do
    account = create(:account, label: "Main")
    game = create(:game, title_name: "Bloodborne")
    create(:account_game, account: account, game: game, progress: 75)

    get root_path

    expect(response.body).to include("Bloodborne")
    expect(response.body).to include("Main")
    expect(response.body).to include("75%")
  end

  it "filters by title search" do
    create(:account_game, game: create(:game, title_name: "Bloodborne"))
    create(:account_game, game: create(:game, title_name: "Returnal"))

    get root_path, params: { q: "blood" }

    expect(response.body).to include("Bloodborne")
    expect(response.body).not_to include("Returnal")
  end

  it "filters to incomplete games" do
    create(:account_game, game: create(:game, title_name: "Done"), progress: 100)
    create(:account_game, game: create(:game, title_name: "WIP"), progress: 40)

    get root_path, params: { filter: "incomplete" }

    expect(response.body).to include("WIP")
    expect(response.body).not_to include("Done")
  end
end
```

- [ ] **Step 2: Run to verify it fails**

Run: `bundle exec rspec spec/requests/games_index_spec.rb`
Expected: FAIL.

- [ ] **Step 3: Write the helper**

`app/helpers/games_helper.rb`:

```ruby
module GamesHelper
  def progress_for(progress_index, account, game)
    progress_index[[account.id, game.id]]
  end
end
```

- [ ] **Step 4: Write the controller**

`app/controllers/games_controller.rb`:

```ruby
class GamesController < ApplicationController
  def index
    @accounts = Account.order(:label)
    @games = filtered_games
    @progress_index = AccountGame.where(game_id: @games.map(&:id))
                                 .index_by { |ag| [ag.account_id, ag.game_id] }
  end

  private

  def filtered_games
    scope = Game.joins(:account_games).distinct
    scope = scope.where("title_name LIKE ?", "%#{params[:q]}%") if params[:q].present?
    scope = scope.where(platform: params[:platform]) if params[:platform].present?
    scope = apply_filter(scope)
    apply_sort(scope)
  end

  def apply_filter(scope)
    case params[:filter]
    when "incomplete"
      scope.where(account_games: { progress: 0...100 })
    when "platinum"
      scope.where(account_games: { earned_platinum: 1.. })
    when "owned_by_newest"
      newest = Account.order(:created_at).last
      newest ? scope.where(account_games: { account_id: newest.id }) : scope
    else
      scope
    end
  end

  def apply_sort(scope)
    case params[:sort]
    when "progress"
      scope.order("account_games.progress DESC")
    else
      scope.order(:title_name)
    end
  end
end
```

- [ ] **Step 5: Write the view**

`app/views/games/index.html.erb`:

```erb
<div class="p-6">
  <div class="flex items-center justify-between mb-4">
    <h1 class="text-2xl font-bold">Trophy Dashboard</h1>
    <%= link_to "Accounts", accounts_path, class: "px-3 py-2 bg-gray-800 text-white rounded" %>
  </div>

  <%= form_with url: root_path, method: :get, class: "flex gap-2 mb-4" do %>
    <%= text_field_tag :q, params[:q], placeholder: "Search title…", class: "border rounded p-2" %>
    <%= select_tag :filter, options_for_select(
      [["All", ""], ["Incomplete", "incomplete"], ["Platinum earned", "platinum"], ["Owned by newest", "owned_by_newest"]],
      params[:filter]), class: "border rounded p-2" %>
    <%= select_tag :sort, options_for_select([["Name", "name"], ["Progress", "progress"]], params[:sort]), class: "border rounded p-2" %>
    <%= submit_tag "Apply", class: "px-3 py-2 bg-blue-600 text-white rounded" %>
  <% end %>

  <table class="w-full border-collapse">
    <thead>
      <tr class="border-b text-left">
        <th class="py-2">Game</th>
        <% @accounts.each do |account| %>
          <th class="px-3"><%= account.label %></th>
        <% end %>
      </tr>
    </thead>
    <tbody>
      <% @games.each do |game| %>
        <tr class="border-b hover:bg-gray-50">
          <td class="py-2">
            <%= link_to game.title_name, game_path(game), class: "font-medium text-blue-700" %>
            <span class="ml-2 text-xs bg-gray-200 px-2 py-1 rounded"><%= game.platform %></span>
          </td>
          <% @accounts.each do |account| %>
            <% ag = progress_for(@progress_index, account, game) %>
            <td class="px-3 text-center">
              <%= ag ? "#{ag.progress}%" : "—" %>
            </td>
          <% end %>
        </tr>
      <% end %>
    </tbody>
  </table>
</div>
```

- [ ] **Step 6: Run to verify it passes**

Run: `bundle exec rspec spec/requests/games_index_spec.rb`
Expected: PASS (3 examples).

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: add game comparison grid with search, filter, sort"
```

---

### Task 10: GameSyncService

**Files:**
- Create: `app/services/game_sync_service.rb`, `spec/services/game_sync_service_spec.rb`

**Interfaces:**
- Consumes: `Game`, `Trophy`, `AccountTrophy`, `Account` (Tasks 2–4); a session per account (`PsnSession`, Task 5).
- Produces:
  - `GameSyncService.new(game, accounts:, session_for: ->(account) { PsnSession.new(account, reader: Account.default_reader) })`
  - `#call` → fetches `title_trophies` once (definitions → upsert `Trophy`), then `earned_trophies` per account (→ upsert `AccountTrophy` matched by `psn_trophy_id`). Idempotent. Updates `game.trophy_set_version`. Skips accounts that don't own the game (no `AccountGame`).

- [ ] **Step 1: Write the failing spec**

`spec/services/game_sync_service_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe GameSyncService do
  let(:game) { create(:game, np_service_name: "trophy2", np_communication_id: "NPWR20188_00") }
  let(:account) { create(:account) }
  let(:client) { instance_double(PSN::Client::Trophies) }
  let(:session) { instance_double(PsnSession, trophies: client, user_id: "me") }

  let(:definitions) do
    { "trophySetVersion" => "01.00", "trophies" => [
      { "trophyId" => 0, "trophyHidden" => false, "trophyType" => "platinum",
        "trophyName" => "All Done", "trophyDetail" => "Earn them all", "trophyIconUrl" => "https://t0",
        "trophyGroupId" => "default" }
    ] }
  end

  let(:earned) do
    { "trophies" => [
      { "trophyId" => 0, "earned" => true, "earnedDateTime" => "2020-11-20T23:53:13Z" }
    ] }
  end

  before do
    create(:account_game, account: account, game: game)
    allow(client).to receive(:title_trophies)
      .with(np_communication_id: "NPWR20188_00", np_service_name: "trophy2").and_return(definitions)
    allow(client).to receive(:earned_trophies)
      .with(np_communication_id: "NPWR20188_00", np_service_name: "trophy2", user_id: "me").and_return(earned)
  end

  def run
    described_class.new(game, accounts: [account], session_for: ->(_a) { session }).call
  end

  it "upserts trophy definitions" do
    run
    trophy = game.trophies.find_by(psn_trophy_id: 0)
    expect(trophy).to have_attributes(name: "All Done", trophy_type: "platinum", hidden: false)
  end

  it "records earned status per account" do
    run
    trophy = game.trophies.find_by(psn_trophy_id: 0)
    at = AccountTrophy.find_by(account: account, trophy: trophy)
    expect(at.earned).to be(true)
    expect(at.earned_at).to be_present
  end

  it "updates the trophy set version" do
    run
    expect(game.reload.trophy_set_version).to eq("01.00")
  end

  it "is idempotent" do
    run
    run
    expect(game.trophies.count).to eq(1)
    expect(AccountTrophy.count).to eq(1)
  end
end
```

- [ ] **Step 2: Run to verify it fails**

Run: `bundle exec rspec spec/services/game_sync_service_spec.rb`
Expected: FAIL.

- [ ] **Step 3: Write the service**

`app/services/game_sync_service.rb`:

```ruby
class GameSyncService
  def initialize(game, accounts:, session_for: ->(account) { PsnSession.new(account, reader: Account.default_reader) })
    @game = game
    @accounts = accounts
    @session_for = session_for
  end

  def call
    sync_definitions
    @accounts.each { |account| sync_earned(account) }
    @game
  end

  private

  def sync_definitions
    any_session = @session_for.call(@accounts.first)
    data = any_session.trophies.title_trophies(
      np_communication_id: @game.np_communication_id,
      np_service_name: @game.np_service_name
    )
    @game.update!(trophy_set_version: data["trophySetVersion"]) if data["trophySetVersion"]
    data.fetch("trophies", []).each { |t| upsert_trophy(t) }
  end

  def upsert_trophy(data)
    trophy = @game.trophies.find_or_initialize_by(psn_trophy_id: data["trophyId"])
    trophy.update!(
      group_id: data["trophyGroupId"],
      trophy_type: data["trophyType"],
      name: data["trophyName"],
      detail: data["trophyDetail"],
      icon_url: data["trophyIconUrl"],
      hidden: data["trophyHidden"] || false
    )
  end

  def sync_earned(account)
    return unless @game.account_games.exists?(account: account)

    session = @session_for.call(account)
    earned = session.trophies.earned_trophies(
      np_communication_id: @game.np_communication_id,
      np_service_name: @game.np_service_name,
      user_id: session.user_id
    )
    by_id = @game.trophies.index_by(&:psn_trophy_id)
    earned.fetch("trophies", []).each do |row|
      trophy = by_id[row["trophyId"]]
      next unless trophy

      upsert_account_trophy(account, trophy, row)
    end
  end

  def upsert_account_trophy(account, trophy, row)
    at = AccountTrophy.find_or_initialize_by(account: account, trophy: trophy)
    at.update!(earned: row["earned"] || false, earned_at: row["earnedDateTime"])
  end
end
```

- [ ] **Step 4: Run to verify it passes**

Run: `bundle exec rspec spec/services/game_sync_service_spec.rb`
Expected: PASS (4 examples).

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: add GameSyncService for lazy trophy detail sync"
```

---

### Task 11: Game drill-down view (with lazy sync)

**Files:**
- Create: `app/views/games/show.html.erb`, `spec/requests/games_show_spec.rb`
- Modify: `app/controllers/games_controller.rb` (add `show`)

**Interfaces:**
- Consumes: `Game`, `Trophy`, `AccountTrophy`, `GameSyncService` (Task 10).
- Produces: `GamesController#show` — on first view (no trophies cached for the game) runs `GameSyncService` synchronously for the owning accounts, then renders one row per trophy with a ✓/✗ cell per owning account. `@accounts` = accounts that own the game.

- [ ] **Step 1: Write the failing request spec**

`spec/requests/games_show_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe "Game show" do
  let(:game) { create(:game, title_name: "Astro's Playroom") }
  let(:account) { create(:account, label: "Main") }

  before { create(:account_game, account: account, game: game) }

  it "triggers a game sync when no trophies are cached" do
    service = instance_double(GameSyncService, call: game)
    allow(GameSyncService).to receive(:new).and_return(service)

    get game_path(game)

    expect(GameSyncService).to have_received(:new)
  end

  it "renders cached trophies with earned status" do
    allow(GameSyncService).to receive(:new).and_return(instance_double(GameSyncService, call: game))
    trophy = create(:trophy, game: game, name: "All Done")
    create(:account_trophy, account: account, trophy: trophy, earned: true)

    get game_path(game)

    expect(response.body).to include("All Done")
    expect(response.body).to include("Main")
  end
end
```

- [ ] **Step 2: Run to verify it fails**

Run: `bundle exec rspec spec/requests/games_show_spec.rb`
Expected: FAIL.

- [ ] **Step 3: Add the `show` action**

Append to `app/controllers/games_controller.rb` (above `private`):

```ruby
  def show
    @game = Game.find(params[:id])
    @accounts = @game.accounts.order(:label)
    GameSyncService.new(@game, accounts: @accounts.to_a).call if @game.trophies.none?
    @trophies = @game.trophies.order(:psn_trophy_id)
    @earned_index = AccountTrophy.where(trophy_id: @trophies.map(&:id))
                                 .index_by { |at| [at.account_id, at.trophy_id] }
  end
```

- [ ] **Step 4: Write the view**

`app/views/games/show.html.erb`:

```erb
<div class="p-6">
  <%= link_to "← Back", root_path, class: "text-blue-700" %>
  <h1 class="text-2xl font-bold mt-2 mb-4"><%= @game.title_name %>
    <span class="text-sm bg-gray-200 px-2 py-1 rounded"><%= @game.platform %></span></h1>

  <table class="w-full border-collapse">
    <thead>
      <tr class="border-b text-left">
        <th class="py-2">Trophy</th>
        <th>Type</th>
        <% @accounts.each do |account| %><th class="px-3"><%= account.label %></th><% end %>
      </tr>
    </thead>
    <tbody>
      <% @trophies.each do |trophy| %>
        <tr class="border-b">
          <td class="py-2">
            <%= image_tag trophy.icon_url, class: "inline w-8 h-8 mr-2", loading: "lazy" if trophy.icon_url %>
            <span class="font-medium"><%= trophy.name %></span>
            <div class="text-sm text-gray-500"><%= trophy.detail %></div>
          </td>
          <td><%= trophy.trophy_type %></td>
          <% @accounts.each do |account| %>
            <% at = @earned_index[[account.id, trophy.id]] %>
            <td class="px-3 text-center">
              <% if at&.earned %>
                <span class="text-green-600" title="<%= at.earned_at %>">✓</span>
              <% else %>
                <span class="text-gray-300">✗</span>
              <% end %>
            </td>
          <% end %>
        </tr>
      <% end %>
    </tbody>
  </table>
</div>
```

- [ ] **Step 5: Run to verify it passes**

Run: `bundle exec rspec spec/requests/games_show_spec.rb`
Expected: PASS (2 examples).

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat: add game drill-down with lazy trophy sync"
```

---

### Task 12: Checklist mode

**Files:**
- Modify: `app/controllers/games_controller.rb` (`show` reads `target` param), `app/views/games/show.html.erb`
- Create: `spec/requests/games_checklist_spec.rb`

**Interfaces:**
- Consumes: drill-down from Task 11.
- Produces: `show` accepts `?target=<account_id>`. When set, `@target` is that account; each trophy row is greyed if the target already earned it, and shows which *other* accounts have earned each not-yet-earned trophy.

- [ ] **Step 1: Write the failing spec**

`spec/requests/games_checklist_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe "Game checklist mode" do
  let(:game) { create(:game) }
  let(:newest) { create(:account, label: "Newest") }
  let(:veteran) { create(:account, label: "Veteran") }

  before do
    create(:account_game, account: newest, game: game)
    create(:account_game, account: veteran, game: game)
    allow(GameSyncService).to receive(:new).and_return(instance_double(GameSyncService, call: game))
  end

  it "marks trophies the target still needs and shows who else has them" do
    trophy = create(:trophy, game: game, name: "Tough One")
    create(:account_trophy, account: newest, trophy: trophy, earned: false)
    create(:account_trophy, account: veteran, trophy: trophy, earned: true)

    get game_path(game, target: newest.id)

    expect(response.body).to include("Tough One")
    expect(response.body).to include("Veteran") # shown as "already earned on"
  end
end
```

- [ ] **Step 2: Run to verify it fails**

Run: `bundle exec rspec spec/requests/games_checklist_spec.rb`
Expected: FAIL.

- [ ] **Step 3: Update the controller `show`**

Add after `@earned_index` is built:

```ruby
    @target = @accounts.find { |a| a.id.to_s == params[:target].to_s }
```

- [ ] **Step 4: Update the view**

Add a target selector under the title in `show.html.erb`:

```erb
<%= form_with url: game_path(@game), method: :get, class: "mb-4" do %>
  <%= select_tag :target, options_for_select(
    [["— checklist off —", ""]] + @accounts.map { |a| [a.label, a.id] }, @target&.id),
    onchange: "this.form.submit()", class: "border rounded p-2" %>
<% end %>
```

Replace the trophy `<tr>` opening tag and add a "remaining" annotation cell. Inside the `@trophies.each` loop, compute the target's status and the other earners:

```erb
<% target_at = @target && @earned_index[[@target.id, trophy.id]] %>
<% earned_by_target = target_at&.earned %>
<tr class="border-b <%= 'opacity-40' if @target && earned_by_target %>">
```

And after the per-account cells, when in checklist mode and the target hasn't earned it, list other accounts who have:

```erb
<% if @target && !earned_by_target %>
  <td class="px-3 text-sm text-amber-700">
    <% others = @accounts.reject { |a| a == @target }.select { |a| @earned_index[[a.id, trophy.id]]&.earned } %>
    <% if others.any? %>already earned on <%= others.map(&:label).to_sentence %><% end %>
  </td>
<% end %>
```

(Add a matching empty `<th></th>` to the header row when `@target` is present so columns line up.)

- [ ] **Step 5: Run to verify it passes**

Run: `bundle exec rspec spec/requests/games_checklist_spec.rb`
Expected: PASS.

- [ ] **Step 6: Run the full suite and linter**

Run: `bundle exec rspec`
Expected: all green.
Run: `bundle exec rubocop`
Expected: no offenses.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: add checklist mode to game drill-down"
```

---

### Task 13: Sync feedback polish (Turbo flash + needs-reauth on grid)

**Files:**
- Modify: `app/views/layouts/application.html.erb` (flash rendering), `app/views/games/index.html.erb` (needs-reauth indicator in account headers)
- Create: `spec/requests/sync_feedback_spec.rb`

**Interfaces:**
- Consumes: flash from controllers (Task 8), `Account#needs_reauth`.
- Produces: visible flash messages on every page; the grid's account header columns show a "needs re-auth" marker so the user knows cached data may be stale.

- [ ] **Step 1: Write the failing spec**

`spec/requests/sync_feedback_spec.rb`:

```ruby
require "rails_helper"

RSpec.describe "Sync feedback" do
  it "shows a flash after triggering a sync" do
    account = create(:account, label: "Main")
    post sync_account_path(account)
    follow_redirect!
    expect(response.body).to include("Syncing Main")
  end

  it "marks needs-reauth accounts on the grid" do
    account = create(:account, label: "Main", needs_reauth: true)
    create(:account_game, account: account, game: create(:game))
    get root_path
    expect(response.body).to include("needs re-auth")
  end
end
```

- [ ] **Step 2: Run to verify it fails**

Run: `bundle exec rspec spec/requests/sync_feedback_spec.rb`
Expected: FAIL (flash not rendered / marker missing).

- [ ] **Step 3: Render flash in the layout**

In `app/views/layouts/application.html.erb`, just inside `<body>`:

```erb
<% flash.each do |type, message| %>
  <div class="p-3 text-center <%= type == "alert" ? "bg-red-100 text-red-700" : "bg-green-100 text-green-700" %>">
    <%= message %>
  </div>
<% end %>
```

- [ ] **Step 4: Add the needs-reauth marker to grid headers**

In `app/views/games/index.html.erb`, update the account header cell:

```erb
<th class="px-3">
  <%= account.label %>
  <% if account.needs_reauth %>
    <span class="block text-xs text-red-600">needs re-auth</span>
  <% end %>
</th>
```

- [ ] **Step 5: Run to verify it passes**

Run: `bundle exec rspec spec/requests/sync_feedback_spec.rb`
Expected: PASS (2 examples).

- [ ] **Step 6: Final full run**

Run: `bundle exec rspec`
Expected: all green.
Run: `bundle exec rubocop`
Expected: no offenses.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: surface sync flash and needs-reauth status in UI"
```

---

## Self-Review notes

- **Spec coverage:** hybrid auth (Tasks 2, 5), local SQLite/no-login (Task 1), two-tier sync (Tasks 6, 10), six-table model (Tasks 2–4), encrypted NPSSO (Task 2), needs-reauth flow (Tasks 7, 13), game grid with sort/filter/search (Task 9), drill-down (Task 11), checklist mode (Task 12), manual sync buttons (Task 8), RSpec+SimpleCov+WebMock/VCR (Task 1), RuboCop mirror (Task 1). The `trophy_points` field from the spec was dropped: `trophy_summary` provides `trophyLevel` + `progress` (% to next level) + earned counts, with no points value — stored as `trophy_level` + `level_progress`.
- **Deferred (YAGNI / out of scope per spec):** scheduled auto-sync, PSN user-search to resolve online IDs (gem has no endpoint — public accounts need the numeric `account_id` entered manually, Task 8 form).
- **Concurrency:** `PsnSession` mutates `ENV["PSN_NPSSO"]`; Task 7 constrains Solid Queue to a single worker thread so syncs never interleave.
