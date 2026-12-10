/// Health sync on `TrackCore.instance`.
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:trackcore/trackcore.dart';

import 'cursors.dart';
import 'store.dart';
import 'sync.dart';
import 'types.dart';

final class _Settings {
  const _Settings({this.cursors, this.lookback = const Duration(days: 30), this.overlap = const Duration(days: 1)});
  final HealthSyncCursorStore? cursors;
  final Duration lookback;
  final Duration overlap;
}

final Expando<_Settings> _settings = Expando<_Settings>('trackcore_health.settings');
final Expando<TrackCoreHealthSync> _healthKit = Expando<TrackCoreHealthSync>('trackcore_health.healthKit');
final Expando<TrackCoreHealthSync> _healthConnect = Expando<TrackCoreHealthSync>('trackcore_health.healthConnect');

/// Puts health sync where everything else is: on `TrackCore.instance`.
///
/// ```dart
/// // On an iPhone
/// await TrackCore.instance.healthKit.requestAccess();
/// await TrackCore.instance.healthKit.sync(timezone: 'Europe/London');
///
/// // On Android
/// if (await TrackCore.instance.healthConnect.hasAccess() != true) {
///   await TrackCore.instance.healthConnect.requestAccess();
/// }
/// await TrackCore.instance.healthConnect.sync(timezone: 'Europe/London');
/// ```
///
/// The app holds no object of its own. Each is the same object wherever it is
/// called from, so it remembers how far the last sync read.
extension TrackCoreHealthSyncAccess on TrackCore {
  /// Apple Health, on an iPhone. On any other phone it is there and reports
  /// itself unavailable: `availability()` says so, access is never given, and
  /// a sync sends nothing.
  TrackCoreHealthSync get healthKit =>
      _healthKit[this] ??= _build(HealthStorePlatform.healthKit, defaultTargetPlatform == TargetPlatform.iOS);

  /// Health Connect, on Android. On any other phone it is there and reports
  /// itself unavailable, as [healthKit] does.
  TrackCoreHealthSync get healthConnect => _healthConnect[this] ??=
      _build(HealthStorePlatform.healthConnect, defaultTargetPlatform == TargetPlatform.android);

  /// Sets how the health sync behaves. Optional, and called once, before the
  /// first sync: after `configure` is a good place.
  ///
  /// [cursors] keeps the time of the last sync across launches; see
  /// [HealthSyncCursorStore]. [lookback] is how far back the first sync
  /// reads, and [overlap] how far before the last sync each one reads again.
  void configureHealthSync({
    HealthSyncCursorStore? cursors,
    Duration lookback = const Duration(days: 30),
    Duration overlap = const Duration(days: 1),
  }) {
    _settings[this] = _Settings(cursors: cursors, lookback: lookback, overlap: overlap);
    _healthKit[this] = null;
    _healthConnect[this] = null;
  }

  TrackCoreHealthSync _build(HealthStorePlatform platform, bool here) {
    final settings = _settings[this] ?? const _Settings();
    return TrackCoreHealthSync(
      // On its own phone, the phone's own store. Anywhere else, none.
      store: here ? null : AbsentHealthStore(platform),
      cursors: settings.cursors,
      lookback: settings.lookback,
      overlap: settings.overlap,
    );
  }
}

/// The health store of the other platform: not on this phone. It says it is
/// unavailable, gives no access, and refuses every read.
final class AbsentHealthStore implements HealthStore {
  /// The store of [platform], on a phone that does not have it.
  const AbsentHealthStore(this.platform);

  @override
  final HealthStorePlatform platform;

  StateError get _absent => StateError(
        platform == HealthStorePlatform.healthKit
            ? 'Apple Health is not on this phone. Use TrackCore.instance.healthConnect on Android.'
            : 'Health Connect is not on this phone. Use TrackCore.instance.healthKit on an iPhone.',
      );

  @override
  Future<HealthAvailability> availability() async => HealthAvailability.unavailable;

  @override
  Future<void> openInstall() async {}

  @override
  Future<bool> requestAccess(Set<TrackCoreHealthType> types) async => false;

  @override
  Future<bool?> hasAccess(Set<TrackCoreHealthType> types) async => false;

  @override
  Future<List<HealthInterval>> intervals(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
    required Duration step,
  }) async =>
      throw _absent;

  @override
  Future<List<HealthReading>> readings(TrackCoreHealthType type, {required DateTime from, required DateTime to}) async =>
      throw _absent;

  @override
  Future<List<HealthWorkoutReading>> workouts({required DateTime from, required DateTime to}) async => throw _absent;

  @override
  Future<List<HealthSleepSegment>> sleepSegments({required DateTime from, required DateTime to}) async =>
      throw _absent;
}
