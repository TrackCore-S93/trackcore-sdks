/// What this package needs from the phone's health store, and nothing else.
///
/// The sync is written against these few types, so it can be tested without
/// a phone, and so the plugin that reads the store can change without the
/// sync changing.
library;

import 'types.dart';

/// The health store on this phone.
enum HealthStorePlatform {
  /// Apple Health, on an iPhone.
  healthKit('healthkit'),

  /// Health Connect, on Android.
  healthConnect('health_connect');

  const HealthStorePlatform(this.wire);

  /// The `platform` TrackCore stores with each record.
  final String wire;
}

/// Whether the health store can be read on this phone.
enum HealthAvailability {
  /// It can.
  available,

  /// Android only: Health Connect has to be installed or updated first.
  /// `TrackCoreHealthSync.openHealthConnectInstall` takes the user there.
  needsInstall,

  /// This phone has no health store this package can read.
  unavailable,
}

/// One figure for one stretch of time: a quarter-hour total or average.
final class HealthInterval {
  /// Creates a figure.
  const HealthInterval({required this.start, required this.end, required this.value});

  /// When the stretch began.
  final DateTime start;

  /// When it ended.
  final DateTime end;

  /// The total or the average, in TrackCore's unit for the type: a count,
  /// `kcal`, `m`, `ml` or `bpm`.
  final num value;
}

/// One reading: a weight, a height, a resting heart rate.
final class HealthReading {
  /// Creates a reading.
  const HealthReading({
    required this.id,
    required this.at,
    required this.value,
    this.sourceApp,
    this.device,
  });

  /// The store's own id for the reading.
  final String id;

  /// When it was taken.
  final DateTime at;

  /// The value, in TrackCore's unit for the type: `kg`, `m` or `bpm`.
  final num value;

  /// The app that wrote it.
  final String? sourceApp;

  /// The device that measured it.
  final String? device;
}

/// One workout.
final class HealthWorkoutReading {
  /// Creates a workout.
  const HealthWorkoutReading({
    required this.id,
    required this.start,
    required this.end,
    required this.activity,
    this.energyKcal,
    this.distanceM,
    this.sourceApp,
    this.device,
  });

  /// The store's own id for the workout.
  final String id;

  /// When it began.
  final DateTime start;

  /// When it ended.
  final DateTime end;

  /// The store's name for what was done, such as `RUNNING`.
  final String activity;

  /// Energy burned, in kcal, when the store has it.
  final num? energyKcal;

  /// Distance covered, in metres, when the store has it.
  final num? distanceM;

  /// The app that wrote it.
  final String? sourceApp;

  /// The device that recorded it.
  final String? device;
}

/// One stretch of sleep in one stage, as the store holds it.
final class HealthSleepSegment {
  /// Creates a stretch.
  const HealthSleepSegment({
    required this.stage,
    required this.start,
    required this.end,
    this.sourceApp,
    this.device,
  });

  /// A TrackCore stage: `in_bed`, `awake`, `asleep`, `light`, `deep`, `rem`,
  /// `out_of_bed` or `unknown`.
  final String stage;

  /// When the stretch began.
  final DateTime start;

  /// When it ended.
  final DateTime end;

  /// The app that wrote it.
  final String? sourceApp;

  /// The device that recorded it.
  final String? device;
}

/// The phone's health store.
///
/// The default reads Apple Health and Health Connect through the `health`
/// plugin. Pass another to `TrackCoreHealthSync` to read from somewhere else
/// or to test.
abstract interface class HealthStore {
  /// Which store this is.
  HealthStorePlatform get platform;

  /// Whether it can be read.
  Future<HealthAvailability> availability();

  /// Android only: opens the store page where Health Connect is installed or
  /// updated. Does nothing on an iPhone.
  Future<void> openInstall();

  /// Shows the system's permission screen for [types]. True when the user
  /// went through it. On an iPhone that is not a promise that reading was
  /// allowed: Apple does not tell an app which types the user refused.
  Future<bool> requestAccess(Set<TrackCoreHealthType> types);

  /// Whether [types] can be read. Null on an iPhone, where Apple does not say.
  Future<bool?> hasAccess(Set<TrackCoreHealthType> types);

  /// Totals or averages of [type], one per [step], from [from] to [to].
  /// [from] is the edge the stretches are counted from. Stretches with no
  /// data are left out.
  Future<List<HealthInterval>> intervals(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
    required Duration step,
  });

  /// Every reading of [type] from [from] to [to].
  Future<List<HealthReading>> readings(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
  });

  /// Every workout that began from [from] to [to].
  Future<List<HealthWorkoutReading>> workouts({required DateTime from, required DateTime to});

  /// Every stretch of sleep that began from [from] to [to].
  Future<List<HealthSleepSegment>> sleepSegments({required DateTime from, required DateTime to});
}
