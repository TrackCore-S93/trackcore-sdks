/// The end user's nutrition profile (migration 0019).
library;

import '../json/tc_decimal.dart';
import 'health.dart';

/// The profile as it stands. Every attribute is null until given.
final class Profile {
  /// Creates a profile.
  const Profile({
    required this.externalId,
    required this.environment,
    this.sex,
    this.dateOfBirth,
    this.age,
    this.heightCm,
    this.activityLevel,
    this.goalKind,
    this.targetWeightKg,
    this.currentWeightKg,
    this.onboarding = const ProfileOnboarding(completed: false, missing: []),
    this.updatedAt,
  });

  /// Reads one `GET` or `PUT /v1/profile`.
  factory Profile.fromJson(Map<String, Object?> json) => Profile(
        onboarding: json['onboarding'] is Map<String, Object?>
            ? ProfileOnboarding.fromJson(json['onboarding']! as Map<String, Object?>)
            : const ProfileOnboarding(completed: false, missing: []),
        externalId: json['external_id'] as String? ?? '',
        sex: json['sex'] as String?,
        dateOfBirth: json['date_of_birth'] as String?,
        age: asIntOrNull(json['age']),
        heightCm: json['height_cm'] as TcDecimal?,
        activityLevel: json['activity_level'] as String?,
        goalKind: json['goal_kind'] as String?,
        targetWeightKg: json['target_weight_kg'] as TcDecimal?,
        currentWeightKg: json['current_weight_kg'] is Map<String, Object?>
            ? DayWeight.fromJson(json['current_weight_kg']! as Map<String, Object?>)
            : null,
        updatedAt: json['updated_at'] as String?,
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// `male` or `female`.
  final String? sex;

  /// `YYYY-MM-DD`.
  final String? dateOfBirth;

  /// Whole years from [dateOfBirth], or null without one.
  final int? age;

  /// Centimetres, to one decimal.
  final TcDecimal? heightCm;

  /// `sedentary`, `light`, `moderate`, `very` or `extra`.
  final String? activityLevel;

  /// `lose`, `maintain` or `gain`.
  final String? goalKind;

  /// Kilograms, to one decimal.
  final TcDecimal? targetWeightKg;

  /// The newest `body_mass` health record. Null when none exists, and null
  /// whatever exists unless the customer holds `health.sync` and has a DPA on
  /// file: it is health data and the same two gates apply.
  final DayWeight? currentWeightKg;

  /// The onboarding checker: the app's own mark, and which attributes the
  /// flow asks for are still not given.
  final ProfileOnboarding onboarding;

  /// Null for an end user who has given nothing yet.
  final String? updatedAt;

  /// `test` or `live`.
  final String environment;
}

/// What an app reads on launch: whether it marked its onboarding flow
/// complete for this end user, when, and which of the attributes the flow
/// asks for are still not given. [missing] is reported whether or not the
/// flow was marked complete, so an app can resume at the right screen.
final class ProfileOnboarding {
  /// Creates the checker.
  const ProfileOnboarding({
    required this.completed,
    required this.missing,
    this.completedAt,
  });

  /// Reads the `onboarding` object of a profile.
  factory ProfileOnboarding.fromJson(Map<String, Object?> json) => ProfileOnboarding(
        completed: json['completed'] == true,
        completedAt: json['completed_at'] as String?,
        missing: [
          for (final item in (json['missing'] as List<Object?>?) ?? const <Object?>[])
            if (item is String) item,
        ],
      );

  /// Whether the app marked the flow complete (`profile.set(onboardingCompleted: true)`).
  final bool completed;

  /// When it did, RFC 3339, or null.
  final String? completedAt;

  /// The profile attributes still null: `sex`, `date_of_birth`, `height_cm`,
  /// `activity_level`, `goal_kind`, `target_weight_kg`, in that order.
  final List<String> missing;
}
