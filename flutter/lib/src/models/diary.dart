// ╔══════════════════════════════════════════════════════════════════════════╗
// ║  PLACEHOLDER — T-107 REPLACES THIS FILE, as it does the other models      ║
// ║                                                                          ║
// ║  Hand-written against the live gateway. Replace the TYPES; keep the two  ║
// ║  design rules, which are acceptance criteria and not conveniences:       ║
// ║  a nutrient value is a TcDecimal and never a double, and a count is an   ║
// ║  int (there is no third option).                                         ║
// ╚══════════════════════════════════════════════════════════════════════════╝

/// The diary: one end user's food log.
library;

import '../json/tc_decimal.dart';
import 'food.dart';
import 'health.dart';
import 'nutrition.dart';

/// DM-M3's flags.
final class MealFlags {
  /// Creates flags.
  const MealFlags({
    this.eaten = false,
    this.custom = false,
    this.treat = false,
    this.social = false,
  });

  /// Reads `{"eaten": …, "custom": …, "treat": …, "social": …}`.
  factory MealFlags.fromJson(Map<String, Object?> json) => MealFlags(
        eaten: json['eaten'] == true,
        custom: json['custom'] == true,
        treat: json['treat'] == true,
        social: json['social'] == true,
      );

  /// Whether the meal has been marked eaten.
  final bool eaten;

  /// Whether the end user created it rather than a template.
  final bool custom;

  /// Whether they marked it a treat.
  final bool treat;

  /// Whether they marked it social.
  final bool social;

  /// The wire form.
  Map<String, Object?> toJson() => <String, Object?>{
        'eaten': eaten,
        'custom': custom,
        'treat': treat,
        'social': social,
      };
}

/// One local day's consumed totals, plus the goal as it stood that day.
///
/// ## `partialSum` is not decoration
///
/// It is `true` when a nutrient in [consumed] had a contributing food that
/// reported `null`, or that does not model it at all (DM-M4). A day whose
/// magnesium counts two foods out of five is not a magnesium total, and
/// presenting it as one shows an understated number as a measurement. Read it
/// before you render a total as complete.
///
/// ## A day with nothing in it is still a day
///
/// It comes back `200` with every nutrient explicitly zero, never a `404`
/// (DM-D4). [entries] is how you tell "ate nothing" from "has no entries",
/// which produce the same numbers.
final class DailyNutrition {
  /// Creates a day.
  const DailyNutrition({
    required this.appUser,
    required this.localDate,
    required this.timezone,
    required this.entries,
    required this.consumed,
    required this.partialSum,
    required this.environment,
    required this.water,
    required this.steps,
    this.weightKg,
    this.goalSnapshotReason,
    this.goalSnapshot,
    this.remaining,
  });

  /// Reads one `GET /v1/diary/day`.
  factory DailyNutrition.fromJson(Map<String, Object?> json) => DailyNutrition(
        appUser: json['app_user'] as String? ?? '',
        localDate: json['local_date'] as String? ?? '',
        timezone: json['timezone'] as String? ?? '',
        entries: _asInt(json['entries']),
        consumed: NutritionDocument.fromJson(
          (json['consumed'] as Map<String, Object?>?) ??
              const <String, Object?>{},
        ),
        partialSum: json['partial_sum'] == true,
        environment: json['environment'] as String? ?? '',
        goalSnapshotReason: json['goal_snapshot_reason'] as String?,
        goalSnapshot: json['goal_snapshot'] as Map<String, Object?>?,
        remaining: json['remaining'] as Map<String, Object?>?,
        water: DayCounter.fromJson(
          (json['water'] as Map<String, Object?>?) ??
              const <String, Object?>{'unit': 'ml'},
        ),
        steps: DayCounter.fromJson(
          (json['steps'] as Map<String, Object?>?) ??
              const <String, Object?>{'unit': 'count'},
        ),
        weightKg: json['weight_kg'] is Map<String, Object?>
            ? DayWeight.fromJson(json['weight_kg']! as Map<String, Object?>)
            : null,
      );

  /// The customer's own id for the end user, echoed back (DM-T2).
  final String appUser;

  /// The local day, `YYYY-MM-DD`.
  final String localDate;

  /// The IANA zone the day's entries were logged with.
  final String timezone;

  /// How many logged foods the totals came from.
  final int entries;

  /// What was eaten.
  final NutritionDocument consumed;

  /// DM-M4. True when something was left out of [consumed].
  final bool partialSum;

  /// `test` or `live` (PF-K5).
  final String environment;

  /// The goal in force on this date, or null when none is.
  ///
  /// Carries the target nutrients plus `formula_version` and `effective_from`,
  /// so a client can tell a goal the end user typed from one a formula
  /// produced (DM-D2). Never `{}` and never back-dated: changing a goal applies
  /// from today forward only (DM-D1).
  final Map<String, Object?>? goalSnapshot;

  /// The goal minus what was consumed, or null when there is no goal.
  ///
  /// A nutrient the goal does not name is **absent** rather than zero — zero
  /// would claim the end user has none of a target they never set. A nutrient
  /// whose consumption is unknown is null: subtracting an unknown leaves an
  /// unknown. Negative values are kept, because going over a target is a fact.
  final Map<String, Object?>? remaining;

  /// Why there is no goal: `no_goal_in_force` before any was set. Null when
  /// a goal is present.
  final String? goalSnapshotReason;

  /// The goal's water target against the water recorded that day.
  final DayCounter water;

  /// The goal's step target against the steps recorded that day.
  final DayCounter steps;

  /// The newest weight on or before the day, or null.
  final DayWeight? weightKg;
}

/// One day of a range read.
final class DiaryRangeDay {
  /// Creates a day.
  const DiaryRangeDay({
    required this.localDate,
    required this.timezone,
    required this.entries,
    required this.consumed,
    required this.partialSum,
  });

  /// Reads one element of `days[]`.
  factory DiaryRangeDay.fromJson(Map<String, Object?> json) => DiaryRangeDay(
        localDate: json['local_date'] as String? ?? '',
        timezone: json['timezone'] as String? ?? '',
        entries: _asInt(json['entries']),
        consumed: NutritionDocument.fromJson(
          (json['consumed'] as Map<String, Object?>?) ??
              const <String, Object?>{},
        ),
        partialSum: json['partial_sum'] == true,
      );

  /// The local day.
  final String localDate;

  /// The zone.
  final String timezone;

  /// How many entries that day.
  final int entries;

  /// The day's total.
  final NutritionDocument consumed;

  /// DM-M4.
  final bool partialSum;
}

/// Per-day totals across a span, inclusive at both ends.
///
/// Days with nothing logged are present with zero totals, so a chart's gaps are
/// zeroes rather than missing points.
final class DiaryRange {
  /// Creates a range.
  const DiaryRange({
    required this.appUser,
    required this.from,
    required this.to,
    required this.days,
    required this.environment,
  });

  /// Reads one `GET /v1/diary/range`.
  factory DiaryRange.fromJson(Map<String, Object?> json) => DiaryRange(
        appUser: json['app_user'] as String? ?? '',
        from: json['from'] as String? ?? '',
        to: json['to'] as String? ?? '',
        days: ((json['days'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<String, Object?>>()
            .map(DiaryRangeDay.fromJson)
            .toList(growable: false),
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String appUser;

  /// First local day, inclusive.
  final String from;

  /// Last local day, inclusive.
  final String to;

  /// Every day in the span.
  final List<DiaryRangeDay> days;

  /// `test` or `live`.
  final String environment;
}

/// A logged food as a day list renders it.
///
/// Deliberately not the whole food: a list of six foods does not need six
/// copies of a food. [foodId] fetches the rest.
final class DiaryEntry {
  /// Creates an entry.
  const DiaryEntry({
    required this.entryId,
    required this.foodId,
    required this.foodType,
    required this.name,
    required this.servingDescription,
    required this.consumedQuantity,
    required this.nutrition,
    required this.position,
    required this.partialSum,
    required this.eatenAt,
    this.brand,
    this.cookingMethod,
  });

  /// Reads one element of a meal's `entries[]`.
  factory DiaryEntry.fromJson(Map<String, Object?> json) => DiaryEntry(
        entryId: json['entry_id'] as String? ?? '',
        foodId: json['food_id'] as String? ?? '',
        foodType: json['food_type'] as String? ?? '',
        name: json['name'] as String? ?? '',
        brand: json['brand'] as String?,
        servingDescription: json['serving_description'] as String? ?? '',
        consumedQuantity: json['consumed_quantity'] as TcDecimal,
        nutrition: NutritionDocument.fromJson(
          (json['nutrition'] as Map<String, Object?>?) ??
              const <String, Object?>{},
        ),
        position: _asInt(json['position']),
        partialSum: json['partial_sum'] == true,
        eatenAt: json['eaten_at'] as String? ?? '',
        cookingMethod: json['cooking_method'] as String?,
      );

  /// This entry's id.
  final String entryId;

  /// The food that was logged.
  final String foodId;

  /// `search_food`, `custom_food`, `recipe` or `scan_food`.
  final String foodType;

  /// The food's name, denormalised so a row renders without a second call.
  final String name;

  /// The brand, or null for an unbranded food.
  final String? brand;

  /// The serving's description.
  final String servingDescription;

  /// How many of the serving was eaten.
  ///
  /// **Never the serving's own base quantity** (P-004). Merging those is how
  /// the customer's own app arrived at silent zero nutrition.
  final TcDecimal consumedQuantity;

  /// What was actually consumed.
  final NutritionDocument nutrition;

  /// Display order within the meal.
  final int position;

  /// DM-M4, for this entry.
  final bool partialSum;

  /// When it was eaten, RFC 3339.
  final String eatenAt;

  /// How the food was cooked, as the end user said: `air_fried`, `boiled`,
  /// `deep_fried`, `grilled`, `mixed` or `not_sure`. Null when the app did
  /// not ask.
  final String? cookingMethod;
}

/// How healthy a meal is, from 1 to 10, with the reasons.
///
/// Worked out by the server from the nutrients of the foods in the meal, each
/// measured per 100 kcal: protein and fibre raise it; sugar, saturated fat and
/// sodium lower it. The same meal always gets the same score.
///
/// The points are TrackCore's unless the app's creator wrote their own
/// formulas in the TrackCore dashboard; [version] says which.
final class HealthScore {
  /// Creates a score.
  const HealthScore({
    required this.version,
    this.score,
    this.positives = const <String>[],
    this.negatives = const <String>[],
    this.complete = true,
  });

  /// Reads a score from a meal.
  factory HealthScore.fromJson(Map<String, Object?> json) => HealthScore(
        score: asIntOrNull(json['score']),
        version: json['version'] as String? ?? '',
        positives: ((json['positives'] as List<Object?>?) ?? const <Object?>[])
            .whereType<String>()
            .toList(growable: false),
        negatives: ((json['negatives'] as List<Object?>?) ?? const <Object?>[])
            .whereType<String>()
            .toList(growable: false),
        complete: json['complete'] == true,
      );

  /// 1 to 10, or null when there is not enough to go on. With [complete]
  /// false that is "not enough data"; with [complete] true the meal had
  /// nothing to score.
  final int? score;

  /// What the score was worked out with: `hs-1.0` is TrackCore's table,
  /// `hs-custom-r<n>` the app's own formulas at revision `n`.
  final String version;

  /// The factors that raised the score, such as `High protein`.
  final List<String> positives;

  /// The factors that lowered it, such as `High sugar`.
  final List<String> negatives;

  /// False when a food in the meal had no value for a factor.
  final bool complete;
}

/// A meal: a name plus a timestamp, not a fixed daypart (DM-M1).
final class DiaryMeal {
  /// Creates a meal.
  const DiaryMeal({
    required this.mealId,
    required this.mealName,
    required this.eatenAt,
    required this.flags,
    this.entries = const <DiaryEntry>[],
    this.nutritionTotal,
    this.partialSum = false,
    this.healthScore,
    this.merged = false,
    this.localDate,
    this.timezone,
  });

  /// Reads a meal from a day read or from a meal write.
  factory DiaryMeal.fromJson(Map<String, Object?> json) => DiaryMeal(
        mealId: json['meal_id'] as String? ?? '',
        mealName: json['meal_name'] as String? ?? '',
        eatenAt: json['eaten_at'] as String? ?? '',
        flags: MealFlags.fromJson(
          (json['flags'] as Map<String, Object?>?) ?? const <String, Object?>{},
        ),
        entries: ((json['entries'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<String, Object?>>()
            .map(DiaryEntry.fromJson)
            .toList(growable: false),
        nutritionTotal: json['nutrition_total'] == null
            ? null
            : NutritionDocument.fromJson(
                json['nutrition_total']! as Map<String, Object?>),
        partialSum: json['partial_sum'] == true,
        healthScore: json['health_score'] is Map<String, Object?>
            ? HealthScore.fromJson(
                json['health_score']! as Map<String, Object?>)
            : null,
        merged: json['merged'] == true,
        localDate: json['local_date'] as String?,
        timezone: json['timezone'] as String?,
      );

  /// This meal's id.
  final String mealId;

  /// Its name.
  final String mealName;

  /// When it was eaten, RFC 3339.
  final String eatenAt;

  /// DM-M3's flags.
  final MealFlags flags;

  /// The foods in it. Empty on a meal write, which creates no entries.
  final List<DiaryEntry> entries;

  /// The meal's own total, server-computed (DM-M4). Null on a meal write.
  final NutritionDocument? nutritionTotal;

  /// DM-M4, for this meal.
  final bool partialSum;

  /// The meal's health score. On every meal of a day's meals; null on a meal
  /// write and from a server that does not send it.
  final HealthScore? healthScore;

  /// True when a create merged into a meal already in that minute (DM-M1).
  ///
  /// The response is a `200` rather than a `201` in that case, and names the
  /// meal that was already there. A meal's identity is its minute.
  final bool merged;

  /// The local day, on a meal write.
  final String? localDate;

  /// The zone, on a meal write.
  final String? timezone;
}

/// One local day's meals.
final class DiaryMeals {
  /// Creates a day of meals.
  const DiaryMeals({
    required this.appUser,
    required this.localDate,
    required this.timezone,
    required this.meals,
    required this.environment,
  });

  /// Reads one `GET /v1/diary/meals`.
  factory DiaryMeals.fromJson(Map<String, Object?> json) => DiaryMeals(
        appUser: json['app_user'] as String? ?? '',
        localDate: json['local_date'] as String? ?? '',
        timezone: json['timezone'] as String? ?? '',
        meals: ((json['meals'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<String, Object?>>()
            .map(DiaryMeal.fromJson)
            .toList(growable: false),
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String appUser;

  /// The local day.
  final String localDate;

  /// The zone.
  final String timezone;

  /// The day's meals, in the order they were eaten.
  final List<DiaryMeal> meals;

  /// `test` or `live`.
  final String environment;
}

/// A stored daily target set.
final class DiaryGoal {
  /// Creates a goal.
  const DiaryGoal({
    required this.externalId,
    required this.effectiveFrom,
    required this.targets,
    required this.formulaVersion,
    required this.environment,
    this.calories,
    this.waterMl,
    this.steps,
  });

  /// Reads one `PUT` or `GET /v1/diary/goal`.
  factory DiaryGoal.fromJson(Map<String, Object?> json) => DiaryGoal(
        externalId: json['external_id'] as String? ?? '',
        effectiveFrom: json['effective_from'] as String? ?? '',
        targets: NutritionDocument.fromJson(
          (json['targets'] as Map<String, Object?>?) ??
              const <String, Object?>{},
        ),
        formulaVersion: json['formula_version'] as String? ?? '',
        environment: json['environment'] as String? ?? '',
        calories: json['calories'] as TcDecimal?,
        waterMl: asIntOrNull(json['water_ml']),
        steps: asIntOrNull(json['steps']),
      );

  /// The end user.
  final String externalId;

  /// The local day this goal started applying. Never earlier than the day it
  /// was set: there is no way to back-date one (DM-D1).
  final String effectiveFrom;

  /// The targets themselves.
  final NutritionDocument targets;

  /// Where the numbers came from. `user_customised` when the customer chose
  /// them, otherwise the version of the plan that produced them: `plan_v1`,
  /// or `custom_plan_r<n>` for an app's own formulas (DM-D2).
  final String formulaVersion;

  /// `test` or `live`.
  final String environment;

  /// `targets['energy']` by its own name, in kcal, or null.
  final TcDecimal? calories;

  /// The day's water target in millilitres, or null when this version set
  /// none.
  final int? waterMl;

  /// The day's step target, or null when this version set none.
  final int? steps;
}

/// A logged food as a **write** returns it — with the whole snapshot.
///
/// Deliberately not a [Food]. A write returns the thing it just stored, which
/// is an *entry*: the food it points at, the portion, the nutrition actually
/// consumed, and a complete copy of the food as it was at that moment. The
/// first version of this SDK typed `log` as returning `Food` and every caller
/// read an empty name, because the envelope has no top-level `name` — the food
/// is one field inside it.
final class LoggedFood {
  /// Creates an entry.
  const LoggedFood({
    required this.entryId,
    required this.mealId,
    required this.mealName,
    required this.externalId,
    required this.foodId,
    required this.foodType,
    required this.consumedQuantity,
    required this.nutrition,
    required this.foodSnapshot,
    required this.selectedServingId,
    required this.eatenAt,
    required this.localDate,
    required this.timezone,
    required this.environment,
    this.cookingMethod,
  });

  /// Reads one `POST /v1/diary/entries` or `PATCH .../{id}`.
  factory LoggedFood.fromJson(Map<String, Object?> json) => LoggedFood(
        entryId: json['entry_id'] as String? ?? '',
        mealId: json['meal_id'] as String? ?? '',
        mealName: json['meal_name'] as String? ?? '',
        externalId: json['external_id'] as String? ?? '',
        foodId: json['food_id'] as String? ?? '',
        foodType: json['food_type'] as String? ?? '',
        consumedQuantity: json['consumed_quantity'] as TcDecimal,
        nutrition: NutritionDocument.fromJson(
          (json['nutrition'] as Map<String, Object?>?) ??
              const <String, Object?>{},
        ),
        foodSnapshot: Food.fromJson(
          (json['food_snapshot'] as Map<String, Object?>?) ??
              const <String, Object?>{},
        ),
        selectedServingId: json['selected_serving_id'] as String? ?? '',
        eatenAt: json['eaten_at'] as String? ?? '',
        localDate: json['local_date'] as String? ?? '',
        timezone: json['timezone'] as String? ?? '',
        environment: json['environment'] as String? ?? '',
        cookingMethod: json['cooking_method'] as String?,
      );

  /// This entry's id. Pass it to `editPortion` or `deleteEntry`.
  final String entryId;

  /// The meal it landed in.
  final String mealId;

  /// That meal's name.
  final String mealName;

  /// The end user.
  final String externalId;

  /// The food that was logged.
  final String foodId;

  /// Its type.
  final String foodType;

  /// How many of the serving was eaten. Never the serving's base quantity.
  final TcDecimal consumedQuantity;

  /// What was actually consumed: the serving's nutrition, scaled.
  final NutritionDocument nutrition;

  /// **The whole food, every serving, as it was when logged** (P-002).
  ///
  /// This is the copy that makes history immutable and a portion edit
  /// resolvable with no further call. A later change by the provider never
  /// touches it.
  final Food foodSnapshot;

  /// The serving that was picked.
  final String selectedServingId;

  /// When it was eaten.
  final String eatenAt;

  /// The local day it belongs to.
  final String localDate;

  /// The zone that day was computed in.
  final String timezone;

  /// `test` or `live`.
  final String environment;

  /// How the food was cooked, as the end user said: `air_fried`, `boiled`,
  /// `deep_fried`, `grilled`, `mixed` or `not_sure`. Null when the app did
  /// not ask.
  final String? cookingMethod;
}

/// A favourite or a recent, denormalised enough to render a row (DM-FR1).
///
/// A card is a copy for **rendering** and may be stale; a diary snapshot never
/// is. Logging from a favourite refetches the food, so a stale card cannot put
/// stale nutrition into a diary (DM-FR2).
final class DiaryCard {
  /// Creates a card.
  const DiaryCard({
    required this.foodId,
    required this.name,
    required this.defaultServingId,
    required this.servingDescription,
    this.brand,
    this.nutrition,
    this.useCount,
    this.lastUsedAt,
    this.favouritedAt,
    this.cardRefreshedAt,
  });

  /// Reads one element of `cards[]`.
  factory DiaryCard.fromJson(Map<String, Object?> json) => DiaryCard(
        foodId: json['food_id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        brand: json['brand'] as String?,
        defaultServingId: json['default_serving_id'] as String? ?? '',
        servingDescription: json['serving_description'] as String? ?? '',
        nutrition: json['nutrition'] == null
            ? null
            : NutritionDocument.fromJson(
                json['nutrition']! as Map<String, Object?>),
        useCount: json['use_count'] == null ? null : _asInt(json['use_count']),
        lastUsedAt: json['last_used_at'] as String?,
        favouritedAt: json['favourited_at'] as String?,
        cardRefreshedAt: json['card_refreshed_at'] as String?,
      );

  /// The food.
  final String foodId;

  /// Its name.
  final String name;

  /// Its brand, or null.
  final String? brand;

  /// The serving the card's nutrition describes.
  final String defaultServingId;

  /// That serving's description.
  final String servingDescription;

  /// That serving's nutrition. Null for a food with no servings at all.
  final NutritionDocument? nutrition;

  /// How many times it has been logged. Recents only.
  final int? useCount;

  /// When it was last logged. Recents only.
  final String? lastUsedAt;

  /// When it was starred. Favourites only.
  final String? favouritedAt;

  /// When the card was taken — how stale it may be.
  final String? cardRefreshedAt;
}

/// A list of favourites or recents.
final class DiaryCards {
  /// Creates a list.
  const DiaryCards({
    required this.externalId,
    required this.cards,
    required this.environment,
  });

  /// Reads one `GET /v1/diary/favourites` or `/recents`.
  factory DiaryCards.fromJson(Map<String, Object?> json) => DiaryCards(
        externalId: json['external_id'] as String? ?? '',
        cards: ((json['cards'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<String, Object?>>()
            .map(DiaryCard.fromJson)
            .toList(growable: false),
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// The cards, newest first.
  final List<DiaryCard> cards;

  /// `test` or `live`.
  final String environment;
}

/// One of the end user's own foods, as `GET /v1/diary/foods/search` lists it.
final class OwnFoodSearchResult {
  /// Creates a result.
  const OwnFoodSearchResult({
    required this.foodId,
    required this.foodType,
    required this.name,
    required this.updatedAt,
    this.brand,
    this.imageUrl,
    this.imageSmallUrl,
    this.defaultServingId,
  });

  /// Reads one element of `results[]`.
  factory OwnFoodSearchResult.fromJson(Map<String, Object?> json) =>
      OwnFoodSearchResult(
        foodId: json['food_id'] as String? ?? '',
        foodType: json['food_type'] as String? ?? '',
        name: json['name'] as String? ?? '',
        brand: json['brand'] as String?,
        imageUrl: json['image_url'] as String?,
        imageSmallUrl: json['image_small_url'] as String?,
        defaultServingId: json['default_serving_id'] as String?,
        updatedAt: json['updated_at'] as String? ?? '',
      );

  /// The food's id. Log it, favourite it, or fetch it like any other.
  final String foodId;

  /// `custom_food` or `recipe`.
  final String foodType;

  /// Its name.
  final String name;

  /// The brand, or null.
  final String? brand;

  /// The food's photo, as `Food.imageUrl`, or null.
  final String? imageUrl;

  /// The small copy of the photo, as `Food.imageSmallUrl`, or null.
  final String? imageSmallUrl;

  /// The default serving, or null for a food with none.
  final String? defaultServingId;

  /// When it was last changed, RFC 3339.
  final String updatedAt;
}

/// `GET /v1/diary/foods`: one page of the foods an end user made.
///
/// Each food is whole: the same [Food] a food read returns, with its servings,
/// nutrition and measurements. A row needs no second read.
final class OwnFoodPage {
  /// Creates a page.
  const OwnFoodPage({
    required this.externalId,
    required this.foods,
    required this.environment,
    this.nextCursor,
  });

  /// Reads the response.
  factory OwnFoodPage.fromJson(Map<String, Object?> json) => OwnFoodPage(
        externalId: json['external_id'] as String? ?? '',
        foods: List.unmodifiable([
          for (final item
              in (json['foods'] as List<Object?>?) ?? const <Object?>[])
            if (item is Map<String, Object?>) Food.fromJson(item),
        ]),
        nextCursor: json['next_cursor'] as String?,
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// The foods, newest first.
  final List<Food> foods;

  /// Pass it back as `cursor` for the next page. **`null` on the last page.**
  ///
  /// A page can be full and still be the last one, so check this and not how
  /// many foods came back.
  final String? nextCursor;

  /// Whether another page exists.
  bool get hasMore => nextCursor != null;

  /// `test` or `live`.
  final String environment;
}

/// `GET /v1/diary/foods/search`: the end user's own foods that match.
final class OwnFoodSearchResults {
  /// Creates a result set.
  const OwnFoodSearchResults({
    required this.externalId,
    required this.query,
    required this.results,
    required this.environment,
  });

  /// Reads the response.
  factory OwnFoodSearchResults.fromJson(Map<String, Object?> json) =>
      OwnFoodSearchResults(
        externalId: json['external_id'] as String? ?? '',
        query: json['query'] as String? ?? '',
        results: [
          for (final item
              in (json['results'] as List<Object?>?) ?? const <Object?>[])
            if (item is Map<String, Object?>)
              OwnFoodSearchResult.fromJson(item),
        ],
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// The query as applied, after trimming.
  final String query;

  /// The matches, the end user's own foods only.
  final List<OwnFoodSearchResult> results;

  /// `test` or `live`.
  final String environment;
}

/// What a delete returns.
final class DeletionReceipt {
  /// Creates a receipt.
  const DeletionReceipt({
    required this.externalId,
    required this.deleted,
    required this.environment,
    this.entriesRemoved,
    this.foodId,
  });

  /// Reads a delete response.
  factory DeletionReceipt.fromJson(Map<String, Object?> json) =>
      DeletionReceipt(
        externalId: json['external_id'] as String? ?? '',
        deleted: json['deleted'] == true,
        environment: json['environment'] as String? ?? '',
        entriesRemoved: json['entries_removed'] == null
            ? null
            : _asInt(json['entries_removed']),
        foodId: json['food_id'] as String?,
      );

  /// The end user.
  final String externalId;

  /// Whether it went.
  final bool deleted;

  /// `test` or `live`.
  final String environment;

  /// How many entries went with it. Clearing an empty day reports 0.
  final int? entriesRemoved;

  /// The food, on a custom-food delete.
  final String? foodId;
}

/// What clearing the recents list returns.
final class RecentsCleared {
  /// Creates a receipt.
  const RecentsCleared({
    required this.externalId,
    required this.deleted,
    required this.recentsRemoved,
    required this.environment,
  });

  /// Reads a `DELETE /v1/diary/recents` response.
  factory RecentsCleared.fromJson(Map<String, Object?> json) => RecentsCleared(
        externalId: json['external_id'] as String? ?? '',
        deleted: json['deleted'] == true,
        recentsRemoved: json['recents_removed'] == null
            ? 0
            : _asInt(json['recents_removed']),
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// Whether the list was emptied.
  final bool deleted;

  /// How many foods were on the list. 0 when it was already empty.
  final int recentsRemoved;

  /// `test` or `live`.
  final String environment;
}

/// An end-user session token (T-126).
///
/// The value appears in the response that mints it and nowhere else, ever:
/// there is no endpoint that reads one back.
final class SessionToken {
  /// Creates a token.
  const SessionToken({
    required this.sessionToken,
    required this.externalId,
    required this.expiresAt,
    required this.issuedAt,
    required this.ttlSeconds,
    required this.environment,
    required this.tokenType,
  });

  /// Reads one `POST /v1/auth/session`.
  factory SessionToken.fromJson(Map<String, Object?> json) => SessionToken(
        sessionToken: json['session_token'] as String? ?? '',
        externalId: json['external_id'] as String? ?? '',
        expiresAt: json['expires_at'] as String? ?? '',
        issuedAt: json['issued_at'] as String? ?? '',
        ttlSeconds: _asInt(json['ttl_seconds']),
        environment: json['environment'] as String? ?? '',
        tokenType: json['token_type'] as String? ?? '',
      );

  /// The token. Hand this to the device and keep it nowhere else.
  final String sessionToken;

  /// The end user it is scoped to. Using it for anybody else is a `403`.
  final String externalId;

  /// When it stops working, RFC 3339.
  final String expiresAt;

  /// When it was minted.
  final String issuedAt;

  /// Its lifetime in whole seconds.
  final int ttlSeconds;

  /// `test` or `live`.
  final String environment;

  /// `opaque`. Not a JWT: there is nothing in it to decode.
  final String tokenType;
}

/// What `DELETE /v1/users/{external_id}` returns (PF-T5): rows removed per
/// table, every table in the server's erasure registry present, zero included.
///
/// [replayed] is true when this is an earlier erasure's receipt, returned
/// because the end user no longer exists; [requestId] is then the original
/// request's.
final class ErasureReceipt {
  /// Creates a receipt.
  const ErasureReceipt({
    required this.externalId,
    required this.status,
    required this.requestedAt,
    required this.completedAt,
    required this.deleted,
    required this.replayed,
    required this.requestId,
    required this.environment,
  });

  /// Reads one `DELETE /v1/users/{external_id}`.
  factory ErasureReceipt.fromJson(Map<String, Object?> json) => ErasureReceipt(
        externalId: json['external_id'] as String? ?? '',
        status: json['status'] as String? ?? '',
        requestedAt: json['requested_at'] as String? ?? '',
        completedAt: json['completed_at'] as String? ?? '',
        deleted: {
          for (final entry
              in ((json['deleted'] as Map<String, Object?>?) ?? const {})
                  .entries)
            entry.key: _asInt(entry.value),
        },
        replayed: json['replayed'] == true,
        requestId: json['request_id'] as String? ?? '',
        environment: json['environment'] as String? ?? '',
      );

  /// The end user, as you named them.
  final String externalId;

  /// `completed`.
  final String status;

  /// When the erasure was requested, RFC 3339.
  final String requestedAt;

  /// When it finished, RFC 3339.
  final String completedAt;

  /// Table name to rows removed. The key set is the server's registry, not a
  /// fixed list, so it grows when a table is added.
  final Map<String, int> deleted;

  /// Whether this is an earlier erasure's receipt.
  final bool replayed;

  /// The request this receipt was produced by.
  final String requestId;

  /// `test` or `live`.
  final String environment;
}

/// Reads a counter.
///
/// The parser hands every number back as a [TcDecimal], uniformly, because
/// deciding per field inside the parser would mean a table of JSON paths in it.
/// Counts are converted here instead, next to the types — and nothing
/// nutritional ever is.
int _asInt(Object? value) {
  if (value is TcDecimal) {
    // A counter is an integer on the wire, so its scale is 0 and the unscaled
    // value is the number. int.parse of the literal would do too, and this
    // avoids a second parse of a string this type already decoded.
    return int.parse(value.toString());
  }
  if (value is int) return value;
  return 0;
}
