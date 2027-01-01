# TrackCore Flutter / Dart SDK — core

**T-110.** Typed, null-safe access to the TrackCore nutrition API, with exact
decimal nutrient values and the closed 37-code error enumeration.

```dart
final client = TrackCoreClient.publishable(publishableKey: 'tc_pk_live_…');

try {
  final page = await client.foods.search('apple', pageSize: 10);
  final food = await client.foods.get(page.results.first.foodId);
  final serving = food.defaultServing!;

  print(serving.nutrition['energy']?.value);        // 72
  print(serving.metricAmount);                      // 138.000 — exactly
  print(serving.nutrition['vitamin_d']);            // null, which is not 0
} on TrackCoreApiException catch (error) {
  switch (error.code) {
    case TrackCoreErrorCode.foodGone:              // prune it from your cache
    case TrackCoreErrorCode.capabilityMaintenance: // show a banner
    default:                                       // error.message, error.requestId
  }
} finally {
  client.close();
}
```

A runnable walkthrough is in [`example/trackcore_example.dart`](example/trackcore_example.dart)
— it replays captured responses, so `dart run example/trackcore_example.dart`
works with no server, no key and no network. A one-screen Flutter app is in
[`example/flutter_app/`](example/flutter_app/).

---

## Installation

The package is consumed from its git repository:

```yaml
dependencies:
  trackcore:
    git:
      url: https://github.com/TrackCore-S93/trackcore-sdks.git
      path: flutter
```

Pin a release with `ref: v0.1.0` (a tag or commit). The optional device
packages live in the same repository under `flutter_scanner` (barcode camera)
and `flutter_label` (label photo); use the same `git:` block with that `path`,
and the same `ref` on every TrackCore entry so they resolve to one core.

---

## Status

Core only. The native sub-packages are separate tasks and separate packages:
barcode camera (T-113), voice→text (T-114), health (T-118). Keeping them out
means an app that only searches foods inherits no camera, microphone or health
permission (SDK-F3, SDK-X4).

The surface this SDK covers is everything the API serves today:

| Method | Endpoint |
|---|---|
| `client.foods.search(…)` | `GET /v1/foods/search` |
| `client.foods.autocomplete(text, limit: 8)` | `GET /v1/foods/autocomplete` (typeahead; open a row with `foods.get(suggestion.id)`) |
| `client.foods.get(id)` | `GET /v1/foods/{food_id}` (with `If-None-Match` → `304`) |
| `client.foods.batch(ids)` | `GET /v1/foods?ids=…` |
| `client.capabilities.list()` | `GET /v1/capabilities` |
| `client.health()` | `GET /healthz` |

`client.setUser(externalId)`, `client.clearUser()` and `client.externalId`
attach one of your end users to every call this client makes. They are local
and call nothing themselves — see
[Identifying your end users](#identifying-your-end-users).

Barcode, NLP, vision, ingredients and the diary have no endpoint yet. They are
absent from this SDK rather than present and throwing — a developer should learn
a gap from autocomplete, not from a runtime error (D-004, D-015).

**Device shipping is blocked on OQ-10** (T-127). Until the device credential
model is answered, the only credential this SDK can send is a publishable key.

---

## The decimal decision

Every nutrient value arrives as a **JSON number**. That is the product: the
upstream provider sends `"calories": "72"` and TrackCore returns `72`.
`contracts/openapi.yaml` types these as `number` + `format: decimal` +
`x-trackcore-decimal: true`, and specifies that *the provider's own scale is
preserved* — `138.000` comes back as `138.000`, not `138`.

Dart has no built-in decimal, and `double` is IEEE-754. Three things break if a
nutrient becomes one:

```dart
jsonDecode('{"v":138.000}')['v']   // 138.0        — the scale is gone
jsonDecode('{"v":0.039}')['v']     // 0.039000000000000000832667…
0.1 + 0.2                          // 0.30000000000000004
```

The third compounds across a day's logging, which is exactly the drift the
backend was built to remove.

### What this SDK does

A purpose-built **`TcDecimal`**, with its own JSON reader (`TcJson`). Two things
it holds:

* the **literal token** the server sent, so `toString()` returns `138.000` and a
  decoded response re-encodes byte for byte;
* an exact `(BigInt unscaled, int scale)` pair, so comparison and ordering never
  touch a `double`.

`toDoubleLossy()` is the only way out to a `double`, and is named so the loss is
visible in review.

### Why not `package:decimal`

`contracts/README.md` recommends it for Dart. It is a good package and it was
the obvious first choice, but it loses the half of the contract the spec is most
explicit about:

```dart
Decimal.parse('138.000').toString()   // '138'  — measured, decimal 3.2.6
Decimal.parse('138.000').scale        // 0
```

`Decimal` is backed by a `Rational`, which normalises. The *value* is exact —
`DM-N1` is satisfied — but the **scale is not preserved**, so a response cannot
round-trip, an ETag computed over a re-serialised body will not match, and
`138.000 g` is displayed as `138 g` even though the provider said three decimal
places.

Two smaller reasons, both measured:

* **It is five transitive packages**: `intl`, `rational`, `clock`, `meta`,
  `path`. `flutter_localizations` from the Flutter SDK pins `intl: 0.20.2`
  **exactly**, and `decimal` asks for `>=0.19.0 <0.21.0`. They resolve together
  today — verified against Flutter 3.38.8 — but the two constraints move
  independently, and the day they stop overlapping every customer using
  localisation needs a `dependency_overrides` entry. SDK-F1 exists because
  `grounds` is already in that position over `http`.
* **It has arithmetic operators.** See the next section: this SDK offers none on
  purpose, and a decimal type with `*` on it is the tool that caused the bug.

### The trade-off, stated plainly

`TcDecimal` is roughly 180 lines this team maintains instead of a package
somebody else maintains, and it has **no arithmetic** — no `+`, no `*`, no
`compareTo`-driven aggregation helpers. If you need to total a day's calories
for a chart, read `unscaled`/`scale` and do exact integer maths, or call
`toDoubleLossy()` and accept the loss for a pixel value. Totals a user sees
should come from the server.

T-107 regenerates the models from the spec. **It must keep `TcDecimal`** — no
stock generator maps `format: decimal` onto anything but `double`, which
`contracts/README.md` says outright. The parity gate should assert `138.000`,
`0.1` and `9007199254740993`; `test/spec_conformance_test.dart` already does.

---

## No client-side nutrition maths

`grounds` lost **12 of 19 nutrients** when a user changed a portion, because the
scaling code enumerated the fields it knew about and the data had more. DM-N9,
DM-N10 and SDK-C2 forbid client-side scaling; this SDK makes it unreachable
rather than discouraged:

* **`NutritionDocument` is an opaque ordered map**, never a class with named
  nutrient fields. There is no field to forget, no copy constructor to update,
  and no way to build a modified copy. A nutrient added to the catalogue — OQ-8
  is open and every row is still `candidate` — changes no line of this SDK and
  no line of yours.
* **`TcDecimal` declares no arithmetic operators.**
* **There is no `scale` method anywhere.** `POST /v1/foods/scale` is not built;
  until it is, this SDK does not approximate it.
* `test/nutrition_document_test.dart` asserts both halves: every nutrient
  present before an operation is present after it with an identical literal, and
  a source scan fails the build if anyone adds an arithmetic operator or a
  `scale*` method to the public types.

**To change a portion, select a different `Serving`.** Every food read returns
every serving (DM-S1) — search results included — each with its own complete,
server-computed nutrition. No arithmetic, and no second call:

```dart
final medium = food.servingById('fs:35718:32915')!;   // 72 kcal, 138.000 g
final hundred = food.servings.firstWhere((s) => s.isMetricDefault); // 52 kcal
```

### Showing a food's units: `measurements`

`food.servings` is every portion the provider publishes, in the provider's
words. `food.measurements` is the same food as the row of chips an Edit food
screen shows: grams, millilitres where the provider states a volume, ounces,
then the food's own portions. One `Measurement` per unit, a short `label`,
sized to one whole unit, in display order.

```dart
final chips = food.measurements.take(5).toList();          // already in display order
final picked = chips.firstWhere((m) => m.isDefault);       // the one to open on
final amount = TcDecimal.parse(amountController.text);     // starts at picked.defaultAmount

await client.diary.log(
  foodId: food.foodId,
  selectedServingId: picked.servingId,
  consumedQuantity: picked.consumedQuantityFor(amount),
  timezone: timezone,
);
```

Always go through `consumedQuantityFor`. It is the amount times
`consumedQuantityPerUnit`, rounded to the four decimals the diary stores, in
exact decimal arithmetic. The factor is 1 on most entries and not on all: a
`100 g` serving the provider counts as one logs a gram as `0.01`, so sending
the typed amount would log a hundred times too much. It is a quantity, not a
nutrient; the rule above stands.

`label` is the chip text (`g`, `ml`, `oz`, `small`, `cup cooked`) and `detail`
is the rest of the provider's wording, or `null`. `kind` says whether to take
any amount (`weight`, `volume`) or a count (`portion`). `weightG` and
`volumeMl` are what one unit weighs or holds, `null` where the provider does
not say. `nutrition` is for one unit, unrounded.

Millilitres are listed only where the provider states a volume. A drink
published only by weight has grams and no millilitres.

A portion sold as an amount keeps the amount in its label, written the way
the provider wrote it: `6 oz container`, `3 cookies`, `1/3 bar`. A fraction
stays a fraction.

### The whole package: `packageQuantity`

A scanned product is logged by the serving, by the gram, or as the whole
pack. For the third, a food carries the size of its package where the source
prints one: `packageQuantity` (400 for a 400 g jar), `packageUnit` (`g` or
`ml`) and `servingsPerContainer` (how many of the default serving that is).

```dart
Future<void> logWholePack(Food food) async {
  final size = food.packageQuantity;
  final unit = food.measurements.where((m) => m.label == food.packageUnit).firstOrNull;
  if (size == null || unit == null) return;            // fall back to your own guess
  // The package is an amount of grams or millilitres, so it is logged with
  // the "g" or "ml" unit, the package size as the amount.
  await client.diary.log(
    foodId: food.foodId,
    selectedServingId: unit.servingId,
    consumedQuantity: unit.consumedQuantityFor(size),
    timezone: timezone,
  );
}
```

All three are `null` wherever the size is not known for certain. Open Food
Facts and USDA branded foods record what is printed on the pack; FatSecret
states no package size, so a product FatSecret resolved has none. Nothing is guessed: a wrong package
size logs the wrong meal. Always `null` on a food the end user made.

### My foods: list, edit, photo

`diary.listOwnFoods` is every food the end user made, custom foods and recipes
together, newest first. It needs no search term, so it is what a "My foods"
screen shows before anybody types.

```dart
var page = await client.diary.listOwnFoods(limit: 10);
show(page.foods);                                   // whole foods, measurements included

while (page.hasMore) {                              // nextCursor is null on the last page
  page = await client.diary.listOwnFoods(limit: 10, cursor: page.nextCursor);
  show(page.foods);
}
```

Each food is the same `Food` that `foods.get` returns, with its servings,
nutrition and `measurements`, so a row needs no second read. Pass
`type: FoodType.customFood` or `FoodType.recipe` to list one kind.

`foods.batch` finds these foods too: an id that is one of the end user's own
comes back in `found`, beside the catalogue's.

`ownFoods.updateCustom` changes a custom food after it was saved. Only what you
pass changes.

```dart
await client.ownFoods.updateCustom(food.foodId, name: 'Protein bar');
await client.ownFoods.updateCustom(food.foodId, removeBrand: true);

await client.ownFoods.updateCustom(
  food.foodId,
  servings: [
    CustomServing(
      servingId: food.servings.first.servingId,       // keeps its id
      description: '1 bar',
      baseQuantity: TcDecimal.parse('1'),
      nutrition: nutrition,
    ),
    CustomServing(description: 'half bar', baseQuantity: TcDecimal.parse('1'), nutrition: half),
  ],
);
```

`servings` is the whole list. A serving passed with its `servingId` keeps that
id, one without is new, and one left out is removed. Entries already in the
diary keep the numbers they were logged with. A recipe's servings cannot be
edited this way.

#### A food's photo

Send the photo file and TrackCore keeps it. You need no storage of your own.
From 0.17.0.

```dart
// The bytes of the file, from image_picker: await picked.readAsBytes()
final food = await client.ownFoods.createCustom(
  name: 'Protein bar',
  image: bytes,
  servings: servings,
);

await client.ownFoods.updateCustom(food.foodId, image: bytes);     // a new photo
await client.ownFoods.uploadImage(food.foodId, bytes);             // the same upload, on its own
await client.ownFoods.removeImage(food.foodId);

Image.network(food.imageSmallUrl!);     // 512 px: a list row
Image.network(food.imageUrl!);          // 1024 px: the food's own screen
```

The same works for a recipe: `image` on `createRecipe` and `updateRecipe`.

- **What is accepted.** JPEG, PNG, WebP, GIF, BMP or TIFF, up to 10 MB
  (`TrackCoreOwnFoodApi.maxImageBytes`). The server resizes it, so a camera
  photo can be sent as it is. A HEIC photo is refused: a
  `TrackCoreApiException` with status `415` and reason
  `food_image_format_unsupported`. `image_picker` hands an iPhone photo over
  as a JPEG when you pass it `imageQuality` or a `maxWidth`.
- **What comes back.** Two JPEG copies at public `https` addresses, long side
  at most 1024 px (`imageUrl`) and 512 px (`imageSmallUrl`), never enlarged.
  A link never changes what it shows, so it can be cached for good; a new
  photo gets new links.
- **Create with a photo is two requests.** The food is created, then the
  photo is sent. If the photo cannot be stored, the food is removed again and
  the error is thrown, so trying again does not leave two foods.
- **Deleting.** The stored copies are deleted when the photo is removed or
  replaced, when the food is deleted, and when the end user is erased.

To host the photo yourself instead, pass `imageUrl`, an `https` link, in place
of `image`. It comes back as `food.imageUrl`, with `imageSmallUrl` `null`.

### Recent foods, and "Clear all"

`diary.recents` is the foods the end user logged most recently, at most 50.
`diary.clearRecents` empties that list:

```dart
final recents = await client.diary.recents();
final cleared = await client.diary.clearRecents();
cleared.recentsRemoved;   // how many foods were on the list, 0 if it was empty
```

Only the list is emptied. Diary entries, favourites and the end user's own
foods are left as they are, and a food logged afterwards is back on the list.
From 0.18.0.

### Recipes: ingredients on every read, and a rename

Every read of a recipe returns what it is made of, in the order the
ingredients were given, and so does the recipe `ownFoods.createRecipe`
returns.

```dart
final recipe = await client.foods.get(recipeId);      // or foods.batch, or diary.listOwnFoods
for (final line in recipe.ingredients ?? const <RecipeIngredientLine>[]) {
  line.name;        // "Porridge oats"
  line.quantity;    // TcDecimal: 40
  line.foodId;      // to read the ingredient itself
}

// Rename it in place. One call: the id, the ingredients and the nutrition stay.
await client.ownFoods.updateRecipe(recipe.foodId, name: 'Monday breakfast');

// Give it a photo. TrackCore stores the file.
await client.ownFoods.updateRecipe(recipe.foodId, image: bytes);
```

`ingredients` is `null` on a food that is not a recipe. The name of one of the
user's own foods is its name now; the name of any other food is its name when
the recipe was made. Only a recipe's name, brand and photo can be changed:
servings and a default serving are refused for a recipe as a
`TrackCoreApiException` with reason `recipe_not_editable`.

### Voice log: speak again to change the meal

`nlp.fromSpeech` turns a recording into a meal. To let the user add to it or
change it by recording again, pass what they have said so far as `context`.
Only the new recording is transcribed, and the result is the whole meal after
the change, not just what was added.

```dart
Map<String, Object?>? meal;

Future<void> onRecorded(Uint8List audio) async {
  // First recording: no context. After that: everything said so far.
  meal = await client.nlp.fromSpeech(audio, context: meal?['text'] as String?);
}

// meal['text']         "2 eggs. add 1 chicken breast"   show under "You said"
// meal['transcript']   "add 1 chicken breast"           what the last recording heard
// meal['items']        2 eggs, 1 chicken breast         the whole meal
```

| The user says | `context` you pass | `items` you get back |
| --- | --- | --- |
| "2 eggs" | nothing | 2 eggs |
| "add 1 chicken breast" | `"2 eggs"` | 2 eggs, 1 chicken breast |
| "remove 1 egg" | `"2 eggs. add 1 chicken breast"` | 1 egg, 1 chicken breast |

`context` is always the previous result's `text`. Nothing is kept on the
server between calls, so pass it every time. `nlp.search` takes the same
option for typed text.

Both calls also take `locale`, the user's language and country:

```dart
final meal = await client.nlp.search('a pint of milk and chips', locale: 'en-GB');
```

With `en-GB` "chips" are fries and a pint is 568 ml. With `en-US` chips are
potato chips and a pint is 473 ml. Without it the sentence is read as written.
A value that is not a language with an optional country (`en`, `en-GB`) is a
`TrackCoreApiException` naming `locale`.

- `context` may be at most 4000 characters. A longer one is a
  `TrackCoreApiException` with reason `context_too_long`; start a new meal.
- The new sentence is 2 to 1000 characters, as it is for a first one.
- A silent recording passed with a `context` returns the meal unchanged, with
  an empty `transcript`.
- `cookingMethod` applies to every item in the returned meal.

### Three states, kept apart

```dart
serving.nutrition.contains('magnesium')   // false — not on this food (DM-N8)
serving.nutrition.contains('vitamin_d')   // true
serving.nutrition['vitamin_d']            // null  — provider gave none (DM-N2)
serving.nutrition['cholesterol']!.value   // 0     — provider reported zero
```

A nutrient nobody supplied is **not** zero. Both reference apps collapsed these;
`grounds` invented a `hasNutrientsAdded` boolean to work around it. Use
`contains` as the discriminator.

---

## Keys: a secret key cannot be used from a client

`tc_pk_…` is **publishable** — meant to be in your binary. `tc_sk_…` is
**secret, server-side only**. A secret key in an app store build is a string
constant in a decompilable archive; both of this product's reference apps
shipped one, and rotating it afterwards means a forced update for every
installed copy.

There are two constructors and no general one, so the secret path cannot be
reached by autocomplete:

```dart
// Anything you ship.
TrackCoreClient.publishable(publishableKey: 'tc_pk_live_…');

// Server-side Dart, and nowhere else.
TrackCoreClient.serverSideSecret(
  secretKey: Platform.environment['TRACKCORE_SECRET_KEY']!,
  iUnderstandThisKeyMustNeverShipInAnAppBinary: true,
);
```

| Where | `tc_pk_…` | `tc_sk_…` |
|---|---|---|
| Web / Flutter web | allowed | **refused**, no override exists |
| iOS / Android | allowed | **refused**, no override exists |
| macOS / Windows / Linux | allowed | refused unless `iUnderstandThisKeyMustNeverShipInAnAppBinary: true` |

Desktop is the one ambiguous case: Dart cannot distinguish a shipped Flutter
desktop app from a `dart run` server process, so that judgement is a person's.
The argument is named the way it is so that it cannot be passed by accident and
cannot be missed in a diff.

`TrackCoreClient.publishable` also refuses a `tc_sk_…` key outright, and a
malformed key is rejected locally as `credential_malformed` — the same row the
gateway would return, decided here so no credential leaves the device to be told
it was the wrong shape. Keys are never printed: `TrackCoreApiKey.toString()` is
`tc_sk_live_••••••••`, and the only way to the value is an explicit `reveal()`
(PF-K8, SDK-C7). A non-`https` base URL is refused except on loopback.

---

## One instance for the app

```dart
await TrackCore.instance.configure(apiKey: 'tc_pk_live_…', baseUrl: 'https://your-host');  // once, at start
await TrackCore.instance.initialize(user.uid);     // after your own sign-in; the session is minted and renewed by the SDK
await TrackCore.instance.diary.day('2026-11-12');  // anywhere
await TrackCore.instance.signOut();                // on sign-out
```

`TrackCoreClient.publishable(...)` builds a client you hold yourself, with the same APIs.

## Identifying your end users

TrackCore does not want to own your user ids. You keep yours; TrackCore keys
its own `app_user` row against it, unique per customer (D-012, DM-T3):

```dart
client.setUser(FirebaseAuth.instance.currentUser!.uid); // at sign-in
client.clearUser();                                     // at sign-out
client.externalId;                                      // String?, null when none
```

`setUser` is a local assignment — **no network call, nothing to await**. From
that point every request this client makes carries
`X-External-Id: <externalId>`: food reads, photo posts, `If-None-Match`
revalidations and the health probe alike, because the header is added in the
transport and not per method. The end user is created on the gateway on first
use; there is no "create user" call to make first.

With no user set the header is **absent**, not blank. The gateway reads an
absent `X-External-Id` as "attribute this to nobody", and a present-but-blank
one means exactly the same thing to it — the two are indistinguishable on the
Go side, and neither is an error. The header is omitted rather than emptied
because that states "nobody" unambiguously at the wire, and it is the form that
stays correct if the blank case is ever tightened into a refusal.

An id is validated on the spot and a bad one throws
`TrackCoreValidationException` (`invalid_request`, field `external_id`)
**before any request is made**, so a mistyped id surfaces at the sign-in that
set it rather than as a `400` three screens later. A refused id leaves the
previous one in place.

| An `external_id` must | `error.reason` | Why |
|---|---|---|
| already be trimmed — padding is refused, **not trimmed for you** | `external_id_untrimmed` | `" alice"` and `"alice"` are different rows to a unique index; trimming silently would move an end user's history the day the stray space stops being typed |
| not be empty | `external_id_empty` | use `clearUser()` to stop sending one |
| be 1–255 **runes** | `external_id_too_long` | the server counts Unicode code points, so the SDK does too — `String.length` would read a 128-emoji id as 256 |
| be printable ASCII, `U+0020`–`U+007E` | `external_id_not_ascii` | **stricter than the gateway, on purpose.** Dart writes header values as Latin-1: a rune above `0xFF` throws inside the HTTP client, and `0x80`–`0xFF` reaches Go as different bytes than the UTF-8 you meant and provisions a *different* `app_user`. Refusing loudly beats corrupting quietly |

All four carry `code: invalid_request` — the one row the gateway has for them,
so the SDK's exception and the server's envelope agree — and tell you which
rule fired through `reason`. **Branch on `reason`, never on the message.** The
four slugs are the same strings the JavaScript and React Native SDKs use for
the same refusals (SDK-C9), and `TrackCoreExternalId.reasonUntrimmed` and its
three siblings are the constants for them:

```dart
try {
  client.setUser(field.text);
} on TrackCoreValidationException catch (error) {
  hint = switch (error.reason) {
    TrackCoreExternalId.reasonUntrimmed => 'Remove the spaces around it.',
    TrackCoreExternalId.reasonNotAscii => 'Letters, digits and symbols only.',
    _ => 'That is not a usable id.',
  };
}
```

Firebase UIDs, UUIDs, integer ids and ordinary email addresses are all inside
that range. An id built from a person's name in a non-Latin script is not; the
fix is percent-encoding the header with a matching decode on the gateway, which
is a contract change and is not in this SDK. `TrackCoreExternalId.checked(id)`
is the same decision, callable without a client, if you want to validate a
sign-in form field before you get here.

Switching user does not clear the response [cache](#caching-revalidation-only-and-no-offline-support):
everything cached here is catalogue data, identical for every end user, and
nothing user-scoped is stored on the device at all.

### Which features are on

The creator of an app switches each feature on or off in the TrackCore
dashboard. Ask which are on when the app starts, and hide the rest:

```dart
final features = await TrackCore.instance.features.list();
if (features.isOn('ai.label')) showLabelScanner();

final label = features['ai.label'];
label?.enabled;   // false
label?.reason;    // FeatureOffReason.featureOffForApp
```

`reason` says why a feature is off: `notInPlan` (the customer does not hold
it), `featureOffForApp` (switched off in the dashboard) or `dpaRequired` (it
needs a Data Processing Agreement). A reason this build does not know reads as
`unknown`, and the feature is still off.

A switch shows here within a minute, and that is also when calls to the
feature start being refused. So read the list again when the app comes back to
the front, and still handle the refusal: a call to a feature that is off
throws a `TrackCoreApiException` with the code `entitlementRequired`, and the
`reason` `feature_off_for_app` when the app switched it off.

### A meal's health score

Every meal of `diary.meals` carries a score from 1 to 10 and the reasons for it:

```dart
final day = await TrackCore.instance.diary.meals('2026-12-14', timezone: 'Europe/London');
final health = day.meals.first.healthScore;
health?.score;       // 9, or null when there is not enough to go on
health?.positives;   // ['High protein', 'High fibre']
health?.negatives;   // []
health?.complete;    // false when a food in the meal had no value for a factor
health?.version;     // 'hs-1.0' for TrackCore's table, 'hs-custom-r3' for the app's own formulas
```

The server works it out from the meal's nutrients, each per 100 kcal: protein
and fibre raise it; sugar, saturated fat and sodium lower it. A bigger portion
of the same meal scores the same. It is worked out on each read, so it follows
every edit to the meal. `score` is null with `complete` false when too much is
missing ("not enough data"), and null with `complete` true for a meal with
nothing to score.

The points are TrackCore's unless the creator of the app wrote their own
formulas in the TrackCore dashboard. The same goes for BMR, a plan's macros
and the energy check on a food: the server uses the app's own formulas for
every call made with that app's keys, and the app changes nothing. Each answer
says which were used, in `version`, `formulaVersion`, `planVersion` and
`toleranceVersion`.

### Deleting an end user

When one of your users deletes their account, delete their TrackCore data too.
This is a **server-side** call — it needs the secret key, so it is reachable
only from `TrackCoreClient.serverSideSecret` — and belongs next to whatever
already handles account deletion in your backend:

```dart
final receipt = await server.users.delete(uid);
receipt.deleted;   // {diary_entry: 1842, meal: 611, app_user: 1, health_record: 0, …}
receipt.replayed;  // true when this id was already erased: the original receipt comes back
```

Everything TrackCore holds for that id goes in one transaction — diary entries
and snapshots, meals, days, goals, favourites, recents, custom foods and
recipes, sessions, health data, and the user record itself — and the receipt
counts the rows per table, every table in the server's erasure registry listed,
zero included. It is idempotent: a second call returns the original receipt
rather than a second all-zero one. An id your account has never named is
`404 user_not_found`, the only route that returns that code. The id goes in
the path, not in `X-External-Id`, so the call does not depend on `setUser`.
This is the GDPR erasure; `diary.deleteEntry` is "I did not eat that".

---

## Errors

Every failure is a typed exception carrying the contract's `code`, `message`,
`request_id` and `docs_url` (SDK-C3). **Switch on `code`, never on `message`.**

| Exception | When |
|---|---|
| `TrackCoreApiException` | TrackCore answered with an error envelope |
| `TrackCoreValidationException` | the SDK refused before sending — same `code`, `requestId` is `null` |
| `TrackCoreTransportException` | no response: connect failure, timeout, retries exhausted |
| `TrackCoreProtocolException` | a response this SDK cannot read |
| `TrackCoreConfigurationException` | a bad key, a secret key from a client, a non-https base URL |

**No upstream text ever reaches you.** `message` is rendered on the server from
the catalogue row, so it cannot contain a provider's message, a stack frame or
an internal URL. When a response is *not* a TrackCore envelope — a proxy's HTML,
a captive portal — the SDK raises a `TrackCoreProtocolException` that describes
the shape of the problem and **carries none of the content** (PF-X3).

Two gaps in the contract that this SDK mirrors rather than works around:

* **There is no `405`.** A method mismatch answers `404 resource_not_found` —
  the enumeration is closed and has no slot for 405. Verified live.
* **`key_revoked` is emitted by nothing.** The gateway emits `credential_revoked`
  for both conditions. Branch on `credential_revoked`.

---

## Retry, backoff and the 502

| Failure | Retried? |
|---|---|
| connect failure, timeout | yes, to `maxAttempts` (3) |
| `429`, `503` (bare), `504` | yes, to `maxAttempts` |
| **`502`** | **at most `badGatewayMaxAttempts` (2) — one retry** |
| `503 capability_maintenance` | **no** |
| `500 internal_error` | **no** |
| every other `4xx` | no |
| TLS handshake failure, cancellation | no |

**Why 502 is capped.** A 502 from TrackCore means "something I depend on did not
answer me". It is produced both by a genuine provider outage, which a retry may
survive, and by a request the provider refused as malformed, which no number of
retries can fix. The two are indistinguishable from here — the envelope carries
`upstream: "fatsecret"` and nothing more, deliberately, because PF-X3 forbids
leaking the provider's status or message. So it gets one more go rather than a
full ladder. Set `badGatewayMaxAttempts: 1` to never retry one.
`badGatewayMaxAttempts` may not exceed `maxAttempts` — a constructor
`ArgumentError`, mirroring the server-side guard added for BUG-001.

**Why `capability_maintenance` is not retried.** It is a decision, not an
outage. `retry_after_seconds` says when to come back, and the customer is
expected to show a banner — catch it with `error.isMaintenance` (SDK-O5).
`grounds` keys its kill switch on 502/503 together and so cannot tell a planned
window from a provider blip.

Backoff is exponential with **full jitter** and a `totalDeadline` (20 s) across
all attempts, backoff included; a retry whose wait would run past the deadline
is not taken. `Retry-After` overrides the computation and is capped at
`maxRetryAfter` (30 s) — a server asking a foreground UI to sleep for an hour is
not something to obey silently. Non-idempotent methods are retried only with an
`Idempotency-Key` (SDK-C4); every endpoint today is a `GET`, and the rule is
implemented now so the write endpoints cannot land without it.

---

## Caching: revalidation only, and no offline support

`ETag` / `If-None-Match` revalidation is the **only** caching here (SDK-O4). A
repeat read inside the TTL makes no network call; after it, one that usually
comes back `304` with no body. The cache is in memory, bounded (256 entries,
LRU) and never written to disk.

```dart
TrackCoreClient.publishable(
  publishableKey: '…',
  cacheOptions: TrackCoreCacheOptions(maxEntries: 256, ttl: Duration(minutes: 15)),
);
client.cache.length;   // expose it in your UI
client.cache.clear();  // pull to refresh
```

This exists because `grounds` ships a Hive cache that is **disabled in code**:
the API it was written against gave it no staleness signal (DM-F5). TrackCore
returns a content-derived `ETag` on every food read, so the question has an
answer and the cache can stay on.

**There is no offline support, by decision (2026-10-23).** No queue, no mutation
log, no client-side scaling: portion edits require the network and clients never
do their own arithmetic. A 304 saves bytes and battery on a read the device
could have made anyway; it does not make this SDK work on a plane, and nothing
here pretends it does. The offline queue is T-112, and SDK-O1 is blocked on
OQ-12 — editing a portion offline *is* client-side scaling, which SDK-C2 and
DM-N10 forbid.

---

## Dependencies: there are none

```yaml
dependencies:   # empty, on purpose
```

SDK-F1 says this package must not force a `dependency_overrides` entry in any
customer's `pubspec.yaml`. `grounds` already pins `http` back to `^0.13.6` with
an override while asking for `^1.2.2` — and **no constraint this package could
write would help it**: `http 0.13.6` declares `sdk: '>=2.19.0 <3.0.0'` and
cannot resolve against any Dart 3 SDK at all. A "wide" `'>=0.13.6 <2.0.0'` range
would look accommodating and resolve to 1.x anyway.

So the core takes no runtime dependency and cannot conflict with anything. It is
also **not** a Flutter package — pure Dart — so a Flutter app inherits no
plugin, no platform channel and no permission from it, and the same package runs
on a Dart server.

### Bring your own HTTP client

The default transport is `dart:io`'s `HttpClient` on native and the browser's
`fetch` on web, both part of the Dart SDK. A Flutter web build cannot reach the
API today: it sends no CORS headers, so a browser blocks the call. For a corporate proxy, a certificate
pin, a logging interceptor, or because you already have a configured `dio`:

```dart
class DioAdapter implements TrackCoreHttpAdapter {
  DioAdapter(this._dio);
  final Dio _dio;

  @override
  Future<TrackCoreRawResponse> send(TrackCoreRawRequest request) async {
    try {
      final response = await _dio.requestUri<List<int>>(
        request.uri,
        options: Options(
          method: request.method,
          headers: request.headers,
          responseType: ResponseType.bytes,
          // Status codes are not failures; return them all.
          validateStatus: (_) => true,
          receiveTimeout: request.readTimeout,
        ),
      );
      return TrackCoreRawResponse(
        statusCode: response.statusCode!,
        headers: {
          for (final e in response.headers.map.entries)
            e.key.toLowerCase(): e.value.join(', '),   // lower-case, always
        },
        bodyBytes: Uint8List.fromList(response.data ?? const []),
      );
    } on DioException catch (error) {
      throw TrackCoreAdapterException(
        'request failed',
        kind: switch (error.type) {
          DioExceptionType.connectionTimeout ||
          DioExceptionType.receiveTimeout => TrackCoreAdapterFailureKind.timeout,
          DioExceptionType.connectionError => TrackCoreAdapterFailureKind.connectFailed,
          DioExceptionType.cancel => TrackCoreAdapterFailureKind.cancelled,
          _ => TrackCoreAdapterFailureKind.other,
        },
        cause: error,
      );
    }
  }

  @override
  void close() => _dio.close();
}
```

Three rules for an adapter: return every response including 4xx and 5xx
(a status code is not a failure), throw `TrackCoreAdapterException` only when no
response arrived, and **lower-case the response header names** — the transport
reads `etag`, `retry-after` and `x-request-id`, and preserving the server's
casing silently breaks revalidation.

---

## Testing and development

```sh
dart pub get
dart analyze                                  # must be clean
dart test                                     # hermetic; no network
dart compile js --no-source-maps -o "$(mktemp -d)/out.js" tool/web_smoke.dart

# end to end against a running service
TRACKCORE_BASE_URL=http://127.0.0.1:9912 dart test test/live_integration_test.dart
```

`dart compile js` is not optional in CI: `dart analyze` only ever sees the
`dart:io` side of the conditional imports, so a web-only error in the `fetch`
adapter would otherwise reach a customer's `flutter build web`.

Every fixture under `test/fixtures/` is a **verbatim captured response** from a
running `nutritiond`, not a hand-written mock — see
[`test/fixtures/README.md`](test/fixtures/README.md). A mock can only confirm
the shape you already believe in; the server's own fixture package carries the
same note for the same reason.

`test/spec_conformance_test.dart` is the hand-rolled stand-in for T-107's parity
gate: it reads `contracts/openapi.yaml` and asserts that the key set of every
hand-written model matches the schema, that the 37 codes match, and that the
nutrient catalogue is a superset of what a food carries. It skips if the spec is
not in the checkout.

### Models are placeholders

Every file under `lib/src/models/` carries a `PLACEHOLDER — T-107 REPLACES THIS
FILE` banner. They were hand-written from the Go response structs and the
captured responses before the spec existed, and are now reconciled against it:
type names, field names and closed sets all match
`contracts/openapi.yaml`'s schema names and the JS SDK's (SDK-C9), so generated
models drop straight in.

**Three design properties must survive regeneration**, because no generator
produces them by default:

1. `TcDecimal` for every `x-trackcore-decimal` field — and a **lexeme-preserving
   parser** feeding it. Wrapping `jsonDecode`'s output is already too late; the
   scale is gone before the wrapper sees it.
2. `NutritionDocument` as an **opaque ordered map**, never named nutrient fields.
3. **No arithmetic** on any of it.
