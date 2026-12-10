/// The phone's health store, read through the `health` plugin.
library;

import 'dart:io' show Platform;

import 'package:health/health.dart';

import 'store.dart';
import 'types.dart';

/// Apple Health on an iPhone and Health Connect on Android.
final class PluginHealthStore implements HealthStore {
  /// Creates a reader over the `health` plugin.
  PluginHealthStore({Health? health}) : _health = health ?? Health();

  final Health _health;
  bool _configured = false;

  bool get _android => Platform.isAndroid;

  /// The app that wrote a point. Apple Health gives its bundle id as the
  /// source id. Health Connect leaves the id empty and gives the package in
  /// the name.
  String? _sourceApp(HealthDataPoint point) {
    if (point.sourceId.isNotEmpty) return point.sourceId;
    return point.sourceName.isEmpty ? null : point.sourceName;
  }

  @override
  HealthStorePlatform get platform =>
      _android ? HealthStorePlatform.healthConnect : HealthStorePlatform.healthKit;

  Future<void> _ready() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  @override
  Future<HealthAvailability> availability() async {
    if (!Platform.isAndroid && !Platform.isIOS) return HealthAvailability.unavailable;
    if (!_android) return HealthAvailability.available;
    return switch (await _health.getHealthConnectSdkStatus()) {
      HealthConnectSdkStatus.sdkAvailable => HealthAvailability.available,
      HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired => HealthAvailability.needsInstall,
      _ => HealthAvailability.unavailable,
    };
  }

  @override
  Future<void> openInstall() => _health.installHealthConnect();

  @override
  Future<bool> requestAccess(Set<TrackCoreHealthType> types) async {
    await _ready();
    final asked = _nativeTypes(types);
    final detail = _workoutDetail(types, asked);
    if (detail.isEmpty) return _health.requestAuthorization(asked);
    try {
      await _health.requestAuthorization([...asked, ...detail]);
    } on Object {
      // An app whose manifest does not declare a detail permission cannot ask
      // for it. The types themselves are still asked for.
      return _health.requestAuthorization(asked);
    }
    // The answer is about the types asked for, as it is without the detail:
    // true once any of them was allowed. Allowing only a workout's detail is
    // not allowing workouts.
    for (final type in asked) {
      if (await _health.hasPermissions([type]) ?? false) return true;
    }
    return false;
  }

  /// What a workout's energy and distance are read from on Android. Health
  /// Connect keeps them as records of their own beside the session, each
  /// behind its own permission. They are asked for with workouts and never
  /// required: a workout syncs without them, and carries no energy or
  /// distance. Apple Health keeps both inside the workout.
  List<HealthDataType> _workoutDetail(Set<TrackCoreHealthType> types, List<HealthDataType> asked) {
    if (!_android || !types.contains(TrackCoreHealthType.workout)) return const [];
    return [
      for (final type in const [
        HealthDataType.ACTIVE_ENERGY_BURNED,
        HealthDataType.TOTAL_CALORIES_BURNED,
        HealthDataType.DISTANCE_DELTA,
      ])
        if (!asked.contains(type)) type,
    ];
  }

  @override
  Future<bool?> hasAccess(Set<TrackCoreHealthType> types) async {
    // Apple does not tell an app whether reading was allowed, and the plugin's
    // answer on an iPhone is about writing, which this package never does.
    if (!_android) return null;
    await _ready();
    return _health.hasPermissions(_nativeTypes(types));
  }

  @override
  Future<List<HealthInterval>> intervals(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
    required Duration step,
  }) async {
    await _ready();
    final points = await _health.getHealthIntervalDataFromTypes(
      startDate: from,
      endDate: to,
      types: [_single(type)],
      interval: step.inSeconds,
    );
    return [
      for (final point in points)
        if (point.value case NumericHealthValue(:final numericValue))
          HealthInterval(
            start: point.dateFrom,
            end: point.dateTo,
            value: _toTrackCoreUnit(type, numericValue),
          ),
    ];
  }

  @override
  Future<List<HealthReading>> readings(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
  }) async {
    await _ready();
    final points = await _health.getHealthDataFromTypes(types: [_single(type)], startTime: from, endTime: to);
    return [
      for (final point in points)
        if (point.value case NumericHealthValue(:final numericValue))
          HealthReading(
            id: point.uuid,
            at: point.dateFrom,
            value: _toTrackCoreUnit(type, numericValue),
            sourceApp: _sourceApp(point),
            device: point.deviceModel,
          ),
    ];
  }

  @override
  Future<List<HealthWorkoutReading>> workouts({required DateTime from, required DateTime to}) async {
    await _ready();
    final points = await _health.getHealthDataFromTypes(
      types: const [HealthDataType.WORKOUT],
      startTime: from,
      endTime: to,
    );
    final workouts = <HealthWorkoutReading>[];
    for (final point in points) {
      final workout = point.value;
      if (workout is! WorkoutHealthValue) continue;
      // The plugin reports kilocalories and metres on both platforms, and
      // says so in the unit beside each figure. A figure in any other unit is
      // left out, not passed on as if it were one.
      final num? recorded =
          workout.totalEnergyBurnedUnit == HealthDataUnit.KILOCALORIE ? workout.totalEnergyBurned : null;
      workouts.add(
        HealthWorkoutReading(
          id: point.uuid,
          start: point.dateFrom,
          end: point.dateTo,
          activity: workout.workoutActivityType.name,
          energyKcal: _android ? await _activeEnergy(point) ?? recorded : recorded,
          distanceM: workout.totalDistanceUnit == HealthDataUnit.METER ? workout.totalDistance : null,
          sourceApp: _sourceApp(point),
          device: point.deviceModel,
        ),
      );
    }
    return workouts;
  }

  /// The active energy the workout's own app recorded over it on Android.
  ///
  /// Apple Health's figure for a workout is its active energy. On Android the
  /// plugin gives the total, resting energy included, so the active energy is
  /// read here and the total stands only where the app recorded no other.
  /// Null without permission, or with none recorded.
  Future<num?> _activeEnergy(HealthDataPoint workout) async {
    try {
      final points = await _health.getHealthDataFromTypes(
        types: const [HealthDataType.ACTIVE_ENERGY_BURNED],
        startTime: workout.dateFrom,
        endTime: workout.dateTo,
      );
      num total = 0;
      for (final point in points) {
        // Only the workout's own app. Another app's count of the same stretch
        // would count it twice.
        if (point.sourceName != workout.sourceName) continue;
        if (point.value case NumericHealthValue(:final numericValue)) total += numericValue;
      }
      return total > 0 ? total : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<List<HealthSleepSegment>> sleepSegments({required DateTime from, required DateTime to}) async {
    await _ready();
    final stages = _android ? _androidSleep : _iosSleep;
    final points = await _health.getHealthDataFromTypes(
      types: stages.keys.toList(growable: false),
      startTime: from,
      endTime: to,
    );
    return [
      for (final point in points)
        if (stages[point.type] case final String stage)
          HealthSleepSegment(
            stage: stage,
            start: point.dateFrom,
            end: point.dateTo,
            sourceApp: _sourceApp(point),
            device: point.deviceModel,
          ),
    ];
  }

  /// Apple Health holds a stretch per stage, and `in bed` beside them.
  static const Map<HealthDataType, String> _iosSleep = <HealthDataType, String>{
    HealthDataType.SLEEP_IN_BED: 'in_bed',
    HealthDataType.SLEEP_ASLEEP: 'asleep',
    HealthDataType.SLEEP_AWAKE: 'awake',
    HealthDataType.SLEEP_LIGHT: 'light',
    HealthDataType.SLEEP_DEEP: 'deep',
    HealthDataType.SLEEP_REM: 'rem',
  };

  /// Health Connect holds the sleep itself, which is the time in bed, and
  /// its stages.
  static const Map<HealthDataType, String> _androidSleep = <HealthDataType, String>{
    HealthDataType.SLEEP_SESSION: 'in_bed',
    HealthDataType.SLEEP_ASLEEP: 'asleep',
    HealthDataType.SLEEP_AWAKE: 'awake',
    HealthDataType.SLEEP_AWAKE_IN_BED: 'awake',
    HealthDataType.SLEEP_LIGHT: 'light',
    HealthDataType.SLEEP_DEEP: 'deep',
    HealthDataType.SLEEP_REM: 'rem',
    HealthDataType.SLEEP_OUT_OF_BED: 'out_of_bed',
    HealthDataType.SLEEP_UNKNOWN: 'unknown',
  };

  HealthDataType _single(TrackCoreHealthType type) => switch (type) {
        TrackCoreHealthType.steps => HealthDataType.STEPS,
        TrackCoreHealthType.heartRate => HealthDataType.HEART_RATE,
        TrackCoreHealthType.restingHeartRate => HealthDataType.RESTING_HEART_RATE,
        TrackCoreHealthType.activeEnergyBurned => HealthDataType.ACTIVE_ENERGY_BURNED,
        // Health Connect has one distance for every way of moving. Apple
        // Health keeps walking and running apart from cycling and swimming.
        TrackCoreHealthType.distanceWalkingRunning =>
          _android ? HealthDataType.DISTANCE_DELTA : HealthDataType.DISTANCE_WALKING_RUNNING,
        TrackCoreHealthType.bodyMass => HealthDataType.WEIGHT,
        TrackCoreHealthType.height => HealthDataType.HEIGHT,
        TrackCoreHealthType.water => HealthDataType.WATER,
        TrackCoreHealthType.workout => HealthDataType.WORKOUT,
        TrackCoreHealthType.sleep => throw ArgumentError('sleep is read as its stages'),
      };

  List<HealthDataType> _nativeTypes(Set<TrackCoreHealthType> types) => [
        for (final type in types)
          if (type == TrackCoreHealthType.sleep)
            ...(_android ? _androidSleep : _iosSleep).keys
          else
            _single(type),
      ];

  /// The plugin reads water in litres; TrackCore stores millilitres. Every
  /// other type already comes in TrackCore's unit.
  num _toTrackCoreUnit(TrackCoreHealthType type, num value) =>
      type == TrackCoreHealthType.water ? value * 1000 : value;
}
