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
    this.updatedAt,
  });

  /// Reads one `GET` or `PUT /v1/profile`.
  factory Profile.fromJson(Map<String, Object?> json) => Profile(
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

  /// Null for an end user who has given nothing yet.
  final String? updatedAt;

  /// `test` or `live`.
  final String environment;
}
