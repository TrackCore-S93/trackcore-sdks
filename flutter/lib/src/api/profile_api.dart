/// `GET` and `PUT /v1/profile` — the end user's nutrition profile.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../http/transport.dart';
import '../json/tc_decimal.dart';
import '../json/tc_json.dart';
import '../models/profile.dart';

/// A sentinel so [TrackCoreProfileApi.set] can tell "not passed" from
/// "passed as null": the first keeps the stored value, the second clears it.
const Object keepProfileValue = _Keep();

final class _Keep {
  const _Keep();
}

/// The profile surface.
///
/// Reached through `TrackCoreClient.profile`; not constructed directly. Needs
/// an end user, like the diary: `setUser` on a server, `setSession` on a
/// device.
///
/// ## A `set` is a patch
///
/// An attribute you do not pass is kept, one passed as `null` is cleared, one
/// passed with a value is set. A screen that asks for height alone calls
/// `set(heightCm: TcDecimal.parse('178'))` and the date of birth survives.
///
/// ## The current weight is not here
///
/// Log it as a `body_mass` health record with `healthData.log`, so a weight
/// typed into the app and a weight synced from a scale are the same fact in
/// the same place. The profile reads it back as [Profile.currentWeightKg]
/// when the customer may see health data.
final class TrackCoreProfileApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreProfileApi(this._transport);

  final TrackCoreTransport _transport;

  /// `GET /v1/profile` — the profile as it stands.
  ///
  /// [timezone] decides which day "today" is for [Profile.age]; omitted means
  /// UTC, which only moves an age by a day at the boundary.
  Future<Profile> get({String? timezone}) async {
    final result = await _transport.get('/v1/profile', query: {
      if (timezone != null) 'timezone': timezone,
    });
    return Profile.fromJson(result.body);
  }

  /// `PUT /v1/profile` — set or change attributes.
  ///
  /// Every parameter defaults to "keep what is stored". Pass `null` to clear
  /// one. [sex] is `male` or `female`; [activityLevel] is `sedentary`,
  /// `light`, `moderate`, `very` or `extra`; [goalKind] is `lose`, `maintain`
  /// or `gain`. Anything else is a `400` naming the field with the accepted
  /// values in `accepted`.
  ///
  /// [onboardingCompleted] `true` marks the app's onboarding flow complete
  /// for this end user, stamping the time; `false` or `null` clears the mark.
  /// Read it back as [Profile.onboarding].
  ///
  /// [currentWeightKg] is the weight the end user typed, in kilograms, stored
  /// to one decimal and dated with today in [timezone] (UTC when not given).
  /// It is kept on the profile, so an onboarding flow can save it without the
  /// health entitlement; `null` clears it. Read it back as
  /// [Profile.currentWeightKg], which reports the newer of this and the
  /// latest `body_mass` health record.
  Future<Profile> set({
    Object? sex = keepProfileValue,
    Object? dateOfBirth = keepProfileValue,
    Object? heightCm = keepProfileValue,
    Object? activityLevel = keepProfileValue,
    Object? goalKind = keepProfileValue,
    Object? targetWeightKg = keepProfileValue,
    Object? currentWeightKg = keepProfileValue,
    Object? onboardingCompleted = keepProfileValue,
    String? timezone,
  }) async {
    final body = <String, Object?>{};
    void put(String key, Object? value, {bool decimal = false}) {
      if (identical(value, keepProfileValue)) return;
      if (value != null && decimal && value is! TcDecimal) {
        throw ArgumentError.value(value, key, 'must be a TcDecimal or null');
      }
      if (value != null && !decimal && value is! String) {
        throw ArgumentError.value(value, key, 'must be a String or null');
      }
      body[key] = value;
    }

    put('sex', sex);
    put('date_of_birth', dateOfBirth);
    put('height_cm', heightCm, decimal: true);
    put('activity_level', activityLevel);
    put('goal_kind', goalKind);
    put('target_weight_kg', targetWeightKg, decimal: true);
    put('current_weight_kg', currentWeightKg, decimal: true);
    if (!identical(onboardingCompleted, keepProfileValue)) {
      if (onboardingCompleted != null && onboardingCompleted is! bool) {
        throw ArgumentError.value(onboardingCompleted, 'onboardingCompleted', 'must be a bool or null');
      }
      body['onboarding_completed'] = onboardingCompleted;
    }

    final result = await _transport.post(
      '/v1/profile',
      method: 'PUT',
      contentType: 'application/json',
      query: timezone == null ? null : {'timezone': timezone},
      body: Uint8List.fromList(utf8.encode(TcJson.encode(body))),
    );
    return Profile.fromJson(result.body);
  }
}
