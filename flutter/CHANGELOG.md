# Changelog

All notable changes to the TrackCore Flutter/Dart SDK core.

This package follows [semantic versioning](https://semver.org). While the major
version is `0`, the public surface may change in a minor release; from `1.0.0`
it will not without a major bump (SDK-C11).

## [Unreleased]

Nothing yet.

## [0.1.0] — 2026-10-27

First cut of the core (T-110). No native sub-packages: barcode camera (T-113),
voice→text (T-114) and health (T-118) are separate packages and separate tasks.

### Added

- `TrackCoreClient.publishable` and `TrackCoreClient.serverSideSecret`, the only
  two ways to build a client.
- `client.foods.search`, `.get` and `.batch`; `client.capabilities.list()`;
  `client.health()` — everything the API serves today. Method and type names
  match the other SDKs' (SDK-C9).
- `TcDecimal` and `TcJson`: an exact decimal type and a JSON reader that never
  routes a number through a `double`. `138.000` round-trips byte for byte.
- `TrackCoreErrorCode`: all 37 contract rows with status, category and
  `retry_after_seconds` policy, plus `unknown` for version skew.
- Typed exceptions: `TrackCoreApiException`, `TrackCoreValidationException`,
  `TrackCoreTransportException`, `TrackCoreProtocolException`,
  `TrackCoreConfigurationException`.
- `TrackCoreRetryPolicy`: bounded exponential backoff with full jitter, a total
  deadline, `Retry-After` support and a separate attempt cap for `502`.
- `ETag` / `If-None-Match` revalidation with a bounded in-memory LRU cache.
- `TrackCoreHttpAdapter`, so any HTTP client can be plugged in. Defaults to
  `dart:io` on native and `fetch` on web.
- A runnable example that works with no server, and a one-screen Flutter app.

### Decisions worth knowing

- **No runtime dependencies**, and not a Flutter package (pure Dart). SDK-F1:
  this package cannot force a `dependency_overrides` entry because it constrains
  nothing.
- **`package:decimal` was evaluated and not used.** It normalises, so
  `Decimal.parse('138.000').toString()` is `'138'` — the scale the spec requires
  to be preserved is lost. See the README, "The decimal decision".
- **No arithmetic on nutrition.** No operators on `TcDecimal`, no scaling method
  anywhere, and `NutritionDocument` is an opaque ordered map. DM-N9/DM-N10:
  `grounds` lost 12 of 19 nutrients scaling a portion field by field.
- **No offline support** (decided 2026-10-23). Revalidation is the only caching.
- **`502` is retried at most once.** A malformed-parameter 502 and a provider
  outage are indistinguishable from the client and the first cannot succeed on
  retry.
- **`503 capability_maintenance` and `500 internal_error` are not retried.**

### Reconciled against `contracts/openapi.yaml` (2026-10-27)

The spec landed after these models were written. Checked against it, and
aligned where they differed — the same six divergences the JS SDK found:

- `Serving.base_quantity` is **not** nullable. A serving without it is now a
  `TrackCoreProtocolException`, not a defaulted zero.
- `Provenance.confidence` is **absent, not null**, when there is none (DM-P4).
- `Serving.metric_unit`, `Provenance.source`, `EnergyReconciliation.reason` /
  `basis` / `energy_source`, `Capability.availability` / `cost_class`,
  `CapabilityCatalogue.environment`, `NutrientValue.unit` and
  `NutrientValue.basis` are **closed enums**, not free strings. Each carries an
  `unknown` member so a value added server-side widens a `switch` rather than
  crashing a parse.
- Types renamed to the spec's schema names: `SearchResults`,
  `BatchReadResult`, `ProbeOk`.
- `foods.getMany` renamed to `foods.batch`, and `capabilities()` to
  `capabilities.list()`, matching the other SDKs (SDK-C9).

`test/spec_conformance_test.dart` now holds all of it in place.

### Known gaps

- Device shipping is blocked on **OQ-10** (T-127): the only credential this SDK
  can send from a client is a publishable key.
- Models under `lib/src/models/` are **placeholders**, to be regenerated from
  `contracts/openapi.yaml` by T-107.
- The nutrient catalogue is not frozen (**OQ-8**, T-128); every row in the spec
  is status `candidate`.
- `/v1/capabilities` has no captured fixture: it is served by the gateway, which
  needs a database. The model was written from the spec and the Go struct.
