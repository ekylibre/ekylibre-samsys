# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Rails engine packaged as a gem (`ekylibre-samsys`) that plugs into the [Ekylibre](https://ekylibre.com) farm-management application. It synchronizes agricultural machine telemetry between Ekylibre and the [Samsys](https://samsys.fr) platform (GPS boxes / counters mounted on farm equipment), using the Samsys REST API documented at https://doc.samsys.io/.

The plugin is **not standalone**. It is mounted inside a host Ekylibre Rails app and depends on host-provided models and libraries that do not live in this repo: `Equipment`, `Sensor`, `CultivableZone`, `LandParcel`, `Crumb`, `Ride`, `RideSet`, `RideSetEquipment`, `ProductLink`, `ProductNatureVariant`, `CustomField`, `Integration`, `Preference`, `User`, `Entity`, plus the `ActionIntegration::Base` framework, `Ekylibre::View::Addon`, `ShapeCorrector`, and the core `Geo` geometry module (`lib/geo.rb`, formerly the `Charta` gem). Read the host app (`/home/djoulin/projects/ekylibre`) to understand any of them.

## Domain mapping (essential context)

Everything in this plugin exists to keep these objects in sync:

| Samsys                          | Ekylibre                               |
|---------------------------------|----------------------------------------|
| machine                         | `Equipment`                            |
| counter (GPS box)               | `Sensor` + its own `Equipment`         |
| machine activity                | `RideSet`                              |
| meta_work (work inside activity)| `Ride`                                 |
| work geolocation point          | `Crumb` (`hard_start`/`point`/`hard_stop`) |
| work break                      | `Crumb` with nature `pause`            |
| field                           | `CultivableZone`                       |

The join key is the host's polymorphic `provider` field: `provider: { vendor: 'samsys', name: '<kind>', data: { id: <samsys id> } }`, queried with the host scopes `of_provider_vendor('samsys')`, `of_provider_name(...)`, `of_provider_data(:id, value)`. The `name` values in use are `samsys_equipment`, `samsys_sensor`, `samsys_ride_set`, `samsys_ride`, `samsys_crumb`, `samsys_crumb_break`, plus `tag_ble` / `counter_associations` on `RideSetEquipment`.

In the other direction (Ekylibre → Samsys), Ekylibre's `uuid` is posted as the Samsys `provider` payload (`provider: { name: 'ekylibre', uuid: ... }` for machines, `provider: { Ekylibre: <uuid> }` for fields), and cultivable zones are matched back by geometry (`CultivableZone.shape_matching(shape, 0.02)`), not by id.

The vendor string is centralized as `Samsys::Handlers::VENDOR = 'samsys'` (`app/integrations/samsys/handlers.rb`). Each handler re-exposes it as a local `VENDOR` constant. Use it rather than the literal `'samsys'` when writing `provider:` fields or scoping.

## Architecture

Three layers under `app/`, each one calling only the layer below it:

1. **Integration — `app/integrations/samsys/samsys_integration.rb`.** The HTTP client, a subclass of `ActionIntegration::Base`. Declares credentials with `authenticate_with :check { parameter :email; parameter :password }`, lists callable endpoints with `calls :get_token, :fetch_all_machines, ...`, and defines one method per Samsys endpoint. Auth is a JWT obtained from `POST /auth` and cached in `integration.parameters['token']` (persisted via `update_columns(ciphered_parameters:, initialization_vectors:)` — the parameters hash is encrypted by the host). Every endpoint goes through the private `authenticated_request` wrapper, which yields the token, and **replays the request once after a `get_token` when Samsys answers 401** — the stored JWT is reused as long as it is not blank, so without that replay an expired token made every call fail until the integration was reconfigured by hand (issue #2). `get_token` and `check` are deliberately outside the wrapper: they *are* the authentication, and wrapping them would recurse.

When adding an endpoint, write it as `authenticated_request { |token| get_json(url, 'Authorization' => "JWT #{token}") { |r| r.success { ... } } }`. Two constraints: the block **must return the `ActionIntegration::Response`** (that object carries the `state`/`result` that the caller's `.execute { |c| c.success { ... } }` reads — return anything else and every call silently yields `nil`), and the token must come from the wrapper, never from a locally held `integration`. The host's `fetch` is `Integration.find_by(...)`, a **fresh AR object per call**, and `get_token` writes through its own instance, so a locally held record is stale the moment the token is refreshed — that is what `current_token`'s `reload` handles.

   Callers never use the return value directly — they use the host's `ActionIntegration` convention:
   ```ruby
   ::Samsys::SamsysIntegration.fetch_all_machines.execute do |c|
     c.success { |list| list }
   end
   ```

2. **Data — `app/integrations/samsys/data/*.rb`.** One thin read-model per endpoint. Each exposes `result`, memoizes into `@formated_data`, and whitelists the response keys through a private `desired_fields` list. Note the two shapes in use: `Clusters` and `UserInformation` are class-level (`class << self`, called as `::Samsys::Data::Clusters.result`), everything else is instance-level (`::Samsys::Data::Machines.new.result`).

**`result` must never return `nil`.** `execute` evaluates to `nil` on any non-success response (`Call#success` in the host only yields when the state is `:success`), so every class coalesces — `|| []` for the list endpoints (`Machines`, `Counters`, `MachineActivities`, `MetaWorks`, `Clusters`, `WorksGeolocations`), `|| {}` for the single-object ones (`UserInformation`, `MachineGeolocation`, `Machine#get_machine`). Keep that invariant when adding a class; a bare `call_api` is how issue #2 happened. `Fields` is the one exception — it returns either a Hash or an Array depending on the endpoint, so it cannot pick an empty value, and its two callers guard on `nil` themselves.

An empty result is not the same as a safe one: callers must still guard before dereferencing (`{}[:geometry]` is `nil`) and, for the two outgoing syncs, **abort rather than push incomplete data to Samsys** — `EquipmentsAtSamsys` and `CultivablesZonesAtSamsys` both bail out with a log when the cluster / user id cannot be read, instead of POSTing machines with a nil cluster or fields to `/users//fields`.

The class-level ones must **not** memoize: a `@formated_data` on the singleton class lives for the whole Ruby process and would leak across tenants in a Sidekiq worker. Memoize per sync run in the handler instead (see `samsys_current_cluster_id` / `samsys_current_user_id`).

3. **Handlers — `app/integrations/samsys/handlers/*.rb`.** The reconciliation logic. Every class follows a `bulk_find_or_create` / `find_existant_*` / `create_*` shape, keyed on the provider data.
   - `MachineCustomFields` — creates the `Marque` / `Modèle` `CustomField`s (`brand_name`, `mod_name`) that the rest of the sync writes to. Must run first.
   - `MachinesEquipments` — Samsys machine → Ekylibre `Equipment`. Picks the variant via the CSV transcode file, sets `work_number: "SAMSYS_<id>"`, writes `application_width` (from `tool_width`, in meters) and `ground_speed` (from `max_speed`, in km/h) as indicator readings, reads the last geolocation, and links the counter `Equipment` to the machine `Equipment` with a `ProductLink` of nature `sensor`.
   - `Sensors` — Samsys counter → `Sensor` (variant `geolocation_box`) + its `Equipment`, and updates `battery_level` from `v_bat`.
   - `RideSets` — the main entry point. Iterates machines, skips those with no activity in the window, and creates a `RideSet` per machine activity **only when the machine has no BLE tag** (`machine[:tag_ble][:id].nil?`) — tagged machines are recorded as `RideSetEquipment` on someone else's ride set instead. Also builds the `RideSetEquipment` rows (`main` for the driving machine, `additional` for the others) and computes `RideSet.shape` as a 1-meter buffer around the simplified crumb line. `delete_ride_sets_without_rides` prunes empty sets at the end of the job.
   - `Rides` / `Ride` — meta_work → `Ride`, plus the `Crumb` rows via `Crumbs`, plus `Ride.shape` (`Geo.make_line`, with the crumb duplicated when Samsys returns a single point). If the meta_work carries a `field`, the ride is attached to the matching `CultivableZone` by geometry.
   - `Crumbs` — geolocation points and breaks. First point becomes `hard_start`, last `hard_stop`, the rest `point`; breaks become `pause` crumbs carrying `duration`/`start_date`/`end_date` in `metadata`.
   - `EquipmentsAtSamsys` — outgoing. Posts Ekylibre equipment that has no `samsys` provider to Samsys, then stores the returned Samsys id back on the equipment.
   - `CultivablesZonesAtSamsys` — outgoing. Posts every `CultivableZone` whose geometry does not already match a Samsys field.

**Job — `app/jobs/samsys_fetch_update_create_job.rb`** orchestrates the whole sync in a fixed order (custom fields → machines in → equipments out → cultivable zones out → sensors → ride sets → prune). It sets and clears the `samsys_fetch_job_running` boolean `Preference` as a UI lock, counts created `RideSet`s, and notifies the triggering user (`correct_samsys_fetch_params` / `failed_samsys_fetch_params`). The other two jobs are `SamsysDeleteEquipmentJob` (deletes a machine at Samsys) and `SamsysDeleteSelectedRideSetsJob` (destroys the ride sets selected in the backend list).

**Engine wiring — `lib/ekylibre-samsys/engine.rb`** hooks four things into the host: the `integrations/samsys.png` asset, the i18n load path, the view path for `restfully_manageable`, the `backend/ride_sets/_sync_samsys_toolbar` partial injected at `extensions_content_top` of `backend/ride_sets#index`, and the integration lifecycle — `on_check_success` fires a **365-day** backfill once after credentials are validated, `run every: :day` runs a **1-day** sync (only if an `Integration` with `nature: 'samsys'` exists).

Manual trigger: toolbar button → `GET /samsys/samsys_synchronization/synchronize` → `Samsys::SamsysSynchronizationsController#synchronize` → `SamsysFetchUpdateCreateJob.perform_later` over the **last 48h** → redirect to `/backend/ride_sets`. The button is disabled while `samsys_fetch_job_running` is true; completion is pushed over ActionCable (`main_<user.email>`, event `update_job_over`).

## Machine-type transcoding (CSV)

Two CSVs in `app/integrations/samsys/handlers/` drive the variant ⇄ machine-type mapping. They are many-to-many, and the direction you read depends on which flag column is set — this is easy to get wrong:

- `ekylibre_variant_samsys_machine_types.csv` — columns `variant_reference_name, samsys_machine_type, default_samsys_machine_type, default_variant`.
  - Ekylibre → Samsys (`EquipmentsAtSamsys`) keeps rows where **column 2** (`default_samsys_machine_type`) is `'1'`.
  - Samsys → Ekylibre (`MachinesEquipments#variant_to_find`) keeps rows where **column 3** (`default_variant`) is `'1'`, and falls back to `:tractor`.
- `ekylibre_product_nature_to_samsys_machine_types.csv` — `product_nature_reference_name, samsys_machine_type`, used by `EquipmentsAtSamsys` when the equipment's variant has no `reference_name`.

## Development

There is no build step and no standalone way to run this code — it needs a host Ekylibre app. The plugin is declared in the host's `Gemfile.local`:

```ruby
gem 'ekylibre-samsys', path: '/ekylibre-plugins/ekylibre-samsys'   # or git:, branch: 'master'
```

Everything below runs **from the host app**, inside its dev container (`docker compose -f docker/dev/docker-compose.yml exec app bash`):

```bash
# All plugin tests (rake tasks defined in lib/tasks/ekylibre_samsys.rake)
bundle exec rake test:ekylibre_samsys:all

# One test directory (task per test/ subdir: integrations, jobs, ...)
bundle exec rake test:ekylibre_samsys:integrations
bundle exec rake test:ekylibre_samsys:jobs

# Single file / single test
bundle exec ruby -Itest /ekylibre-plugins/ekylibre-samsys/test/jobs/samsys_fetch_update_create_job_test.rb
bundle exec ruby -Itest <file> -n test_get_counters
```

Lint (from this repo, RuboCop 1.11, config inherited from the shared Ekylibre ruleset over HTTP):

```bash
bundle exec rubocop
```

Version is hand-bumped in `lib/ekylibre-samsys/version.rb`; `Gemfile.lock` records it too, so update both together.

### Tests

Minitest, running against the host's `Ekylibre::Testing::ApplicationTestCase::WithFixtures`. HTTP is replayed with **VCR + WebMock**; cassettes live in `test/cassettes/`. Each test file does `require 'test_helper'` (host) **then** `require_relative '../test_helper'` (this repo's, which configures VCR) — keep both.

Credentials come from a **`.env` file at the repo root** (gitignored, loaded by `Dotenv` in `test/test_helper.rb`): `SAMSYS_TEST_EMAIL` and `SAMSYS_TEST_PASSWORD`. They are scrubbed from cassettes as `Hello` / `World`. Set `DISABLE_VCR` to hit the real API. Without a `.env` the setup blocks create an `Integration` with nil credentials and the cassettes will not match.

The job test asserts exact values (areas, durations, crumb counts, ride numbers) against a fixed 2022-07-06 window on a specific Samsys demo account — it breaks if the cassettes are re-recorded.

## Conventions worth preserving

- Dash-prefixed lib paths (`lib/ekylibre-samsys/...`); the gem is loaded expecting that layout.
- Data classes whitelist API fields through `desired_fields` rather than passing raw payloads around — add keys there when you need a new field downstream.
- `# frozen_string_literal: true` on `app/integrations/**` and the services; the jobs and controller predate it.
- Private methods in this codebase are indented one extra level under `private` (an Ekylibre house style enforced by the shared RuboCop config).
- Locales are split `config/locales/{fra,eng}/action.yml`; user-facing strings are looked up with the host's `.tl` helper (`:some_key.tl`).
