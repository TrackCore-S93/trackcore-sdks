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
///
/// ## Photos
///
/// Pass the bytes of the photo file as `image` and TrackCore keeps it: no
/// storage of your own. The food comes back with `imageUrl` (long side at
/// most 1024 px) and `imageSmallUrl` (at most 512 px, to show first or in a
/// list). Or pass `imageUrl`, a link to a photo you host. Never both.
final class TrackCoreOwnFoodApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreOwnFoodApi(this._transport);

  final TrackCoreTransport _transport;

  /// The largest photo the server accepts for a food: 10 MiB.
  static const int maxImageBytes = 10 * 1024 * 1024;

  /// `PUT /v1/foods/custom/{food_id}/image` — upload the photo of a custom
  /// food or a recipe. Returns the food with `imageUrl` and `imageSmallUrl`.
  ///
  /// [bytes] is the photo file as it is: JPEG, PNG, WebP, GIF, BMP or TIFF,
  /// up to [maxImageBytes]. The server resizes it, so a camera photo can be
  /// sent as it is. Uploading again replaces the photo, and the server
  /// deletes the old one. The links are public and never change what they
  /// show, so they can be cached for good: a new photo gets new links.
  ///
  /// What the server answers when it cannot take the photo, as a
  /// `TrackCoreApiException`, by `reason`: `food_image_format_unsupported`
  /// (`415`, a HEIC or AVIF file: have the picker give you a JPEG),
  /// `food_image_unreadable` (`400`, not a picture), `image_too_many_pixels`
  /// (`413`), or `413 image_too_large` with no reason for a file over the
  /// limit. `502 upstream_unavailable` means the photo could not be stored
  /// and the same call can be made again; the food is unchanged.
  ///
  /// Throws [ArgumentError] for an empty [foodId] or an empty photo.
  Future<Food> uploadImage(String foodId, Uint8List bytes) async {
    if (foodId.isEmpty) {
      throw ArgumentError.value(foodId, 'foodId', 'A food id is required');
    }
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes, 'bytes', 'The photo is empty');
    }
    final result = await _changing(
      foodId,
      () => _transport.post(
        '/v1/foods/custom/${Uri.encodeComponent(foodId)}/image',
        method: 'PUT',
        // The body is the photo. The server reads what it is from the bytes.
        contentType: 'application/octet-stream',
        body: bytes,
        readTimeout: const Duration(seconds: 30),
      ),
    );
    return Food.fromJson(result.body);
  }

  /// Runs a write to one of the end user's foods, then drops the copy of
  /// that food `foods.get` may hold, so the next read is the food as it now
  /// is. Dropped when the write fails too: a write that failed part-way may
  /// still have changed the food.
  Future<TransportResult> _changing(
    String foodId,
    Future<TransportResult> Function() write,
  ) async {
    try {
      return await write();
    } finally {
      _transport.forget('/v1/foods/${Uri.encodeComponent(foodId)}');
    }
  }

  /// Removes the photo of a custom food or a recipe. A photo TrackCore
  /// stored is deleted; a link you host is only forgotten.
  Future<Food> removeImage(String foodId) async {
    if (foodId.isEmpty) {
      throw ArgumentError.value(foodId, 'foodId', 'A food id is required');
    }
    final result = await _changing(
      foodId,
      () => _transport.post(
        '/v1/foods/custom/${Uri.encodeComponent(foodId)}',
        method: 'PATCH',
        contentType: 'application/json',
        body: _encode(<String, Object?>{'image_url': null}),
      ),
    );
    return Food.fromJson(result.body);
  }

  /// Puts a photo on a food that was just created. If the photo cannot be
  /// stored the food is removed again, so a create either gives the food
  /// with its photo or nothing, and trying again cannot leave two of them.
  Future<Food> _withFirstPhoto(Food created, Uint8List image) async {
    try {
      return await uploadImage(created.foodId, image);
    } on Object {
      try {
        await deleteCustom(created.foodId);
      } on Object {
        // The upload's error is the one the caller needs.
      }
      rethrow;
    }
  }

  /// `POST /v1/foods/custom` — define a food of the end user's own.
  ///
  /// [servings] must hold at least one and at most twenty. Each needs a
  /// description, a positive `baseQuantity` — how many of that serving its
  /// nutrition describes, never how many the end user ate (P-004) — and a
  /// nutrition map keyed by nutrient code.
  ///
  /// [image] is the bytes of the photo file. TrackCore stores it and the
  /// food comes back with `imageUrl` and `imageSmallUrl`. The food is created
  /// first and the photo is sent second; if the photo cannot be stored the
  /// food is removed again and the error is thrown. See [uploadImage] for
  /// what is accepted.
  ///
  /// [imageUrl], in place of [image], is an `https` link to a photo of the
  /// food that you host. TrackCore keeps the link and returns it as
  /// `Food.imageUrl`; it never fetches it. Passing both throws
  /// [ArgumentError].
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
    Uint8List? image,
    String? imageUrl,
    String? defaultServingId,
  }) async {
    if (image != null && imageUrl != null) {
      throw ArgumentError('Pass an image or an imageUrl, not both');
    }
    if (image != null && image.isEmpty) {
      throw ArgumentError.value(image, 'image', 'The photo is empty');
    }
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
    final food = Food.fromJson(result.body);
    return image == null ? food : _withFirstPhoto(food, image);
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
  /// [image] is the bytes of a new photo file. TrackCore stores it and
  /// deletes the one it replaces. Any other change in the same call is
  /// applied first; the photo is sent second. [imageUrl] is a link to a
  /// photo you host, in place of [image].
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
  /// Given a recipe's id it changes the recipe's [name], [brand] and photo,
  /// and the recipe keeps its id, its ingredients and its nutrition.
  /// [servings] and [defaultServingId] are refused for a recipe
  /// (`400 recipe_not_editable`, naming the one refused) and nothing in that
  /// call is applied. [updateRecipe] is the same call with only what a
  /// recipe takes.
  ///
  /// Throws [ArgumentError] when nothing is passed to change, or when a value
  /// is passed together with the flag that removes it.
  Future<Food> updateCustom(
    String foodId, {
    String? name,
    String? brand,
    bool removeBrand = false,
    Uint8List? image,
    String? imageUrl,
    bool removeImage = false,
    List<CustomServing>? servings,
    String? defaultServingId,
  }) async {
    if (brand != null && removeBrand) {
      throw ArgumentError('Pass a brand or removeBrand, not both');
    }
    _onePhoto(image, imageUrl, removeImage);
    final body = <String, Object?>{
      if (name != null) 'name': name,
      if (brand != null || removeBrand) 'brand': brand,
      if (imageUrl != null || removeImage) 'image_url': imageUrl,
      if (servings != null)
        'servings': servings.map((s) => s.toJson()).toList(growable: false),
      if (defaultServingId != null) 'default_serving_id': defaultServingId,
    };
    return _edit(foodId, body, image,
        'pass a name, a brand, an image, an imageUrl, servings or a defaultServingId');
  }

  /// The edit both kinds of own food share: the JSON changes first, then
  /// the photo.
  Future<Food> _edit(
    String foodId,
    Map<String, Object?> body,
    Uint8List? image,
    String whatToPass,
  ) async {
    if (body.isEmpty && image == null) {
      // Caught here so it fails at the call site and not after a round trip.
      throw ArgumentError('Nothing to change: $whatToPass');
    }
    Food? food;
    if (body.isNotEmpty) {
      final result = await _changing(
        foodId,
        () => _transport.post(
          '/v1/foods/custom/${Uri.encodeComponent(foodId)}',
          method: 'PATCH',
          contentType: 'application/json',
          body: _encode(body),
        ),
      );
      food = Food.fromJson(result.body);
    }
    if (image != null) return uploadImage(foodId, image);
    return food!;
  }

  /// A photo is said one way in one call: a file, a link, or its removal.
  static void _onePhoto(Uint8List? image, String? imageUrl, bool removeImage) {
    if (imageUrl != null && removeImage) {
      throw ArgumentError('Pass an imageUrl or removeImage, not both');
    }
    if (image != null && (imageUrl != null || removeImage)) {
      throw ArgumentError('Pass an image, an imageUrl or removeImage, not two of them');
    }
    if (image != null && image.isEmpty) {
      throw ArgumentError.value(image, 'image', 'The photo is empty');
    }
  }

  /// `PATCH /v1/foods/custom/{food_id}` with a recipe's id — rename a recipe
  /// or change its photo.
  ///
  /// The recipe is renamed in place. Its id does not change, its ingredients
  /// and nutrition are not touched or recomputed, and a favourite or a diary
  /// entry that names it still finds it. So a saved meal is renamed with this
  /// one call, not by creating a new recipe and deleting the old one.
  ///
  /// Only [name], [brand] and the photo can be changed: a recipe's servings
  /// are computed from its ingredients. Pass [removeBrand] to take the brand
  /// off. [image] is the bytes of a new photo file, which TrackCore stores;
  /// [imageUrl] is a link to a photo you host; [removeImage] takes the photo
  /// off.
  ///
  /// Throws [ArgumentError] when nothing is passed to change, or when a value
  /// is passed together with the flag that removes it.
  Future<Food> updateRecipe(
    String foodId, {
    String? name,
    String? brand,
    bool removeBrand = false,
    Uint8List? image,
    String? imageUrl,
    bool removeImage = false,
  }) async {
    if (foodId.isEmpty) {
      throw ArgumentError.value(foodId, 'foodId', 'A food id is required');
    }
    if (brand != null && removeBrand) {
      throw ArgumentError('Pass a brand or removeBrand, not both');
    }
    _onePhoto(image, imageUrl, removeImage);
    final body = <String, Object?>{
      if (name != null) 'name': name,
      if (brand != null || removeBrand) 'brand': brand,
      if (imageUrl != null || removeImage) 'image_url': imageUrl,
    };
    return _edit(foodId, body, image, 'pass a name, a brand, an image or an imageUrl');
  }

  /// `DELETE /v1/foods/custom/{food_id}` — remove one.
  ///
  /// Past diary entries that used it keep working and keep their nutrition: an
  /// entry stores a copy of the food, not a reference (P-002). Deleting only
  /// stops it being logged again. A photo TrackCore stored for the food is
  /// deleted with it.
  Future<DeletionReceipt> deleteCustom(String foodId) async {
    final result = await _changing(
      foodId,
      () => _transport.post(
        '/v1/foods/custom/${Uri.encodeComponent(foodId)}',
        method: 'DELETE',
        contentType: 'application/json',
        body: Uint8List(0),
      ),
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
  ///
  /// [image] is the bytes of the recipe's photo file, which TrackCore stores:
  /// the recipe is created first and the photo is sent second, and if the
  /// photo cannot be stored the recipe is removed again and the error is
  /// thrown. [imageUrl], in place of [image], is an `https` link to a photo
  /// you host; one that is not an `https` link is left out by the server.
  Future<Food> createRecipe({
    required String name,
    required TcDecimal recipeServings,
    required List<RecipeIngredient> ingredients,
    String? brand,
    Uint8List? image,
    String? imageUrl,
    List<String>? directions,
  }) async {
    _onePhoto(image, imageUrl, false);
    final result = await _transport.post(
      '/v1/foods/recipes',
      contentType: 'application/json',
      body: _encode(<String, Object?>{
        'name': name,
        'brand': brand,
        if (imageUrl != null) 'image_url': imageUrl,
        'recipe_servings': recipeServings,
        if (directions != null) 'directions': directions,
        'ingredients':
            ingredients.map((i) => i.toJson()).toList(growable: false),
      }),
    );
    final recipe = Food.fromJson(result.body);
    return image == null ? recipe : _withFirstPhoto(recipe, image);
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
