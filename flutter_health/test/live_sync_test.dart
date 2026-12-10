/// End to end against a running TrackCore gateway, over a real socket.
///
/// Skipped unless `TRACKCORE_BASE_URL` and `TRACKCORE_PUBLISHABLE_KEY` are
/// set, so `flutter test` stays hermetic. The key's customer needs the
/// `health.sync` entitlement and a Data Processing Agreement on file.
///
/// The health store is a fake, because a test run has no phone. Everything
/// after it is real: the mapping, the batches, the session, the request, the
/// server's validation and encryption, and the read back.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trackcore/trackcore.dart';
import 'package:trackcore_health/trackcore_health.dart';

final class _Phone implements HealthStore {
  _Phone(this.day);

  /// Noon UTC on the day the data is from.
  final DateTime day;

  DateTime at(int hour, [int minute = 0]) => DateTime.utc(day.year, day.month, day.day, hour, minute);

  @override
  HealthStorePlatform get platform => HealthStorePlatform.healthKit;
  @override
  Future<HealthAvailability> availability() async => HealthAvailability.available;
  @override
  Future<void> openInstall() async {}
  @override
  Future<bool> requestAccess(Set<TrackCoreHealthType> types) async => true;
  @override
  Future<bool?> hasAccess(Set<TrackCoreHealthType> types) async => null;

  @override
  Future<List<HealthInterval>> intervals(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
    required Duration step,
  }) async =>
      held(type).where((i) => !i.start.isBefore(from) && i.start.isBefore(to)).toList();

  /// What the phone holds, whatever stretch is asked for.
  List<HealthInterval> held(TrackCoreHealthType type) => switch (type) {
        TrackCoreHealthType.steps => [
            HealthInterval(start: at(8), end: at(8, 15), value: 412.4),
            HealthInterval(start: at(8, 15), end: at(8, 30), value: 96),
            HealthInterval(start: at(9), end: at(9, 15), value: 1500),
          ],
        TrackCoreHealthType.heartRate => [
            HealthInterval(start: at(8), end: at(8, 15), value: 62.04),
            HealthInterval(start: at(8, 15), end: at(8, 30), value: 118.5),
          ],
        TrackCoreHealthType.water => [HealthInterval(start: at(8), end: at(8, 15), value: 250)],
        _ => const [],
      };

  @override
  Future<List<HealthReading>> readings(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
  }) async =>
      switch (type) {
        TrackCoreHealthType.bodyMass => [
            HealthReading(id: 'HK-W-1', at: at(7), value: 82.4, sourceApp: 'com.withings.wiScaleNG'),
          ],
        TrackCoreHealthType.restingHeartRate => [
            HealthReading(id: 'HK-R-1', at: at(6), value: 54, device: 'Watch'),
            // A broken reading: the server refuses it and keeps the rest.
            HealthReading(id: 'HK-R-2', at: at(6, 30), value: 2, device: 'Watch'),
          ],
        _ => const [],
      };

  @override
  Future<List<HealthWorkoutReading>> workouts({required DateTime from, required DateTime to}) async => [
        HealthWorkoutReading(
          id: 'HK-RUN-1',
          start: at(10),
          end: at(10, 45),
          activity: 'RUNNING',
          energyKcal: 412,
          distanceM: 7200,
          sourceApp: 'com.apple.health',
          device: 'Watch',
        ),
      ];

  @override
  Future<List<HealthSleepSegment>> sleepSegments({required DateTime from, required DateTime to}) async {
    HealthSleepSegment watch(String stage, DateTime start, DateTime end) =>
        HealthSleepSegment(stage: stage, start: start, end: end, sourceApp: 'com.apple.health', device: 'Watch');
    final evening = at(0).subtract(const Duration(hours: 1)); // 23:00 the night before
    return [
      watch('awake', evening, evening.add(const Duration(minutes: 20))),
      watch('light', evening.add(const Duration(minutes: 20)), at(1)),
      watch('deep', at(1), at(2, 30)),
      watch('rem', at(2, 30), at(5, 40)),
    ].where((s) => !s.start.isBefore(from) && s.start.isBefore(to)).toList();
  }
}

void main() {
  final baseUrl = Platform.environment['TRACKCORE_BASE_URL'];
  final key = Platform.environment['TRACKCORE_PUBLISHABLE_KEY'];

  test(
    'a phone\'s health data reaches TrackCore and reads back',
    skip: baseUrl == null || key == null ? 'set TRACKCORE_BASE_URL and TRACKCORE_PUBLISHABLE_KEY to run this' : null,
    () async {
      final user = 'health_live_${DateTime.now().microsecondsSinceEpoch}';
      await TrackCore.instance.configure(apiKey: key!, baseUrl: baseUrl!);
      await TrackCore.instance.initialize(user);

      // Yesterday, so every instant is in the past and inside the window.
      final now = DateTime.now().toUtc();
      final day = DateTime.utc(now.year, now.month, now.day).subtract(const Duration(days: 1));
      // Each sync reads three days again, so the second one below meets
      // everything the first one stored.
      final health = TrackCoreHealthSync(store: _Phone(day), overlap: const Duration(days: 3));

      final first = await health.sync(timezone: 'UTC');
      expect(first.stoppedBy, isNull, reason: 'the server refused an upload: ${first.stoppedBy}');
      expect(first.ok, isTrue);
      expect(first.types[TrackCoreHealthType.steps]!.accepted, 3);
      expect(first.types[TrackCoreHealthType.heartRate]!.accepted, 2);
      expect(first.types[TrackCoreHealthType.water]!.accepted, 1);
      expect(first.types[TrackCoreHealthType.bodyMass]!.accepted, 1);
      expect(first.types[TrackCoreHealthType.workout]!.accepted, 1);
      expect(first.types[TrackCoreHealthType.sleep]!.accepted, 1);
      final resting = first.types[TrackCoreHealthType.restingHeartRate]!;
      expect(resting.accepted, 1);
      expect(resting.rejections.single.code, 'out_of_range');

      // The same phone again: nothing new, nothing stored twice.
      final second = await health.sync(timezone: 'UTC');
      expect(second.ok, isTrue);
      expect(second.accepted, 0);
      expect(second.types[TrackCoreHealthType.steps]!.duplicatesIgnored, 3);
      expect(second.types[TrackCoreHealthType.sleep]!.duplicatesIgnored, 1);
      expect(second.types[TrackCoreHealthType.workout]!.duplicatesIgnored, 1);

      final date = day.toIso8601String().substring(0, 10);
      final daily = await TrackCore.instance.healthData.daily(from: date, to: date);
      final values = daily.days.single.values;
      expect(values['steps']!.value.toString(), '2008');
      expect(values['water']!.value.toString(), '250');
      expect(values['body_mass']!.value.toString(), '82.4');
      expect(values['workout']!.value.toString(), '45');
      expect(values['workout']!.unit, 'min');
      // 100 + 90 + 190 minutes asleep, on the day the night ended.
      expect(values['sleep']!.value.toString(), '380');
      expect(values['sleep']!.unit, 'min');

      final records = await TrackCore.instance.healthData.records(types: ['workout', 'sleep']);
      final run = records.records.firstWhere((r) => r.type == 'workout');
      expect(run.recordId, 'HK-RUN-1');
      expect(run.source.platform, 'healthkit');
      expect(run.source.device, 'Watch');
      expect(run.workout!.activity, 'running');
      expect(run.workout!.energyKcal.toString(), '412');
      expect(run.workout!.distanceM.toString(), '7200');
      final night = records.records.firstWhere((r) => r.type == 'sleep');
      expect(night.localDate, date);
      expect(night.sleep!.stages.map((s) => s.stage), ['awake', 'light', 'deep', 'rem']);
      expect(night.workout, isNull);

      // A watch that synced late: one stretch has more steps now.
      final later = TrackCoreHealthSync(store: _LaterPhone(day));
      final third = await later.sync(timezone: 'UTC', types: {TrackCoreHealthType.steps});
      expect(third.types[TrackCoreHealthType.steps]!.accepted, 1);
      expect(third.types[TrackCoreHealthType.steps]!.duplicatesIgnored, 2);
      final corrected = await TrackCore.instance.healthData.daily(from: date, to: date, types: ['steps']);
      expect(corrected.days.single.values['steps']!.value.toString(), '2208');
      expect(corrected.days.single.values['steps']!.records, 3);
    },
  );
}

final class _LaterPhone extends _Phone {
  _LaterPhone(super.day);

  @override
  Future<List<HealthInterval>> intervals(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
    required Duration step,
  }) async =>
      held(type).where((i) => !i.start.isBefore(from) && i.start.isBefore(to)).toList();

  @override
  List<HealthInterval> held(TrackCoreHealthType type) => [
        HealthInterval(start: at(8), end: at(8, 15), value: 412.4),
        HealthInterval(start: at(8, 15), end: at(8, 30), value: 296),
        HealthInterval(start: at(9), end: at(9, 15), value: 1500),
      ];
}
