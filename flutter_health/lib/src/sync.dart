/// Reads the phone's health store and sends what it finds to TrackCore.
library;

// The constructor's names are public and the fields behind them are not.
// ignore_for_file: prefer_initializing_formals

import 'package:trackcore/trackcore.dart';

import 'cursors.dart';
import 'mapping.dart';
import 'plugin_store.dart';
import 'store.dart';
import 'types.dart';

/// Sends one batch of records. `TrackCoreHealthApi.log` is one.
typedef HealthUploader = Future<HealthUploadResult> Function(
  List<HealthRecordInput> records, {
  required String platform,
  required String timezone,
});

/// What a sync did for one type.
final class HealthTypeSync {
  /// Creates a result.
  const HealthTypeSync({
    required this.type,
    this.sent = 0,
    this.accepted = 0,
    this.duplicatesIgnored = 0,
    this.rejections = const <HealthRejection>[],
    this.error,
  });

  /// The type.
  final TrackCoreHealthType type;

  /// Records sent to TrackCore.
  final int sent;

  /// Records stored or corrected.
  final int accepted;

  /// Records TrackCore already had, unchanged.
  final int duplicatesIgnored;

  /// Records TrackCore refused, each with its reason. Its `index` is the
  /// record's place in the batch it was sent in.
  final List<HealthRejection> rejections;

  /// What stopped this type, or null when it synced. A type the user has not
  /// allowed, or one this phone does not have, ends here; the other types
  /// still sync.
  final Object? error;

  /// True when the type was read and sent without an error.
  bool get ok => error == null;
}

/// What one sync did.
final class HealthSyncResult {
  /// Creates a result.
  const HealthSyncResult({required this.types, this.stoppedBy});

  /// One entry per type the sync got to.
  final Map<TrackCoreHealthType, HealthTypeSync> types;

  /// What stopped the whole sync, or null. TrackCore refusing an upload stops
  /// it, because every type after would be refused the same way: no health
  /// entitlement, no agreement on file, no signed-in user, no network.
  final Object? stoppedBy;

  /// True when every type asked for was read and sent.
  bool get ok => stoppedBy == null && types.values.every((t) => t.ok);

  /// Records stored or corrected, over every type.
  int get accepted => types.values.fold(0, (sum, t) => sum + t.accepted);

  /// Records sent, over every type.
  int get sent => types.values.fold(0, (sum, t) => sum + t.sent);
}

/// Syncs Apple Health and Health Connect into TrackCore.
///
/// ```dart
/// final health = TrackCoreHealthSync();
/// if (await health.availability() == HealthAvailability.available) {
///   await health.requestAccess();
///   final result = await health.sync(timezone: 'Europe/London');
/// }
/// ```
///
/// `TrackCore.instance` must be configured and a user initialized first. Call
/// [sync] when the app opens and whenever it comes back to the front: it
/// reads only what is new since the last one, plus a day before it, because
/// a watch can hand the phone data hours late.
final class TrackCoreHealthSync {
  /// Creates a sync.
  ///
  /// With no arguments it sends through `TrackCore.instance` for the user
  /// that was initialized, and reads the phone's own health store.
  ///
  /// [api] and [externalId] are for an app that builds its own
  /// `TrackCoreClient`: pass `client.healthData` and the user it is set to.
  /// [cursors] keeps the time of the last sync; see [HealthSyncCursorStore].
  TrackCoreHealthSync({
    TrackCoreHealthApi? api,
    String? externalId,
    HealthStore? store,
    HealthSyncCursorStore? cursors,
    this.lookback = const Duration(days: 30),
    this.overlap = const Duration(days: 1),
    DateTime Function()? clock,
    HealthUploader? uploader,
  })  : _api = api,
        _externalId = externalId,
        _store = store ?? PluginHealthStore(),
        _cursors = cursors ?? InMemoryHealthSyncCursorStore(),
        _clock = clock ?? DateTime.now,
        _uploader = uploader;

  /// How far back the first sync reads. Health Connect itself hands over no
  /// more than 30 days from before the user allowed access.
  final Duration lookback;

  /// How far before the last sync each sync reads again. Data that reached
  /// the phone late is picked up by it, and what was already stored is
  /// counted as a duplicate.
  final Duration overlap;

  final TrackCoreHealthApi? _api;
  final String? _externalId;
  final HealthStore _store;
  final HealthSyncCursorStore _cursors;
  final DateTime Function() _clock;
  final HealthUploader? _uploader;

  /// The most records one upload carries. TrackCore takes a thousand.
  static const int batchSize = 500;

  /// The most sleeps one upload carries. A sleep holds its stages, so a batch
  /// of them is far larger than a batch of numbers.
  static const int sleepBatchSize = 50;

  /// Whether the health store can be read on this phone.
  Future<HealthAvailability> availability() => _store.availability();

  /// Android only: opens the page where Health Connect is installed or
  /// updated. Call it when [availability] is [HealthAvailability.needsInstall].
  Future<void> openHealthConnectInstall() => _store.openInstall();

  /// Shows the system's permission screen for [types], every type by default.
  ///
  /// True when the user went through it. On an iPhone that does not mean they
  /// allowed anything: Apple never tells an app which types were refused, and
  /// a refused type simply reads as empty. On Android it is true as soon as
  /// one of the types was allowed; [hasAccess] says whether all of them were.
  Future<bool> requestAccess([Set<TrackCoreHealthType>? types]) =>
      _store.requestAccess(types ?? TrackCoreHealthType.values.toSet());

  /// Whether [types] can be read. Null on an iPhone, where Apple does not say.
  Future<bool?> hasAccess([Set<TrackCoreHealthType>? types]) =>
      _store.hasAccess(types ?? TrackCoreHealthType.values.toSet());

  /// Reads what is new in the health store and sends it to TrackCore.
  ///
  /// [timezone] is the phone's IANA zone, such as `Europe/London`. It decides
  /// which day each value counts towards. [types] is every type by default.
  ///
  /// A type that cannot be read does not stop the others: its entry in the
  /// result carries the error. TrackCore refusing an upload stops the sync,
  /// and the result says what refused it. Nothing here throws for either.
  ///
  /// Safe to call as often as you like. A record is stored once however many
  /// times it is sent.
  Future<HealthSyncResult> sync({
    required String timezone,
    Set<TrackCoreHealthType>? types,
  }) async {
    final wanted = TrackCoreHealthType.values.where((t) => types == null || types.contains(t));
    final user = _externalId ?? TrackCore.instance.externalId ?? '';
    final now = _clock().toUtc();
    final earliest = now.subtract(lookback);
    final done = <TrackCoreHealthType, HealthTypeSync>{};
    final workouts = _WorkoutMemo(_store);

    for (final type in wanted) {
      final List<HealthRecordInput> records;
      try {
        final cursor = await _cursors.read(user, type.code);
        var from = cursor == null ? earliest : cursor.toUtc().subtract(overlap);
        if (from.isBefore(earliest)) from = earliest;
        records = await _read(type, from, now, workouts);
      } catch (error) {
        done[type] = HealthTypeSync(type: type, error: error);
        continue;
      }

      var accepted = 0;
      var duplicates = 0;
      final rejections = <HealthRejection>[];
      final size = type.kind == HealthReadKind.sleep ? sleepBatchSize : batchSize;
      try {
        for (var at = 0; at < records.length; at += size) {
          final end = at + size > records.length ? records.length : at + size;
          final result = await _upload(records.sublist(at, end), timezone);
          accepted += result.accepted;
          duplicates += result.duplicatesIgnored;
          rejections.addAll(result.rejections);
        }
      } catch (error) {
        done[type] = HealthTypeSync(
          type: type,
          sent: records.length,
          accepted: accepted,
          duplicatesIgnored: duplicates,
          rejections: rejections,
          error: error,
        );
        return HealthSyncResult(types: done, stoppedBy: error);
      }

      // Only now is the time remembered: a sync that failed part way reads
      // the same stretch again next time.
      await _cursors.write(user, type.code, now);
      done[type] = HealthTypeSync(
        type: type,
        sent: records.length,
        accepted: accepted,
        duplicatesIgnored: duplicates,
        rejections: rejections,
      );
    }
    return HealthSyncResult(types: done);
  }

  Future<List<HealthRecordInput>> _read(
    TrackCoreHealthType type,
    DateTime from,
    DateTime to,
    _WorkoutMemo workouts,
  ) async {
    switch (type.kind) {
      case HealthReadKind.total:
      case HealthReadKind.average:
        final start = quarterHourFloor(from);
        var intervals = await _store.intervals(type, from: start, to: to, step: healthStep);
        if (type == TrackCoreHealthType.distanceWalkingRunning &&
            _store.platform == HealthStorePlatform.healthConnect &&
            intervals.isNotEmpty) {
          // A workout that began before the stretch can still run into it.
          intervals = onFootDistance(intervals, await workouts.quietly(start.subtract(_maxWorkout), to));
        }
        return intervalRecords(type, intervals);
      case HealthReadKind.reading:
        return readingRecords(type, await _store.readings(type, from: from, to: to));
      case HealthReadKind.workout:
        return workoutRecords(await workouts.read(from, to));
      case HealthReadKind.sleep:
        final segments = await _store.sleepSegments(from: from.subtract(maxSleep), to: to);
        return sleepRecords(sleepSessions(segments), from: from);
    }
  }

  Future<HealthUploadResult> _upload(List<HealthRecordInput> records, String timezone) {
    final uploader = _uploader;
    if (uploader != null) {
      return uploader(records, platform: _store.platform.wire, timezone: timezone);
    }
    final api = _api ?? TrackCore.instance.healthData;
    return api.log(records, platform: _store.platform.wire, timezone: timezone);
  }
}

/// The longest a workout may run, the same as the server's bound.
const Duration _maxWorkout = Duration(hours: 48);

/// One sync's workouts, read from the store once.
///
/// Android's distance needs them as well as the workouts themselves do, and
/// every read of the store counts against the app's allowance.
final class _WorkoutMemo {
  _WorkoutMemo(this._store);

  final HealthStore _store;
  DateTime? _from;
  List<HealthWorkoutReading> _list = const [];

  /// Workouts from [from] to [to]. [to] is the sync's own time, the same at
  /// every call.
  Future<List<HealthWorkoutReading>> read(DateTime from, DateTime to) async {
    final had = _from;
    if (had == null || from.isBefore(had)) {
      _list = await _store.workouts(from: from, to: to);
      _from = from;
      return _list;
    }
    // Read from further back than this call asks: only what reaches into it.
    return [
      for (final workout in _list)
        if (workout.end.isAfter(from)) workout,
    ];
  }

  /// The same, with none when they cannot be read: workouts may be refused
  /// where distance is allowed.
  Future<List<HealthWorkoutReading>> quietly(DateTime from, DateTime to) async {
    try {
      return await read(from, to);
    } on Object {
      return const [];
    }
  }
}
