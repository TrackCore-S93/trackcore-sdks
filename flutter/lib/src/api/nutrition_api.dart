/// `POST /v1/nutrition/calculate` and `GET /v1/nutrition/plan`.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../http/transport.dart';
import '../json/tc_decimal.dart';
import '../json/tc_json.dart';
import '../models/plan.dart';

/// The energy-expenditure calculation and the end user's nutrition plan.
///
/// Reached through `TrackCoreClient.nutrition`; not constructed directly.
///
/// ## What is computed
///
/// `bmr` and `tdee` are figures from a published equation: Mifflin-St Jeor
/// with both sex constants, times the standard activity multiplier.
///
/// With a goal, the daily targets follow: energy is TDEE plus the goal's
/// delta (`maintain` 0, `lose` -500, `recomposition` -250, `gain` +200 kcal),
/// never under 1200 kcal for a woman or 1500 for a man; protein, carbohydrate
/// and fat are 30 %, 47 % and 23 % of that energy in whole grams; the weekly
/// weight change and the days to a goal weight follow from the delta. The
/// server works all of it out, so the app never does arithmetic on a target.
///
/// ## An app's own formulas
///
/// Those are TrackCore's formulas. The creator of an app can write their own
/// BMR and macro formulas in the TrackCore dashboard, and then the server
/// uses theirs for every call made with that app's keys, with nothing to
/// change in the app. `formulaVersion` and `planVersion` say which were used:
/// `mifflin_st_jeor_v1` and `plan_v1`, or `custom_bmr_r<n>` and
/// `custom_plan_r<n>`. The goal's delta, the minimum energy and the activity
/// multiplier are the same either way.
///
/// [plan] does this for the signed-in end user from their stored profile.
/// [calculate] does it from numbers you pass.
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

  /// `GET /v1/nutrition/plan` — this end user's daily targets, worked out
  /// from their stored profile and current weight.
  ///
  /// A profile that is not complete is not an error: the plan comes back with
  /// [NutritionPlan.ready] false, every figure null, and
  /// [NutritionPlan.missing] naming what to ask for. Reading a plan sets
  /// nothing; when the user accepts it:
  ///
  /// ```dart
  /// final plan = await client.nutrition.plan(timezone: tz);
  /// if (plan.ready) {
  ///   await client.diary.setGoal(
  ///     timezone: tz, targets: plan.targets, formulaVersion: plan.planVersion, inputs: plan.inputs);
  /// }
  /// ```
  ///
  /// [timezone] decides today, for the age; UTC when not given.
  Future<NutritionPlan> plan({String? timezone}) async {
    final result = await _transport.get('/v1/nutrition/plan', query: {
      if (timezone != null) 'timezone': timezone,
    });
    return NutritionPlan.fromJson(result.body);
  }

  /// Computes BMR and TDEE from the numbers passed and, with [goal], the
  /// daily targets.
  ///
  /// [sex] is `male` or `female`. [activityLevel] is one of `sedentary`,
  /// `light`, `moderate`, `very`, `extra`. [goal] is `maintain`, `lose`,
  /// `recomposition` or `gain`. Anything else is a `400` whose envelope
  /// carries the accepted values in `accepted`.
  ///
  /// Returned as the response map: `bmr`, `tdee`, `energy`, `protein`,
  /// `carbohydrate`, `fat`, `daily_energy_delta` (each `{value, unit}`),
  /// `macro_split`, `weekly_weight_change_kg`, `estimated_days_to_goal`.
  /// Without a [goal] the targets are null and named in `undecided_fields`.
  ///
  /// [age] is whole years, 13 to 130. Outside that is a
  /// `TrackCoreApiException` with code `invalid_request` naming `age`.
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
