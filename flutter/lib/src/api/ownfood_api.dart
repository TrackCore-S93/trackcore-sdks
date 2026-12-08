/// `POST /v1/foods/custom`, `POST /v1/foods/recipes` — the end user's own foods.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../http/transport.dart';
import '../json/tc_decimal.dart';
import '../json/tc_json.dart';
import '../models/diary.dart';
import '../models/food.dart';

/// Custom foods and recipes.
///
/// Reached through `TrackCoreClient.foods.own`; not constructed directly.
///
/// ## These come back as ordinary foods
///
/// DM-F6: all four `food_type` values return the same JSON shape, so these
/// return [Food] — the same type `foods.get` returns, with the same keys in the
/// same order. That is the point of the criterion: one parser, whether the food
/// came from the provider, a barcode, a label scan or the end user's kitchen.
/// `foods.get` resolves one of these by id, so a custom food is loggable
/// exactly like any other.
///
/// ## Nutrition you send is held to the provider's standard
///
/// A nutrient value must be a JSON **number**. `"243"` is refused, the same way
/// it is refused from upstream — that is the product's central promise and it
/// does not get an exception because the string came from the customer. Pass
/// [TcDecimal] values and the scale you wrote survives: `12.400` comes back
/// `12.400`, because you may have meant three decimal places.
///
/// A nutrient you omit is absent, meaning "not modelled here" (DM-N8). One you
/// send as null stays null and never becomes `0` (DM-N2).
final class TrackCoreOwnFoodApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreOwnFoodApi(this._transport);

  final TrackCoreTransport _transport;

  /// `POST /v1/foods/custom` — define a food of the end user's own.
  ///
  /// [servings] must hold at least one and at most twenty. Each needs a
  /// description, a positive `baseQuantity` — how many of that serving its
  /// nutrition describes, never how many the end user ate (P-004) — and a
  /// nutrition map keyed by nutrient code.
  ///
  /// [imageUrl] is an `https` link to a photo of the food that you host.
  /// TrackCore keeps the link and returns it as `Food.imageUrl`; it stores no
  /// image and never fetches this one.
  ///
  /// Leave [defaultServingId] out: the first serving is the default. A new
  /// food's servings get their ids when it is created, so there is no id to
  /// name yet, and one that matches no serving is a `TrackCoreApiException`
  /// with code `serving_not_found`. To choose another default, pass it to
  /// [updateCustom] with an id from the food that came back.
  Future<Food> createCustom({
    required String name,
    required List<CustomServing> servings,
    String? brand,
    String? imageUrl,
    String? defaultServingId,
  }) async {
    final result = await _transport.post(
      '/v1/foods/custom',
      contentType: 'application/json',
      body: _encode(<String, Object?>{
        'name': name,
        'brand': brand,
        if (imageUrl != null) 'image_url': imageUrl,
        if (defaultServingId != null) 'default_serving_id': defaultServingId,
        'servings': servings.map((s) => s.toJson()).toList(growable: false),
      }),
    );
    return Food.fromJson(result.body);
  }

  /// `PATCH /v1/foods/custom/{food_id}` — change a custom food after it was
  /// saved, and get it back as it now is.
  ///
  /// **Only what you pass changes.** `updateCustom(id, name: 'Protein bar')`
  /// moves the name and nothing else.
  ///
  /// A brand or a photo is removed with [removeBrand] or [removeImage],
  /// because in Dart a `null` argument and an argument that was not passed
  /// are the same thing and only one of them should remove anything.
  ///
  /// [servings] is **the whole list, in the order to show it**. A serving that
  /// carries the `servingId` it already has keeps that id; one without is new;
  /// one the food had that is not in the list is removed. [defaultServingId]
  /// must be one of the servings the food has once the edit is applied.
  ///
  /// Diary entries already logged keep the numbers they were logged with: an
  /// entry stores a copy of the food (P-002). A recipe that uses the food
  /// keeps the nutrition it was computed with.
  ///
  /// Given a recipe's id it renames the recipe: [name] and [brand] are
  /// applied and the recipe keeps its id, its ingredients and its nutrition.
  /// [servings], [defaultServingId] and [imageUrl] are refused for a recipe
  /// (`400 recipe_not_editable`, naming the one refused) and nothing in that
  /// call is applied. [updateRecipe] is the same call with only the two a
  /// recipe takes.
  ///
  /// Throws [ArgumentError] when nothing is passed to change, or when a value
  /// is passed together with the flag that removes it.
  Future<Food> updateCustom(
    String foodId, {
    String? name,
    String? brand,
    bool removeBrand = false,
    String? imageUrl,
    bool removeImage = false,
    List<CustomServing>? servings,
    String? defaultServingId,
  }) async {
    if (brand != null && removeBrand) {
      throw ArgumentError('Pass a brand or removeBrand, not both');
    }
    if (imageUrl != null && removeImage) {
      throw ArgumentError('Pass an imageUrl or removeImage, not both');
    }
    final body = <String, Object?>{
      if (name != null) 'name': name,
      if (brand != null || removeBrand) 'brand': brand,
      if (imageUrl != null || removeImage) 'image_url': imageUrl,
      if (servings != null)
        'servings': servings.map((s) => s.toJson()).toList(growable: false),
      if (defaultServingId != null) 'default_serving_id': defaultServingId,
    };
    if (body.isEmpty) {
      // Caught here so it fails at the call site and not after a round trip.
      throw ArgumentError(
          'Nothing to change: pass a name, a brand, an imageUrl, servings or a defaultServingId');
    }
    final result = await _transport.post(
      '/v1/foods/custom/${Uri.encodeComponent(foodId)}',
      method: 'PATCH',
      contentType: 'application/json',
      body: _encode(body),
    );
    return Food.fromJson(result.body);
  }

  /// `PATCH /v1/foods/custom/{food_id}` with a recipe's id — rename a recipe.
  ///
  /// The recipe is renamed in place. Its id does not change, its ingredients
  /// and nutrition are not touched or recomputed, and a favourite or a diary
  /// entry that names it still finds it. So a saved meal is renamed with this
  /// one call, not by creating a new recipe and deleting the old one.
  ///
  /// Only [name] and [brand] can be changed: a recipe's servings are computed
  /// from its ingredients, and it carries no photo. Pass [removeBrand] to
  /// take the brand off.
  ///
  /// Throws [ArgumentError] when nothing is passed to change, or when a brand
  /// is passed together with [removeBrand].
  Future<Food> updateRecipe(
    String foodId, {
    String? name,
    String? brand,
    bool removeBrand = false,
  }) async {
    if (foodId.isEmpty) {
      throw ArgumentError.value(foodId, 'foodId', 'A food id is required');
    }
    if (brand != null && removeBrand) {
      throw ArgumentError('Pass a brand or removeBrand, not both');
    }
    final body = <String, Object?>{
      if (name != null) 'name': name,
      if (brand != null || removeBrand) 'brand': brand,
    };
    if (body.isEmpty) {
      throw ArgumentError('Nothing to change: pass a name or a brand');
    }
    final result = await _transport.post(
      '/v1/foods/custom/${Uri.encodeComponent(foodId)}',
      method: 'PATCH',
      contentType: 'application/json',
      body: _encode(body),
    );
    return Food.fromJson(result.body);
  }

  /// `DELETE /v1/foods/custom/{food_id}` — remove one.
  ///
  /// Past diary entries that used it keep working and keep their nutrition: an
  /// entry stores a copy of the food, not a reference (P-002). Deleting only
  /// stops it being logged again.
  Future<DeletionReceipt> deleteCustom(String foodId) async {
    final result = await _transport.post(
      '/v1/foods/custom/${Uri.encodeComponent(foodId)}',
      method: 'DELETE',
      contentType: 'application/json',
      body: Uint8List(0),
    );
    return DeletionReceipt.fromJson(result.body);
  }

  /// `POST /v1/foods/recipes` — a food computed from other foods.
  ///
  /// Ingredients may be provider foods, the end user's own custom foods, or
  /// other recipes. The nutrition is summed server-side across **every**
  /// nutrient any ingredient models — a recipe of a six-nutrient food and a
  /// seventeen-nutrient food carries seventeen, not six.
  ///
  /// [recipeServings] is the yield: "this makes 4". The per-serving nutrition
  /// is the ingredient total divided by it.
  ///
  /// `dataQuality` comes back `partial` when some ingredient did not model a
  /// nutrient the others did — the honest signal that a figure counted fewer
  /// foods than the recipe has.
  Future<Food> createRecipe({
    required String name,
    required TcDecimal recipeServings,
    required List<RecipeIngredient> ingredients,
    String? brand,
    List<String>? directions,
  }) async {
    final result = await _transport.post(
      '/v1/foods/recipes',
      contentType: 'application/json',
      body: _encode(<String, Object?>{
        'name': name,
        'brand': brand,
        'recipe_servings': recipeServings,
        if (directions != null) 'directions': directions,
        'ingredients':
            ingredients.map((i) => i.toJson()).toList(growable: false),
      }),
    );
    return Food.fromJson(result.body);
  }
}

/// One portion of a food the end user defined.
final class CustomServing {
  /// Creates a serving.
  const CustomServing({
    required this.description,
    required this.baseQuantity,
    required this.nutrition,
    this.servingId,
    this.householdUnit,
    this.metricAmount,
    this.metricUnit,
    this.gramWeightPerHouseholdUnit,
    this.isMetricDefault = false,
    this.carbohydrateBasis,
  });

  /// **For an edit only.** In `updateCustom` it says which of the food's
  /// servings this one replaces, and that serving keeps its id. Leave it null
  /// for a serving that is new. `createCustom` ignores it.
  final String? servingId;

  /// What a person would call this portion: "1 slice", "100 g".
  final String description;

  /// How many of this serving the [nutrition] below describes. Usually 1.
  ///
  /// **Never** the quantity an end user ate — that is `consumedQuantity` on a
  /// diary entry, and the two may not be merged (P-004).
  final TcDecimal baseQuantity;

  /// Nutrient code to value, in the wire form:
  /// `{'energy': {'value': TcDecimal.parse('243'), 'unit': 'kcal'}}`.
  ///
  /// Values are [TcDecimal], so the scale you write survives. A nutrient you
  /// omit is absent; one you map to null stays null.
  final Map<String, Object?> nutrition;

  /// "slice", "cup". Null for a purely metric serving.
  final String? householdUnit;

  /// The serving's weight or volume.
  final TcDecimal? metricAmount;

  /// `g` or `ml`. Required when [metricAmount] is set.
  final String? metricUnit;

  /// The weight of **one** household unit (DM-S4), so a "2 cookies / 60 g"
  /// serving reports 30.
  final TcDecimal? gramWeightPerHouseholdUnit;

  /// Whether this is the metric default.
  final bool isMetricDefault;

  /// `total` or `net`. Defaults to `total`; never derived by subtracting fibre.
  final String? carbohydrateBasis;

  /// The wire form.
  Map<String, Object?> toJson() => <String, Object?>{
        if (servingId != null) 'serving_id': servingId,
        'description': description,
        'base_quantity': baseQuantity,
        'nutrition': nutrition,
        if (householdUnit != null) 'household_unit': householdUnit,
        if (metricAmount != null) 'metric_amount': metricAmount,
        if (metricUnit != null) 'metric_unit': metricUnit,
        if (gramWeightPerHouseholdUnit != null)
          'gram_weight_per_household_unit': gramWeightPerHouseholdUnit,
        'is_metric_default': isMetricDefault,
        if (carbohydrateBasis != null) 'carbohydrate_basis': carbohydrateBasis,
      };
}

/// One line of a recipe.
final class RecipeIngredient {
  /// Creates an ingredient.
  const RecipeIngredient({
    required this.foodId,
    required this.servingId,
    required this.quantity,
    this.note,
  });

  /// A provider food, one of this end user's own, or another recipe.
  final String foodId;

  /// Which serving of it.
  final String servingId;

  /// How many of that serving goes in.
  final TcDecimal quantity;

  /// A free-text note, for the recipe's own display.
  final String? note;

  /// The wire form.
  Map<String, Object?> toJson() => <String, Object?>{
        'food_id': foodId,
        'serving_id': servingId,
        'quantity': quantity,
        if (note != null) 'note': note,
      };
}

/// Encodes a body with [TcJson], which writes a [TcDecimal] as a bare number.
///
/// Not `jsonEncode`: it has no idea what a TcDecimal is, reaches for
/// `toEncodable`, and anything returning a String from there is **quoted** on
/// the wire — a nutrient of `243` would leave as `"243"`, which is the exact
/// defect this product exists to absorb from its upstream.
Uint8List _encode(Map<String, Object?> body) =>
    Uint8List.fromList(utf8.encode(TcJson.encode(body)));
