/// `POST /v1/nutrition/calculate` — BMR and TDEE.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../http/transport.dart';
import '../json/tc_decimal.dart';
import '../json/tc_json.dart';

/// The energy-expenditure calculation.
///
/// Reached through `TrackCoreClient.nutrition`; not constructed directly.
///
/// ## What comes back, and what is deliberately null
///
/// `bmr` and `tdee` are real figures from a published equation — Mifflin-St
/// Jeor with both sex constants, times the standard activity multiplier.
///
/// `energy`, `protein`, `carbohydrate`, `fat` and `estimated_days_to_goal` come
/// back **null**, and the response names them in `undecided_fields`. The
/// deficit per goal, the macro split, whether there is a minimum-calorie floor
/// and the constant behind a predicted date are an open product question: four
/// numbers that land on a screen an end user reads daily and that nothing in
/// the estate can settle.
///
/// A null there says "modelled, nobody has decided it", which is true. A
/// plausible-looking 2180 kcal would say "this is your target", which would be
/// a guess presented as advice.
///
/// To show a user a daily target today, set one with `diary.setGoal` on the
/// client: the customer chooses the numbers and TrackCore stores, versions and
/// serves them.
///
/// ## The mistake this will not make
///
/// `sex` is **required** and the enumeration is closed. The reference app this
/// product replaces applies the female constant to every user because it has no
/// male branch, which is 166 kcal/day low for every male, every day. An
/// unrecognised value is refused with the accepted values named, never
/// defaulted.
final class TrackCoreNutritionApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreNutritionApi(this._transport);

  final TrackCoreTransport _transport;

  /// Computes BMR and TDEE.
  ///
  /// [sex] is `male` or `female`. [activityLevel] is one of `sedentary`,
  /// `light`, `moderate`, `very`, `extra`. Anything else is a `400` whose
  /// envelope carries the accepted values in `accepted`.
  ///
  /// Returned as a map rather than a typed model because five of its fields are
  /// null pending a product decision, and a type with five permanently-null
  /// members would read as a finished shape that it is not.
  Future<Map<String, Object?>> calculate({
    required int age,
    required TcDecimal heightCm,
    required TcDecimal weightKg,
    required String sex,
    required String activityLevel,
    String? goal,
    TcDecimal? goalWeightKg,
  }) async {
    final result = await _transport.post(
      '/v1/nutrition/calculate',
      contentType: 'application/json',
      body: Uint8List.fromList(utf8.encode(TcJson.encode(<String, Object?>{
        'age': age,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'sex': sex,
        'activity_level': activityLevel,
        if (goal != null) 'goal': goal,
        if (goalWeightKg != null) 'goal_weight_kg': goalWeightKg,
      }))),
    );
    return result.body;
  }
}
