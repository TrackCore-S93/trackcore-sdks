/// `GET|POST|PATCH|DELETE /v1/diary/*` — one end user's food log.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../http/transport.dart';
import '../json/tc_decimal.dart';
import '../json/tc_json.dart';
import '../models/diary.dart';
import '../models/enums.dart';
import '../models/food.dart';

/// The diary surface.
///
/// Reached through `TrackCoreClient.diary`; not constructed directly.
///
/// ## Every call here needs an end user
///
/// These routes read and write one person's personal data, so the gateway
/// requires either a **secret key plus an end user** (`setUser`, for a client
/// running on your own server) or a **publishable key plus a session token**
/// (`setSession`, for a client on a device). Without one the server answers
/// `403 user_scope_violation`.
///
/// Neither is passed per call, deliberately. An entry logged against the wrong
/// end user is not an error anybody notices.
///
/// ## Dates are the end user's local dates
///
/// `date`, `from` and `to` are `YYYY-MM-DD` in the end user's own timezone, and
/// the server matches them against the local date recorded when each entry was
/// logged. A 23:50 entry in Europe/London belongs to that London day whatever
/// the UTC date was (DM-D5). Formatting a `DateTime` through UTC is the mistake
/// these `String` parameters exist to make awkward.
///
/// ## There is no scaling here
///
/// `SDK-C2` and `DM-N10` forbid client-side portion arithmetic, and the
/// customer's own app demonstrated why. A portion change is
/// [editPortion], which the server resolves from the stored snapshot.
final class TrackCoreDiaryApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreDiaryApi(this._transport);

  final TrackCoreTransport _transport;

  /// `GET /v1/diary/day` — one local day's consumed totals.
  ///
  /// A day with nothing logged is a `200` with every nutrient explicitly zero,
  /// never a `404`: zero consumption is a fact about the day (DM-D4).
  ///
  /// Read [DailyNutrition.partialSum] before presenting a total as complete.
  Future<DailyNutrition> day(String date, {String? timezone}) async {
    final result = await _transport.get('/v1/diary/day', query: {
      'date': date,
      if (timezone != null) 'timezone': timezone,
    });
    return DailyNutrition.fromJson(result.body);
  }

  /// `GET /v1/diary/meals` — the day's meals, their foods and their own totals.
  ///
  /// The foods carry no food snapshot: a list of six foods does not need six
  /// copies of a food. Each entry has the denormalised name, brand and serving
  /// description, plus a `foodId` to fetch the rest with.
  Future<DiaryMeals> meals(String date, {String? timezone}) async {
    final result = await _transport.get('/v1/diary/meals', query: {
      'date': date,
      if (timezone != null) 'timezone': timezone,
    });
    return DiaryMeals.fromJson(result.body);
  }

  /// `GET /v1/diary/range` — one total per local day, inclusive at both ends.
  ///
  /// Days with nothing logged are present with zero totals, so a chart's gaps
  /// are zeroes rather than missing points. The span is capped at 366 days.
  Future<DiaryRange> range(String from, String to, {String? timezone}) async {
    final result = await _transport.get('/v1/diary/range', query: {
      'from': from,
      'to': to,
      if (timezone != null) 'timezone': timezone,
    });
    return DiaryRange.fromJson(result.body);
  }

  /// `POST /v1/diary/entries` — log a food, taking a full snapshot of it.
  ///
  /// The entry stores a complete copy of the food including every serving, so a
  /// later change by the provider never rewrites history (P-002), and a portion
  /// edit resolves from that copy with no further call.
  ///
  /// [consumedQuantity] is how many of the serving was eaten. It is **not** the
  /// serving's own base quantity, which is how many the serving's nutrition
  /// describes — merging the two is how the customer's own app arrived at
  /// silent zero nutrition (P-004). At most 10000; more is refused with the
  /// reason `quantity_too_large`. The day and the moment eaten are held to
  /// 1900-01-01 through one year from today.
  ///
  /// [cookingMethod] is how the food was cooked, when the app asked: one of
  /// `air_fried`, `boiled`, `deep_fried`, `grilled`, `mixed`, `not_sure`.
  /// The same value `nlp.search` was steered by.
  ///
  /// [idempotencyKey] makes the log safe to send twice. Make up one value per
  /// thing the user logged (a UUID is fine) and send the same value again if
  /// you have to retry: the server answers with the first entry and creates
  /// no second one. A key is remembered for 24 hours and belongs to the end
  /// user it was sent for. The SDK never makes one up; leave it out and
  /// every call is a new entry.
  Future<LoggedFood> log({
    required String foodId,
    required String selectedServingId,
    required TcDecimal consumedQuantity,
    required String timezone,
    String? eatenAt,
    String? localDate,
    String? mealName,
    String? mealId,
    String? source,
    String? cookingMethod,
    String? idempotencyKey,
  }) async {
    final result = await _transport.post(
      '/v1/diary/entries',
      contentType: 'application/json',
      idempotencyKey: idempotencyKey,
      body: _json(<String, Object?>{
        'food_id': foodId,
        'selected_serving_id': selectedServingId,
        'consumed_quantity': consumedQuantity,
        if (eatenAt != null) 'eaten_at': eatenAt,
        if (localDate != null) 'local_date': localDate,
        'timezone': timezone,
        if (mealName != null) 'meal_name': mealName,
        if (mealId != null) 'meal_id': mealId,
        if (source != null) 'source': source,
        if (cookingMethod != null) 'cooking_method': cookingMethod,
      }),
    );
    return LoggedFood.fromJson(result.body);
  }

  /// `PATCH /v1/diary/entries/{id}` — change the portion.
  ///
  /// Resolved entirely from the stored snapshot: no provider call and no
  /// refetch of the food, and the original snapshot is preserved (DM-L2,
  /// DM-L4).
  ///
  /// [cookingMethod] is a new answer to how the food was cooked;
  /// [clearCookingMethod] removes the stored one. Neither leaves it alone: a
  /// quantity-only edit never changes it.
  Future<LoggedFood> editPortion(
    String entryId, {
    TcDecimal? consumedQuantity,
    String? selectedServingId,
    String? cookingMethod,
    bool clearCookingMethod = false,
  }) async {
    final result = await _transport.post(
      '/v1/diary/entries/${Uri.encodeComponent(entryId)}',
      method: 'PATCH',
      contentType: 'application/json',
      body: _json(<String, Object?>{
        if (consumedQuantity != null) 'consumed_quantity': consumedQuantity,
        if (selectedServingId != null) 'selected_serving_id': selectedServingId,
        if (clearCookingMethod)
          'cooking_method': null
        else if (cookingMethod != null)
          'cooking_method': cookingMethod,
      }),
    );
    return LoggedFood.fromJson(result.body);
  }

  /// `DELETE /v1/diary/entries/{id}` — remove one logged food.
  Future<DeletionReceipt> deleteEntry(String entryId) async {
    final result = await _transport.post(
      '/v1/diary/entries/${Uri.encodeComponent(entryId)}',
      method: 'DELETE',
      contentType: 'application/json',
      body: Uint8List(0),
    );
    return DeletionReceipt.fromJson(result.body);
  }

  /// `POST /v1/diary/entries/reorder` — set the display order within a meal.
  ///
  /// The entries named come first, in the order sent. Any entry of the meal
  /// left out follows them in the order it already had, so a partial list is
  /// fine and no two entries are left claiming one position.
  Future<void> reorder({
    required String mealId,
    required List<String> entryIds,
  }) async {
    await _transport.post(
      '/v1/diary/entries/reorder',
      contentType: 'application/json',
      body: _json(<String, Object?>{'meal_id': mealId, 'entry_ids': entryIds}),
    );
  }

  /// `POST /v1/diary/meals` — create a meal.
  ///
  /// **Creating a meal in a minute that already has one merges into it** and
  /// comes back with [DiaryMeal.merged] true, rather than a conflict (DM-M1). A
  /// meal's identity is its minute, and the minute was already taken by the
  /// thing you asked for.
  Future<DiaryMeal> createMeal({
    required String mealName,
    required String timezone,
    String? eatenAt,
    String? localDate,
    MealFlags? flags,
  }) async {
    final result = await _transport.post(
      '/v1/diary/meals',
      contentType: 'application/json',
      body: _json(<String, Object?>{
        'meal_name': mealName,
        if (eatenAt != null) 'eaten_at': eatenAt,
        if (localDate != null) 'local_date': localDate,
        'timezone': timezone,
        if (flags != null) 'flags': flags.toJson(),
      }),
    );
    return DiaryMeal.fromJson(result.body);
  }

  /// `PATCH /v1/diary/meals/{id}` — rename, re-time or re-flag a meal.
  ///
  /// Re-timing needs [eatenAt], [localDate] and [timezone] together, and moves
  /// the meal **and the entries inside it**: each is shifted by the same
  /// difference and takes the meal's new day and zone, so a meal moved across
  /// midnight takes its foods to the new day. Renaming touches no entry.
  Future<DiaryMeal> editMeal(
    String mealId, {
    String? mealName,
    String? eatenAt,
    String? localDate,
    String? timezone,
    MealFlags? flags,
  }) async {
    final result = await _transport.post(
      '/v1/diary/meals/${Uri.encodeComponent(mealId)}',
      method: 'PATCH',
      contentType: 'application/json',
      body: _json(<String, Object?>{
        if (mealName != null) 'meal_name': mealName,
        if (eatenAt != null) 'eaten_at': eatenAt,
        if (localDate != null) 'local_date': localDate,
        if (timezone != null) 'timezone': timezone,
        if (flags != null) 'flags': flags.toJson(),
      }),
    );
    return DiaryMeal.fromJson(result.body);
  }

  /// `DELETE /v1/diary/meals/{id}` — remove a meal and the entries in it.
  Future<DeletionReceipt> deleteMeal(String mealId) async {
    final result = await _transport.post(
      '/v1/diary/meals/${Uri.encodeComponent(mealId)}',
      method: 'DELETE',
      contentType: 'application/json',
      body: Uint8List(0),
    );
    return DeletionReceipt.fromJson(result.body);
  }

  /// `POST /v1/diary/meals/{id}/copy` — copy a meal onto other local days.
  ///
  /// The copies keep the **original's** snapshot, so copying last Tuesday's
  /// breakfast gives last Tuesday's food rather than today's version of it.
  ///
  /// A meal that does not exist is a `TrackCoreApiException` with
  /// `resource_not_found`.
  ///
  /// [idempotencyKey] is sent as the `Idempotency-Key` header when given.
  Future<List<DiaryMeal>> copyMeal(
    String mealId, {
    required List<String> targetDates,
    String? timezone,
    String? idempotencyKey,
  }) async {
    final result = await _transport.post(
      '/v1/diary/meals/${Uri.encodeComponent(mealId)}/copy',
      contentType: 'application/json',
      idempotencyKey: idempotencyKey,
      body: _json(<String, Object?>{
        'target_dates': targetDates,
        if (timezone != null) 'timezone': timezone,
      }),
    );
    return _mealsOf(result);
  }

  /// `POST /v1/diary/day/copy` — copy a whole local day onto others.
  ///
  /// [idempotencyKey] is sent as the `Idempotency-Key` header when given.
  Future<List<DiaryMeal>> copyDay({
    required String localDate,
    required List<String> targetDates,
    String? timezone,
    String? idempotencyKey,
  }) async {
    final result = await _transport.post(
      '/v1/diary/day/copy',
      contentType: 'application/json',
      idempotencyKey: idempotencyKey,
      body: _json(<String, Object?>{
        'local_date': localDate,
        'target_dates': targetDates,
        if (timezone != null) 'timezone': timezone,
      }),
    );
    return _mealsOf(result);
  }

  /// `DELETE /v1/diary/day` — remove everything on one local day.
  ///
  /// Clearing an already-empty day reports zero removed, not a `404`: the end
  /// state you asked for is the state it is in.
  Future<DeletionReceipt> clearDay(String date) async {
    final result = await _transport.post(
      '/v1/diary/day',
      method: 'DELETE',
      contentType: 'application/json',
      body: Uint8List(0),
      query: {'date': date},
    );
    return DeletionReceipt.fromJson(result.body);
  }

  /// `GET /v1/diary/favourites` — the end user's starred foods.
  ///
  /// Each card carries enough to render a row without a second request (DM-FR1)
  /// and may be stale; [DiaryCard.cardRefreshedAt] says how stale. Logging from
  /// one refetches the food, so a stale card cannot put stale nutrition into a
  /// diary (DM-FR2).
  Future<DiaryCards> favourites({int? limit}) async {
    final result = await _transport.get('/v1/diary/favourites', query: {
      if (limit != null) 'limit': '$limit',
    });
    return DiaryCards.fromJson(result.body);
  }

  /// `POST /v1/diary/favourites/{food_id}` — star a food. Starring twice is fine.
  ///
  /// Returns the card as it was taken: enough to render a row (DM-FR1), with
  /// [DiaryCard.favouritedAt] and [DiaryCard.cardRefreshedAt].
  Future<DiaryCard> addFavourite(String foodId) async {
    final result = await _transport.post(
      '/v1/diary/favourites/${Uri.encodeComponent(foodId)}',
      contentType: 'application/json',
      body: Uint8List(0),
    );
    return DiaryCard.fromJson(result.body);
  }

  /// `DELETE /v1/diary/favourites/{food_id}` — unstar a food.
  Future<DeletionReceipt> removeFavourite(String foodId) async {
    final result = await _transport.post(
      '/v1/diary/favourites/${Uri.encodeComponent(foodId)}',
      method: 'DELETE',
      contentType: 'application/json',
      body: Uint8List(0),
    );
    return DeletionReceipt.fromJson(result.body);
  }

  /// `GET /v1/diary/recents` — the foods logged most recently.
  ///
  /// Written by logging, not by a call of your own: there is no "add a recent".
  /// De-duplicated by food with a use count, ordered by last use, capped at 50
  /// with the least recently used evicted (DM-FR3).
  Future<DiaryCards> recents({int? limit}) async {
    final result = await _transport.get('/v1/diary/recents', query: {
      if (limit != null) 'limit': '$limit',
    });
    return DiaryCards.fromJson(result.body);
  }

  /// `DELETE /v1/diary/recents` — empty the recents list, for a "Clear all"
  /// button.
  ///
  /// Only the list is emptied: diary entries, favourites and the end user's
  /// own foods are left as they are. A food logged afterwards is back on the
  /// list, with its use count starting again from 1. Clearing an empty list
  /// is not an error; [RecentsCleared.recentsRemoved] is 0.
  Future<RecentsCleared> clearRecents() async {
    final result = await _transport.post(
      '/v1/diary/recents',
      method: 'DELETE',
      contentType: 'application/json',
      body: Uint8List(0),
    );
    return RecentsCleared.fromJson(result.body);
  }

  /// `GET /v1/diary/foods/search` — search the end user's **own** foods.
  ///
  /// Deliberately not the provider search. Someone looking for their own
  /// "Mum's lasagne" does not want two hundred lasagnes from the provider.
  Future<OwnFoodSearchResults> searchOwnFoods(String query,
      {int? limit}) async {
    final result = await _transport.get('/v1/diary/foods/search', query: {
      'q': query,
      if (limit != null) 'limit': '$limit',
    });
    return OwnFoodSearchResults.fromJson(result.body);
  }

  /// `GET /v1/diary/foods` — every food the end user made, newest first.
  ///
  /// No search term, so this is the list a "My foods" screen shows before
  /// anybody has typed anything. Custom foods and recipes together; pass
  /// [type] as [FoodType.customFood] or [FoodType.recipe] to list one kind.
  ///
  /// **Each food is whole**: the same [Food] that `foods.get` returns, with
  /// its servings, nutrition and measurements.
  ///
  /// [limit] is 1 to 50; the server's default is 10. Page with the cursor:
  /// pass a page's `nextCursor` back as [cursor]. It is `null` on the last
  /// page. A food created or deleted between two pages neither repeats a row
  /// nor skips one.
  Future<OwnFoodPage> listOwnFoods({
    int? limit,
    String? cursor,
    FoodType? type,
  }) async {
    if (type != null &&
        type != FoodType.customFood &&
        type != FoodType.recipe) {
      throw ArgumentError.value(
          type, 'type', 'An end user makes custom foods and recipes only');
    }
    final result = await _transport.get('/v1/diary/foods', query: {
      if (limit != null) 'limit': '$limit',
      if (cursor != null) 'cursor': cursor,
      if (type != null) 'type': type.wireName,
    });
    return OwnFoodPage.fromJson(result.body);
  }

  /// `PUT /v1/diary/goal` — set the end user's daily targets.
  ///
  /// **Applies from today forward only** (DM-D1). The effective date is today
  /// in [timezone], computed by the server, and there is no parameter that
  /// back-dates a goal — so setting one can never rewrite what a past day
  /// reports.
  ///
  /// [targets] is a nutrition map in the wire form, with [TcDecimal] values:
  /// `{'energy': {'value': TcDecimal.parse('2200'), 'unit': 'kcal'}}`.
  ///
  /// TrackCore does not compute these for you. BMR and TDEE it can compute
  /// (see `nutrition.calculate`); the deficit, the macro split and the calorie
  /// floor are an open product question and not TrackCore's to invent, so the
  /// numbers here are the customer's own. [formulaVersion] records where they
  /// came from and defaults to `user_customised`.
  ///
  /// [calories] is the day's energy target in kcal, a shorthand for
  /// `targets['energy']`, at most 100000 either way; [waterMl] and [steps] are
  /// the targets that are not nutrients.
  ///
  /// **A patch.** A parameter not passed keeps the value in force, so
  /// `setGoal(waterMl: 2000, timezone: zone)` changes the water goal and
  /// nothing else. [targets] is replaced as a set when given. Pass
  /// [clearWaterMl] or [clearSteps] to remove a counter, or an empty map as
  /// [targets] to remove the nutrient targets.
  Future<DiaryGoal> setGoal({
    required String timezone,
    Map<String, Object?>? targets,
    String? formulaVersion,
    Map<String, Object?>? inputs,
    TcDecimal? calories,
    int? waterMl,
    int? steps,
    bool clearCalories = false,
    bool clearWaterMl = false,
    bool clearSteps = false,
  }) async {
    if (targets == null &&
        calories == null &&
        waterMl == null &&
        steps == null &&
        !clearCalories &&
        !clearWaterMl &&
        !clearSteps) {
      throw ArgumentError(
          'setGoal needs at least one of calories, targets, waterMl, steps or a clear flag');
    }
    final result = await _transport.post(
      '/v1/diary/goal',
      method: 'PUT',
      contentType: 'application/json',
      body: _json(<String, Object?>{
        'timezone': timezone,
        if (targets != null) 'targets': targets,
        if (formulaVersion != null) 'formula_version': formulaVersion,
        if (inputs != null) 'inputs': inputs,
        if (calories != null) 'calories': calories,
        if (clearCalories) 'calories': null,
        if (waterMl != null) 'water_ml': waterMl,
        if (clearWaterMl) 'water_ml': null,
        if (steps != null) 'steps': steps,
        if (clearSteps) 'steps': null,
      }),
    );
    return DiaryGoal.fromJson(result.body);
  }

  /// `GET /v1/diary/goal?date=` — the goal as it stood on a local date.
  ///
  /// The newest goal effective at or before that day. A day before the end user
  /// ever set one throws a `TrackCoreApiException` with `resource_not_found` —
  /// the caller asked for a goal, and there is none. `diary.day` reports the
  /// same situation differently, as an explicit null with a reason, because
  /// there it is a fact about the day (DM-D4).
  Future<DiaryGoal> goal({String? date}) async {
    final result = await _transport.get('/v1/diary/goal', query: {
      if (date != null) 'date': date,
    });
    return DiaryGoal.fromJson(result.body);
  }

  /// Reads the `meals[]` of a copy response.
  List<DiaryMeal> _mealsOf(TransportResult result) =>
      ((result.body['meals'] as List<Object?>?) ?? const <Object?>[])
          .whereType<Map<String, Object?>>()
          .map(DiaryMeal.fromJson)
          .toList(growable: false);
}

/// Encodes a request body with [TcJson], not `jsonEncode`.
///
/// This is not a style choice. `jsonEncode` has no idea what a [TcDecimal] is,
/// so it reaches for `toEncodable`, and anything that returns a `String` from
/// there is **quoted** on the wire: a quantity of `2.50` would leave this SDK
/// as `"2.50"`.
///
/// That is the precise defect TrackCore exists to absorb from its upstream, and
/// emitting it from TrackCore's own client would be worse than the provider
/// doing it. `TcJson.encode` writes a decimal as a bare number literal and
/// keeps the caller's scale: `2.50` stays `2.50`, unquoted.
Uint8List _json(Map<String, Object?> body) =>
    Uint8List.fromList(utf8.encode(TcJson.encode(body)));
