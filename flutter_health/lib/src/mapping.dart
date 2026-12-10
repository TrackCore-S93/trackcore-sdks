/// Turns what the health store holds into the records TrackCore takes.
///
/// Nothing here touches the phone or the network, so every rule in it can be
/// tested as a plain function.
library;

import 'package:trackcore/trackcore.dart';

import 'store.dart';
import 'types.dart';

/// The length of the stretches a total or an average is read in.
///
/// A quarter of an hour, counted from the hour in UTC, is the longest stretch
/// that starts on a local midnight in every time zone, the ones at +5:30 and
/// +5:45 included. A day's figure is then the same wherever the phone was
/// when it synced, and a stretch sent again after the phone has travelled
/// replaces the one stored instead of sitting half over it.
const Duration healthStep = Duration(minutes: 15);

/// The id every quarter-hour record is sent with. A record is identified by
/// its type, this id and its start, so a stretch read again with a new figure
/// (a watch that synced late) corrects the stored one.
const String intervalRecordId = 'q15';

/// The longest one sleep may run, the same as the server's bound.
const Duration maxSleep = Duration(hours: 24);

/// The start of the quarter-hour [at] falls in, in UTC.
DateTime quarterHourFloor(DateTime at) {
  final utc = at.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day, utc.hour, utc.minute - utc.minute % 15);
}

/// An instant as TrackCore reads it.
String instant(DateTime at) => at.toUtc().toIso8601String();

/// A number as an exact decimal with at most [places] after the point and no
/// trailing zeros. A count of steps goes through with `places: 0`.
TcDecimal decimalOf(num value, int places) {
  var text = value.toStringAsFixed(places);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  if (text == '-0') text = '0';
  return TcDecimal.parse(text);
}

int _places(TrackCoreHealthType type) => switch (type) {
      TrackCoreHealthType.steps => 0,
      TrackCoreHealthType.height => 4,
      TrackCoreHealthType.bodyMass => 3,
      TrackCoreHealthType.activeEnergyBurned || TrackCoreHealthType.distanceWalkingRunning => 2,
      _ => 1,
    };

HealthSource _source(String nativeType, String? sourceApp, String? device) =>
    HealthSource(nativeType: nativeType, sourceApp: _blankAsNull(sourceApp), device: _blankAsNull(device));

String? _blankAsNull(String? text) => text == null || text.trim().isEmpty ? null : text;

/// Quarter-hour totals or averages as records.
///
/// A stretch that is not a whole quarter-hour counted from the hour is left
/// out: it would be stored beside the proper ones and counted twice.
List<HealthRecordInput> intervalRecords(TrackCoreHealthType type, List<HealthInterval> intervals) {
  final records = <HealthRecordInput>[];
  for (final interval in intervals) {
    final start = interval.start.toUtc();
    if (start != quarterHourFloor(start) || !interval.value.isFinite || interval.value < 0) continue;
    records.add(HealthRecordInput(
      type: type.code,
      value: decimalOf(interval.value, _places(type)),
      startAt: instant(start),
      endAt: instant(start.add(healthStep)),
      recordId: intervalRecordId,
    ));
  }
  return records;
}

/// Activities nobody does on foot, by a word of their TrackCore name:
/// `cycling` covers `cycling_stationary` and `hand_cycling`. The distance of
/// one is not walking or running distance.
const List<String> _notOnFoot = <String>[
  'cycling',
  'swimming',
  'rowing',
  'skiing',
  'snowboarding',
  'skating',
  'ice_skating',
  'paddling',
  'paddle',
  'kayaking',
  'sailing',
  'surfing',
  'wheelchair',
  'scuba_diving',
  'water_polo',
  'paragliding',
  'elliptical',
];

/// Whether an activity, by the store's name for it, is done on foot.
bool onFoot(String activity) {
  final padded = '_${activitySlug(activity)}_';
  return !_notOnFoot.any((name) => padded.contains('_${name}_'));
}

/// Distance with the workouts nobody did on foot taken out.
///
/// Health Connect has one distance for every way of moving, so a bike ride's
/// kilometres sit in the same total as a walk's. TrackCore's type is walking
/// and running distance, as Apple Health's is. Each ride, swim or row has its
/// own distance, recorded by its own app, and that is taken out of the
/// stretches it ran over, in proportion to the time it spent in each. A
/// stretch left with nothing is left out: it holds no walking.
///
/// A run or a hike is on foot and stays in, as it does in Apple Health.
List<HealthInterval> onFootDistance(List<HealthInterval> intervals, List<HealthWorkoutReading> workouts) {
  final rides = [
    for (final workout in workouts)
      if (!onFoot(workout.activity) && (workout.distanceM ?? 0) > 0 && workout.end.isAfter(workout.start)) workout,
  ];
  if (rides.isEmpty) return List.of(intervals);
  final out = <HealthInterval>[];
  for (final interval in intervals) {
    var value = interval.value.toDouble();
    for (final ride in rides) {
      final from = interval.start.isAfter(ride.start) ? interval.start : ride.start;
      final to = interval.end.isBefore(ride.end) ? interval.end : ride.end;
      final shared = to.difference(from).inMicroseconds;
      if (shared <= 0) continue;
      value -= ride.distanceM! * shared / ride.end.difference(ride.start).inMicroseconds;
    }
    // Under half a centimetre is the arithmetic's remainder, not a walk.
    if (value >= 0.005) out.add(HealthInterval(start: interval.start, end: interval.end, value: value));
  }
  return out;
}

/// Single readings as records, each under the store's own id.
List<HealthRecordInput> readingRecords(TrackCoreHealthType type, List<HealthReading> readings) => [
      for (final reading in readings)
        if (reading.value.isFinite)
          HealthRecordInput(
            type: type.code,
            value: decimalOf(reading.value, _places(type)),
            startAt: instant(reading.at),
            recordId: _blankAsNull(reading.id),
            source: _source(type.code, reading.sourceApp, reading.device),
          ),
    ];

/// The store's names for an activity that TrackCore writes another way.
const Map<String, String> _activityNames = <String, String>{
  'BIKING': 'cycling',
  'BIKING_STATIONARY': 'cycling_stationary',
  'HIGH_INTENSITY_INTERVAL_TRAINING': 'hiit',
  'TRADITIONAL_STRENGTH_TRAINING': 'strength_training',
  'HOCKEY': 'hockey',
};

final RegExp _slug = RegExp(r'^[a-z][a-z0-9_]{0,62}$');

/// The store's name for an activity as a TrackCore slug: `RUNNING` is
/// `running`, `BIKING` is `cycling`. A name that cannot be one is `other`.
String activitySlug(String name) {
  final slug = _activityNames[name] ?? name.trim().toLowerCase();
  return _slug.hasMatch(slug) ? slug : 'other';
}

/// Workouts as records. A workout with no length is left out: it cannot be
/// stored, and the store would hand it back on every sync.
List<HealthRecordInput> workoutRecords(List<HealthWorkoutReading> workouts) => [
      for (final workout in workouts)
        if (workout.end.isAfter(workout.start))
          HealthRecordInput.workout(
            startAt: instant(workout.start),
            endAt: instant(workout.end),
            recordId: _blankAsNull(workout.id),
            workout: HealthWorkout(
              activity: activitySlug(workout.activity),
              energyKcal: _positive(workout.energyKcal, 2),
              distanceM: _positive(workout.distanceM, 2),
            ),
            source: _source('workout', workout.sourceApp, workout.device),
          ),
    ];

TcDecimal? _positive(num? value, int places) =>
    value == null || !value.isFinite || value < 0 ? null : decimalOf(value, places);

/// One sleep, put together from the store's stretches.
final class SleepSession {
  SleepSession._(this.sourceApp, this.device, HealthSleepSegment first)
      : start = first.start,
        end = first.end,
        segments = <HealthSleepSegment>[first];

  /// The app that wrote the stretches.
  final String? sourceApp;

  /// The device that recorded them.
  final String? device;

  /// When the first stretch began.
  DateTime start;

  /// When the last one ended.
  DateTime end;

  /// The stretches, in the order they began.
  final List<HealthSleepSegment> segments;
}

/// Puts stretches of sleep together into sleeps.
///
/// Apple Health holds no sleep as such: it holds a stretch per stage, and a
/// night is the run of them. Health Connect holds the sleep and its stages
/// as separate things. Both come out of the store as stretches, and this is
/// the one place they become sleeps.
///
/// Stretches from one source belong to one sleep while each begins within
/// [gap] of the end of what came before, and while the sleep stays under
/// [maxSleep]. Stretches from another source are another sleep: a phone and a
/// watch each describing the night are two accounts of it, and the server
/// counts the fuller one, not both.
List<SleepSession> sleepSessions(
  List<HealthSleepSegment> segments, {
  Duration gap = const Duration(hours: 1),
}) {
  final bySource = <String, List<HealthSleepSegment>>{};
  for (final segment in segments) {
    if (!segment.end.isAfter(segment.start)) continue;
    bySource.putIfAbsent('${segment.sourceApp ?? ''}|${segment.device ?? ''}', () => []).add(segment);
  }

  final sessions = <SleepSession>[];
  for (final own in bySource.values) {
    own.sort((a, b) => a.start.compareTo(b.start));
    SleepSession? current;
    for (final segment in own) {
      final end = current == null || segment.end.isAfter(current.end) ? segment.end : current.end;
      if (current == null ||
          segment.start.isAfter(current.end.add(gap)) ||
          end.difference(current.start) > maxSleep) {
        current = SleepSession._(_blankAsNull(segment.sourceApp), _blankAsNull(segment.device), segment);
        sessions.add(current);
        continue;
      }
      current.segments.add(segment);
      current.end = end;
    }
  }
  sessions.sort((a, b) => a.start.compareTo(b.start));
  return sessions;
}

/// Sleeps as records.
///
/// Only a sleep that began at or after [from] is sent. The store is read from
/// a day before [from], so a sleep that began before it is seen whole and
/// left for the sync that covered it; cut off at [from] it would be sent as a
/// second, shorter sleep beside the stored one.
///
/// A sleep is identified by its source and its start, so the same night read
/// again once it has ended corrects the stored one.
List<HealthRecordInput> sleepRecords(List<SleepSession> sessions, {required DateTime from}) => [
      for (final session in sessions)
        if (!session.start.isBefore(from))
          HealthRecordInput.sleep(
            startAt: instant(session.start),
            endAt: instant(session.end),
            recordId: _sleepId(session),
            sleep: HealthSleep(stages: [
              for (final segment in session.segments)
                HealthSleepStage(
                  stage: segment.stage,
                  startAt: instant(segment.start),
                  endAt: instant(segment.end),
                ),
            ]),
            source: _source('sleep', session.sourceApp, session.device),
          ),
    ];

String _sleepId(SleepSession session) {
  final id = 'sleep|${session.sourceApp ?? ''}|${session.device ?? ''}';
  return id.length <= 255 ? id : id.substring(0, 255);
}
