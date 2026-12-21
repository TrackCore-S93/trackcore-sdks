/// The end user's nutrition plan (`GET /v1/nutrition/plan`).
library;

import '../json/tc_decimal.dart';
import 'health.dart';

/// The macro split as whole percentages of the energy target. They sum to 100.
final class MacroSplit {
  /// Creates a split.
  const MacroSplit({required this.protein, required this.carbohydrate, required this.fat});

  /// Reads the `macro_split` object of a plan.
  factory MacroSplit.fromJson(Map<String, Object?> json) => MacroSplit(
        protein: asInt(json['protein']),
        carbohydrate: asInt(json['carbohydrate']),
        fat: asInt(json['fat']),
      );

  /// Percent of the energy target from protein.
  final int protein;

  /// Percent of the energy target from carbohydrate.
  final int carbohydrate;

  /// Percent of the energy target from fat.
  final int fat;
}

/// One end user's daily targets, worked out by the server from their stored
/// profile and current weight, or what is missing before they can be.
///
/// Every figure the plan could not produce is null, never zero. Reading a
/// plan sets nothing: when the user accepts it, pass [targets],
/// [planVersion] and [inputs] to `diary.setGoal`.
final class NutritionPlan {
  /// Creates a plan.
  const NutritionPlan({
    required this.externalId,
    required this.ready,
    required this.missing,
    required this.energyFloorApplied,
    required this.formulaVersion,
    required this.inputs,
    required this.environment,
    this.bmr,
    this.tdee,
    this.energy,
    this.protein,
    this.carbohydrate,
    this.fat,
    this.dailyEnergyDelta,
    this.macroSplit,
    this.weeklyWeightChangeKg,
    this.estimatedDaysToGoal,
    this.planVersion,
    this.activityMultiplier,
    this.targets,
  });

  /// Reads one `GET /v1/nutrition/plan`.
  factory NutritionPlan.fromJson(Map<String, Object?> json) {
    TcDecimal? figure(String key) {
      final object = json[key];
      return object is Map<String, Object?> ? object['value'] as TcDecimal? : null;
    }

    return NutritionPlan(
      externalId: json['external_id'] as String? ?? '',
      ready: json['ready'] == true,
      missing: [
        for (final item in (json['missing'] as List<Object?>?) ?? const <Object?>[])
          if (item is String) item,
      ],
      bmr: figure('bmr'),
      tdee: figure('tdee'),
      energy: figure('energy'),
      protein: figure('protein'),
      carbohydrate: figure('carbohydrate'),
      fat: figure('fat'),
      dailyEnergyDelta: figure('daily_energy_delta'),
      macroSplit: json['macro_split'] is Map<String, Object?>
          ? MacroSplit.fromJson(json['macro_split']! as Map<String, Object?>)
          : null,
      weeklyWeightChangeKg: json['weekly_weight_change_kg'] as TcDecimal?,
      estimatedDaysToGoal: asIntOrNull(json['estimated_days_to_goal']),
      energyFloorApplied: json['energy_floor_applied'] == true,
      formulaVersion: json['formula_version'] as String? ?? '',
      planVersion: json['plan_version'] as String?,
      activityMultiplier: json['activity_multiplier'] as TcDecimal?,
      targets: json['targets'] as Map<String, Object?>?,
      inputs: (json['inputs'] as Map<String, Object?>?) ?? const <String, Object?>{},
      environment: json['environment'] as String? ?? '',
    );
  }

  /// The end user.
  final String externalId;

  /// False when the profile lacks something the plan needs. The figures are
  /// then null and [missing] says what to ask for.
  final bool ready;

  /// What the plan still needs, in a fixed order: `sex`, `date_of_birth`,
  /// `height_cm`, `current_weight_kg`, `activity_level`, `goal_kind`. Empty
  /// when [ready].
  final List<String> missing;

  /// Basal metabolic rate, whole kcal.
  final TcDecimal? bmr;

  /// Total daily energy expenditure, whole kcal.
  final TcDecimal? tdee;

  /// The daily energy target, whole kcal, after the floor.
  final TcDecimal? energy;

  /// Protein target, whole grams.
  final TcDecimal? protein;

  /// Carbohydrate target, whole grams, total basis.
  final TcDecimal? carbohydrate;

  /// Fat target, whole grams.
  final TcDecimal? fat;

  /// [energy] minus [tdee], signed: the deficit or surplus the plan runs.
  final TcDecimal? dailyEnergyDelta;

  /// The macro split in whole percent, to show beside the grams.
  final MacroSplit? macroSplit;

  /// Kilograms a week the delta implies, signed, to two decimals.
  final TcDecimal? weeklyWeightChangeKg;

  /// Whole days until the target weight at the plan's delta. Null with no
  /// target weight, on a maintained weight, or when the target lies the
  /// other way from the plan.
  final int? estimatedDaysToGoal;

  /// True when the minimum daily energy was used instead of the goal's delta.
  final bool energyFloorApplied;

  /// The BMR formula: `mifflin_st_jeor_v1`, or `custom_bmr_r<n>` when the
  /// app's own BMR formula was used. Empty when nothing was computed.
  final String formulaVersion;

  /// The rules behind the targets: `plan_v1`, or `custom_plan_r<n>` when the
  /// app's own BMR or macro formulas were used. Pass it to `setGoal` as
  /// `formulaVersion`: a goal stored under either name, and not changed by
  /// hand since, is brought up to date when the app's creator changes those
  /// formulas.
  final String? planVersion;

  /// The activity multiplier applied.
  final TcDecimal? activityMultiplier;

  /// The plan as a goal's `targets`, ready for `diary.setGoal`. Null until
  /// [ready].
  final Map<String, Object?>? targets;

  /// What the plan worked from: `sex`, `age`, `height_cm`, `weight_kg`,
  /// `activity_level`, `goal_kind`, `target_weight_kg`, each null when not
  /// known. Pass it to `setGoal` as `inputs`.
  final Map<String, Object?> inputs;

  /// `test` or `live`.
  final String environment;
}
