# Changelog

All notable changes to the TrackCore Flutter/Dart SDK core.

This package follows [semantic versioning](https://semver.org). While the major
version is `0`, the public surface may change in a minor release; from `1.0.0`
it will not without a major bump (SDK-C11).

## [0.18.0] - 2027-01-01

### Added

- `diary.clearRecents()` empties the end user's recents list, for a "Clear
  all" button. Diary entries, favourites and the end user's own foods are
  left as they are. A food logged afterwards is back on the list.
  `recentsRemoved` is how many foods were on it, and is 0 when the list was
  already empty.

## [0.17.0] - 2026-12-28

### Added

- A photo for a food the end user made, stored by TrackCore. Pass the bytes
  of the photo file as `image` to `ownFoods.createCustom`,
  `ownFoods.updateCustom`, `ownFoods.createRecipe` or `ownFoods.updateRecipe`,
  or call `ownFoods.uploadImage(foodId, bytes)`. No storage of your own is
  needed. JPEG, PNG, WebP, GIF, BMP or TIFF up to 10 MB
  (`TrackCoreOwnFoodApi.maxImageBytes`); the server resizes it. A HEIC or
  AVIF file is refused with reason `food_image_format_unsupported`.
- `Food.imageSmallUrl` and `OwnFoodSearchResult.imageUrl` /
  `imageSmallUrl`. A stored photo comes back as two public JPEG links:
  `imageUrl`, long side at most 1024 px, and `imageSmallUrl`, at most 512 px,
  to show first or in a list. `imageSmallUrl` is `null` for a photo you host
  and on every catalogue food.
- `ownFoods.removeImage(foodId)` takes the photo off a custom food or a
  recipe.
- A recipe carries a photo. `createRecipe` and `updateRecipe` take `image` or
  `imageUrl`, and `updateRecipe` takes `removeImage`.

### Fixed

- `foods.get` of one of the end user's own foods, called within 15 minutes of
  an earlier read, returned the food from before an edit. After a photo
  change that was a link to a photo that had been deleted. `updateCustom`,
  `updateRecipe`, `uploadImage`, `removeImage` and `deleteCustom` now drop the
  cached copy, so the next read is the food as it now is.

### Changed

- `createCustom` and `createRecipe` with an `image` make two requests: the
  food is created, then the photo is sent. If the photo cannot be stored the
  food is removed again and the error is thrown.
- `imageUrl` on a recipe is no longer refused with `recipe_not_editable`.
  A recipe's servings and default serving still are.

## [0.16.0] - 2026-12-21

### Added

- A note with a meal or fridge photo. `image.food`, `image.fridge`,
  `image.foodPhotos` and `image.fridgePhotos` take an optional `description`:
  the user's own words about the photo, such as "turkey burger, about 150 g
  of fries, cooked in butter". It is a hint. Recognition decides what is in
  the photo first and uses the note where it fits: to name a food more
  exactly, to add what a photo cannot show, or to set an amount. Only the
  first `TrackCoreImageApi.maxDescriptionChars` (500) characters are used; a
  longer note is cut, never refused. With several photos the note goes with
  each one.

### Changed

- Food Scan and FridgeAI are recognised by TrackCore's own food scanner. The
  calls and the shape of their results are the same. `confidence` on an item
  is now a number, `label` is what the photo showed, and a food the catalog
  does not have is left out. `region` and `language` are still accepted and
  no longer change the result.

## [0.15.0] - 2026-12-21

### Added

- Which features are on and off for the app. `TrackCore.instance.features.list()`
  reads every feature TrackCore sells with `enabled` and, when it is off, the
  `reason`: the customer does not hold it, the app's creator switched it off
  in the TrackCore dashboard, or it needs a Data Processing Agreement.
  `FeatureList.isOn(code)` answers for one feature. New models `FeatureList`
  and `Feature`, new enum `FeatureOffReason`, new `TrackCoreFeaturesApi`.

## [0.14.0] - 2026-12-21

### Added

- A meal's health score. Every `DiaryMeal` of `diary.meals` carries
  `healthScore`: a `score` from 1 to 10, the `positives` and `negatives` that
  moved it, `complete`, and the `version` of the table it was worked out with.
  The server works it out from the meal's nutrients per 100 kcal. `score` is
  null when there is not enough to go on. New model `HealthScore`.

### Changed

- Documentation only. The creator of an app can now write their own formulas
  for BMR, a plan's macros, the energy check on a food and the meal health
  score, in the TrackCore dashboard. The server applies them; nothing changes
  in the app. The comments on `formulaVersion`, `planVersion`,
  `toleranceVersion` and `HealthScore.version` name the values that say an
  app's own formulas were used: `custom_bmr_r<n>`, `custom_plan_r<n>`,
  `custom_r<n>` and `hs-custom-r<n>`.

## [0.13.0] - 2026-12-10

### Added

- Workouts and sleep on `healthData`. `HealthRecordInput.workout(...)` sends a
  workout with its activity, energy and distance; `HealthRecordInput.sleep(...)`
  sends a sleep with its stages. Neither takes a value: the server works out
  the minutes. New models `HealthWorkout`, `HealthSleep` and `HealthSleepStage`.
- `HealthRecord` carries `workout` and `sleep` when the record is one.
- The optional package `trackcore_health` (folder `flutter_health/`) syncs
  Apple Health and Health Connect through `TrackCore.instance.healthKit` and
  `TrackCore.instance.healthConnect`. This package does not depend on it.

### Changed

- `HealthRecordInput.value` is nullable: null on a workout or a sleep. The
  default constructor still requires it.

## [0.12.2] - 2026-12-09

### Changed

- `health.upload`: the notes say `timezone` is required unless every record
  carries its own. The server answers `400 timezone_required` when neither is
  given; it used to answer 200 with every record rejected.
- The README says a Flutter web build cannot reach the API today: the server
  sends no CORS headers, so a browser blocks the call.

No change to the public surface. New `reason` values from the server arrive as
plain strings, as before.

## [0.12.1] - 2026-12-08

### Fixed

- The default API root is `https://api.trackcore.app`. `defaultTrackCoreBaseUrl`
  named a hostname that was never brought up, so a client built without
  `baseUrl` could not connect. A client that passes `baseUrl` is unaffected.

### Changed

- The package moved to `https://github.com/TrackCore-S93/trackcore-sdks`, under
  `flutter/`. Point the `git:` dependency's `url` there; the `path` is the same.

## [0.12.0] - 2026-12-08

### Added

- A recipe's ingredients are returned. `Food.ingredients` is a list of
  `RecipeIngredientLine` on every read of a recipe and on the recipe
  `ownFoods.createRecipe` returns: each line's `foodId`, `servingId`,
  `quantity`, `note` and `name`, in the order they were given. It was always
  `null` before, so a saved meal could not show what it was made of. It is
  still `null` on a food that is not a recipe.
- `ownFoods.updateRecipe(foodId, name: ..., brand: ...)` renames a recipe in
  place. The recipe keeps its id, its ingredients and its nutrition, so a
  saved meal is renamed with one call and not by creating a new recipe and
  deleting the old one.
- `foods.autocomplete(text, limit: ...)` returns the list a search box shows
  while the user types: `AutocompleteResults` holding `FoodSuggestion`s, each
  an `id`, a `name` and a `brand`. The id opens the food with `foods.get`.
- `nlp.search` and `nlp.fromSpeech` take `locale` (for example `en-GB`), so
  food words and a spoken pint are read the way the user's country uses them.
- `diary.log`, `diary.copyMeal`, `diary.copyDay` and `healthData.log` take an
  optional `idempotencyKey`, sent as the `Idempotency-Key` header. The app
  makes the key up and the SDK never does. The same key sent again returns
  the first answer and writes nothing twice.
- `HealthRejection.code` can be `outside_window`: a record whose start is in
  a month the server keeps no records for.

### Changed

- `diary.reorder` may name some of a meal's entries. The ones named come
  first and the rest follow in the order they had. It used to need every
  entry.
- `Food.ingredients` is `List<RecipeIngredientLine>?` where it was
  `List<Map<String, Object?>>?`. The old type never held anything: the API
  returned `null` for every food.
- `ownFoods.updateCustom` with a recipe's id now renames it (`name`, `brand`)
  where it was refused outright. `servings`, `defaultServingId` and `imageUrl`
  are still refused for a recipe, as `400 recipe_not_editable`.
- The doc comments say the rules the server now holds. A voice item can come
  back with the status `no_amount`: an amount of zero or less, with no serving
  chosen and nothing to log. A logged quantity is at most 10000, a day is
  from 1900-01-01 to one year from today, a calorie goal is at most 100000,
  an age for `nutrition.calculate` is 13 to 130, and `defaultServingId` is
  not sent when a food is created.

## [0.11.0] - 2026-11-25

### Added

- `Food.packageQuantity`, `Food.packageUnit` and `Food.servingsPerContainer`:
  the size of the whole package, for a "Full pack" choice on a scanned
  product. `packageQuantity` is the net contents in `packageUnit` (`g` or
  `ml`), read from what the source prints on the pack; `servingsPerContainer`
  is how many of the default serving that is. To log the whole package, take
  the measurement whose label is `packageUnit` and call
  `consumedQuantityFor(food.packageQuantity!)`. All three are `null` wherever
  the size is not known for certain, which includes every product FatSecret
  resolved and every food the end user made.

### Changed

- No code change, a change in what the API returns. A portion the provider
  sends as an amount now keeps the amount, written the way the provider wrote
  it: a serving that came through as `bar` at 30 g is `1/3 bar (30 g)`, and
  its measurement label is `1/3 bar` where it was `0.3333333333333333 bar`.
  `Serving.description` and `Serving.householdUnit` change on such servings;
  serving ids do not.

## [0.10.0] - 2026-11-24

### Added

- `nlp.fromSpeech(..., context: ...)` and `nlp.search(..., context: ...)`:
  let the user add to a meal or change it by speaking again ("and a banana",
  "make that two eggs", "remove the chicken breast"). `context` is what they
  have said so far, which is the previous result's `text`. Only the new
  recording is transcribed, and `items` is the whole meal after the change:
  "2 eggs", then "add 1 chicken breast", then "remove 1 egg" is one egg and
  one chicken breast. Nothing is kept on the server between calls, so pass
  `context` every time. It may be at most 1000 characters; a longer one is
  refused with reason `context_too_long`.
- `transcript` on the NLP result: what the call heard or was sent, on its
  own. `text` is everything that was resolved, so on a follow-up it is the
  context with the new sentence after it. The two are equal on a first
  sentence. Against a server from before this release the SDK fills
  `transcript` from `text`.

## [0.9.0] - 2026-11-23

### Added

- `diary.listOwnFoods({limit, cursor, type})`: every food the end user made,
  custom foods and recipes together, newest first, with no search term. Each
  one is a whole `Food`, servings and measurements included, so a "My foods"
  row needs no second read. Returns an `OwnFoodPage`; pass its `nextCursor`
  back as `cursor` for the next page. It is `null` on the last page.
- `ownFoods.updateCustom(foodId, ...)`: change a custom food after it was
  saved. Only what is passed changes. `removeBrand` and `removeImage` remove
  a brand or a photo. `servings` is the whole list: a `CustomServing` with the
  `servingId` it already has keeps that id, one without is new, and one left
  out is removed. Entries already in the diary keep the numbers they were
  logged with. A recipe cannot be edited this way.
- `Food.imageUrl` and `createCustom(imageUrl: ...)`: an `https` link to a
  photo of a custom food, hosted by you. TrackCore keeps the link and returns
  it with the food. It stores no image.
- `CustomServing.servingId`, read by `updateCustom` only.

### Changed

- `foods.batch` now finds an end user's own foods. With an end user set, an
  id that is one of their custom foods or recipes comes back in `found`
  beside the catalogue's. It used to come back in `missing`. A server change,
  with no change to this SDK's API.

## [0.8.0] - 2026-11-23

### Added

- `Food.measurements`: the serving list as an app shows it. One
  `Measurement` per unit, in display order: grams, millilitres where the
  provider states a volume, ounces, then the food's own portions. Each has a
  short `label`, the rest of the provider's wording in `detail`, a `kind`
  (`MeasurementKind.weight`, `volume` or `portion`), what one unit weighs or
  holds, a `defaultAmount` to open on, and the nutrition for one unit.
  `Food.servings` is unchanged and still complete.
- `Measurement.consumedQuantityFor(amount)`: the `consumedQuantity` that logs
  an amount of a measurement, in exact decimal arithmetic, rounded to the four
  decimals the diary stores. Use it rather than sending the amount. The factor
  behind it is 1 on most entries and not on all: a `100 g` serving the
  provider counts as one logs a gram as 0.01.

### Changed

- A volume the provider weighed is now described by the volume. Orange
  juice's `100 ml` serving used to arrive as `105.162 g`; it arrives as
  `100 ml`, with the same id, weight and nutrition. A server change, with no
  change in this package.

## [0.7.0] - 2026-11-17

### Added

- `image.foodPhotos(photos)` and `image.fridgePhotos(photos)` scan several
  photos as one meal or one fridge and return a `PhotosRecognition`: every
  photo's foods in `items`, in photo order, and one `PhotoScan` per photo.
  The API takes one photo per request, so each photo is its own request and
  its own metered scan. A photo that fails is reported and the rest are
  kept; the call throws only when every photo failed. Up to ten photos,
  `concurrency` 1 to 4, default 2.

### Changed

- A meal or fridge photo may now be up to 10 MiB. The server resizes one
  over about 750 KB before recognition, so a camera file can be sent as it
  is. No change in this package; the 413 it used to get is gone.

## [0.6.0] - 2026-11-16

### Added

- `nutrition.plan(timezone: …)` returns a typed `NutritionPlan`: the end
  user's daily energy and macros worked out by the server from their profile,
  with `ready` and `missing` when the profile is incomplete, and `targets`,
  `planVersion` and `inputs` to pass to `diary.setGoal`.
- `nutrition.calculate(goal: …)` returns the same targets from numbers you
  pass. `goal` is now a closed list: `maintain`, `lose`, `recomposition`,
  `gain`.
- `diary.setGoal(inputs: …)`.
- `recomposition` as a profile `goalKind`.

### Fixed

- `ProfileOnboarding`, `OwnFoodSearchResult` and `OwnFoodSearchResults` are
  exported from the package; they could be read but not named.

- `profile.set(currentWeightKg: …, timezone: …)`: the weight the end user
  typed, kept on the profile so an onboarding flow can save it without the
  health entitlement. `Profile.currentWeightKg` reports the newer of it and
  the latest `body_mass` health record. `Profile.onboarding.missing` can now
  name `current_weight_kg`.

## [0.5.0] - 2026-11-14

### Changed

- `diary.searchOwnFoods` returns `OwnFoodSearchResults` and `diary.addFavourite`
  returns the `DiaryCard` it created, instead of an untyped map and nothing.

### Added

- `profile.set(onboardingCompleted: …)` and `Profile.onboarding`: the
  onboarding checker. `completed`, `completedAt`, and `missing`, the profile
  attributes the flow asks for that are still null.

- `TrackCoreApiException.domain` and `.reason`: the feature an error belongs
  to (`diary`, `foods`, `nlp`, …) and the exact rule it broke, as the stable
  slugs the contract's `x-trackcore-error-reasons` lists. `message` is then
  the reason's own sentence. Both are kept out of `fields`, which holds the
  code-specific extras only. `toString()` shows `domain/code#reason`.

## [0.4.0] - 2026-11-13

### Added

- `diary.log(cookingMethod: …)` and `diary.editPortion(cookingMethod: …,
  clearCookingMethod: …)`: how the food was cooked, one of `air_fried`,
  `boiled`, `deep_fried`, `grilled`, `mixed`, `not_sure`. `LoggedFood` and
  `DiaryEntry` carry it as `cookingMethod`, null when the app did not ask.
- `nlp.search(text, cookingMethod: …)` and `nlp.fromSpeech(…, cookingMethod:
  …)`: steers every item's catalogue search towards the cooked form; the
  result map carries `cooking_method`.

## [0.3.1] - 2026-11-12

### Added

- `diary.setGoal(calories: …)` and `DiaryGoal.calories`: the day's calorie
  target by its own name, a shorthand for `targets['energy']`.

## [0.3.0] - 2026-11-12

### Added

- `TrackCore.instance`, the app-wide singleton: `configure(apiKey:, baseUrl:)`
  once at start, `initialize(uid)` on sign-in, then `TrackCore.instance.diary`,
  `.profile`, `.healthData` and the rest from anywhere, and `signOut()`.
  With a publishable key `initialize` mints the session itself and renews it
  when the server answers `session_expired`, so the app never handles a
  token. `TrackCoreClient.transport.onSessionExpired` is the hook it uses;
  `TrackCoreClient.transport` and `.keyKind` are now public.

## [0.2.2] - 2026-11-12

### Changed

- `diary.log` no longer takes `externalId`. The end user is the one set on the
  client with `setUser` or `setSession`; asking for it again on every log was
  redundant, and a mismatch was a `400`.

- `diary.setGoal` is a patch. `timezone` is the only required parameter;
  `targets`, `waterMl` and `steps` each change only what they name and the
  rest is carried forward, so the water goal or the step goal can be set on
  its own. `clearWaterMl` and `clearSteps` remove a counter.

## [0.2.1] - 2026-11-11

### Changed

- The time of a log is optional everywhere. `diary.log` and `diary.createMeal`
  no longer require `eatenAt` and `localDate`: omitted, the server stamps now
  and derives the day in `timezone`. `HealthRecordInput.startAt` is optional
  the same way. Pass a time to log something that happened earlier.

## [0.2.0] - 2026-11-11

### Added

- `client.profile.get()` and `client.profile.set(...)` — the end user's
  nutrition profile: sex, date of birth, height, activity level, goal
  direction and target weight. `set` is a patch: a parameter not passed keeps
  the stored value, `null` clears it. `Profile.age` is worked out by the
  server and `Profile.currentWeightKg` is the newest `body_mass` health
  record.
- `client.healthData.log(...)`, `.records(...)`, `.daily(...)` and
  `.delete(...)` — weight, water, steps and the other health values,
  encrypted at rest on the server. Needs the `health.sync` entitlement and a
  Data Processing Agreement on file (`403 dpa_required` otherwise). A manual
  entry is a batch of one `HealthRecordInput`. The liveness probe keeps its
  name, `client.health()`.
- `diary.setGoal` takes `waterMl` and `steps`; `DiaryGoal` carries them.
- `DailyNutrition.water`, `.steps` (`DayCounter`: recorded, target,
  remaining) and `.weightKg` (`DayWeight`), the day's health records beside
  its nutrients.

## [Unreleased]

### Added

- `client.setUser(externalId)`, `client.clearUser()` and `client.externalId`
  (T-047). Your own user id — a Firebase UID, a row id, an email — is sent as
  `X-External-Id` on **every** subsequent request, and the gateway creates and
  keys its `app_user` against it on first use (D-012, DM-T3). There is no
  "create user" call and no TrackCore user id to store. `setUser` is a local
  assignment: no network call, nothing to await. The same three members, with
  the same semantics, are in the JavaScript and React Native SDKs (SDK-C9).
- `TrackCoreExternalId`, the `external_id` rules as a reusable check, so a
  sign-in form can validate a field without building a client, plus the four
  refusal slugs as constants.
- `TrackCoreValidationException.reason`, an optional stable slug naming *which*
  rule a parameter broke when several rules share one `code`. Every existing
  validation is unchanged and leaves it `null`.

### Decisions worth knowing

- **The header is added in the transport, not per API method.** Both request
  paths — the `GET` one with its revalidation and retries, and the body
  carrying `POST` one — build their headers from one place, so a method added
  later cannot forget to attribute its call.
- **With no user set the header is absent, not blank.** Absent and blank are
  indistinguishable to the gateway — it reads both as the same empty value,
  both mean "provision nobody", and neither is an error. The header is omitted
  rather than emptied because that says "nobody" unambiguously at the wire, and
  it is the form that stays correct if the blank case is ever tightened.
- **`TrackCoreExternalId.headerName` is `X-External-Id`**, character for
  character the constant the JavaScript and React Native SDKs export
  (SDK-C9). The wire key is that name lower-cased, because
  `TrackCoreRawRequest.headers` keys are lower-case by this SDK's contract;
  the transport derives it from the constant rather than retyping it, so the
  public name and the emitted header cannot drift apart.
- **A padded id is refused, not trimmed.** `" alice"` and `"alice"` are two
  different rows to a `unique (customer_id, external_id)` index, so trimming on
  the caller's behalf would move an end user's whole history the day the stray
  space stops being typed. This mirrors the gateway's own `validExternalID`.
- **Length is counted in runes**, as the server counts code points.
  `String.length` would read a 128-emoji id as 256 and refuse what the server
  would have accepted.
- **Printable ASCII only (`U+0020`–`U+007E`), which is stricter than the
  gateway.** Dart writes header values as Latin-1: a rune above `0xFF` throws
  inside the HTTP client, and `0x80`–`0xFF` reaches the server as different
  bytes than the UTF-8 the caller meant, provisioning a *different* `app_user`
  under a corrupted id. Refusing loudly at `setUser` beats corrupting quietly
  in the database. Percent-encoding the header, with a matching decode on the
  gateway, is the durable fix and is a contract change.
- **All four refusals keep `code: invalid_request` and field `external_id`** —
  the one row the gateway would answer with, so the SDK's exception agrees
  with the server's envelope for the same input — and are told apart by
  `reason`: `external_id_untrimmed`, `external_id_empty`,
  `external_id_too_long`, `external_id_not_ascii`. The slugs are shared
  verbatim with the JavaScript and React Native SDKs (SDK-C9). A `reason` is
  not a contract error code and never maps onto one: these refusals never
  reach the gateway, so the closed 37-row enumeration has no claim on them.
  **Branch on `reason`, never on `message`** — message text is the thing most
  likely to be reworded.
- JavaScript has a fifth reason, `external_id_not_a_string`, for an untyped
  caller passing a number. Dart has four: `setUser(String)` makes that case
  unreachable at compile time, so its absence is parity and not a gap.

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
