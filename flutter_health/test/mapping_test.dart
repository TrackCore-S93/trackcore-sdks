import 'package:flutter_test/flutter_test.dart';
import 'package:trackcore_health/trackcore_health.dart';

DateTime utc(int day, int hour, [int minute = 0]) => DateTime.utc(2026, 11, day, hour, minute);

void main() {
  group('quarter-hour stretches', () {
    test('a stretch starts on the quarter-hour in UTC, wherever the phone is', () {
      expect(quarterHourFloor(DateTime.utc(2026, 11, 11, 8, 44, 59)), DateTime.utc(2026, 11, 11, 8, 30));
      expect(quarterHourFloor(DateTime.utc(2026, 11, 11, 8)), DateTime.utc(2026, 11, 11, 8));
      // Midnight in Kathmandu is 18:15 UTC, and a quarter-hour starts on it.
      final kathmanduMidnight = DateTime.utc(2026, 11, 11, 18, 15);
      expect(quarterHourFloor(kathmanduMidnight), kathmanduMidnight);
    });

    test('a total is one record per stretch, under the id that lets it be corrected', () {
      final records = intervalRecords(TrackCoreHealthType.steps, [
        HealthInterval(start: utc(11, 8), end: utc(11, 8, 15), value: 412),
        // HealthKit splits a sample that crosses a boundary, so a total of
        // steps can carry a fraction. A count is whole.
        HealthInterval(start: utc(11, 8, 15), end: utc(11, 8, 30), value: 96.6),
      ]);
      expect(records, hasLength(2));
      final first = records[0].toJson();
      expect(first['type'], 'steps');
      expect(first['value'].toString(), '412');
      expect(first['record_id'], 'q15');
      expect(first['start_at'], '2026-11-11T08:00:00.000Z');
      expect(first['end_at'], '2026-11-11T08:15:00.000Z');
      expect(first.containsKey('unit'), isFalse);
      expect(records[1].toJson()['value'].toString(), '97');
    });

    test('a stretch that is not on the quarter-hour is left out', () {
      final records = intervalRecords(TrackCoreHealthType.steps, [
        HealthInterval(start: utc(11, 8, 7), end: utc(11, 8, 22), value: 100),
        HealthInterval(start: utc(11, 8, 15), end: utc(11, 8, 30), value: 50),
        HealthInterval(start: utc(11, 8, 30), end: utc(11, 8, 45), value: double.nan),
        HealthInterval(start: utc(11, 8, 45), end: utc(11, 9), value: -3),
      ]);
      expect(records.map((r) => r.toJson()['value'].toString()), ['50']);
    });

    test('each type keeps the precision it is measured to', () {
      String only(TrackCoreHealthType type, num value) => intervalRecords(type, [
            HealthInterval(start: utc(11, 8), end: utc(11, 8, 15), value: value),
          ]).single.toJson()['value'].toString();
      expect(only(TrackCoreHealthType.water, 250.0), '250');
      expect(only(TrackCoreHealthType.activeEnergyBurned, 12.3456), '12.35');
      expect(only(TrackCoreHealthType.heartRate, 71.449), '71.4');
      expect(only(TrackCoreHealthType.distanceWalkingRunning, 0.004), '0');
    });
  });

  test('a reading is sent under the store\'s own id with where it came from', () {
    final record = readingRecords(TrackCoreHealthType.bodyMass, [
      HealthReading(id: 'A1B2', at: utc(11, 7), value: 82.4000001, sourceApp: 'com.withings.wiScaleNG', device: ''),
    ]).single.toJson();
    expect(record['type'], 'body_mass');
    expect(record['value'].toString(), '82.4');
    expect(record['record_id'], 'A1B2');
    expect(record['start_at'], '2026-11-11T07:00:00.000Z');
    expect(record['source'], {'native_type': 'body_mass', 'device': null, 'source_app': 'com.withings.wiScaleNG'});
    expect(record.containsKey('end_at'), isFalse);
  });

  group('walking and running distance on Android', () {
    HealthInterval quarter(int hour, int minute, num value) =>
        HealthInterval(start: utc(11, hour, minute), end: utc(11, hour, minute).add(healthStep), value: value);
    HealthWorkoutReading workout(String activity, DateTime start, DateTime end, [num? distanceM]) =>
        HealthWorkoutReading(id: activity, start: start, end: end, activity: activity, distanceM: distanceM);

    test('knows which activities are done on foot, by either store\'s name', () {
      for (final name in ['RUNNING', 'running', 'WALKING', 'HIKING', 'RUNNING_TREADMILL', 'FOOTBALL_AMERICAN', 'tennis', 'other']) {
        expect(onFoot(name), isTrue, reason: name);
      }
      for (final name in [
        'BIKING',
        'BIKING_STATIONARY',
        'cycling',
        'SWIMMING_POOL',
        'SWIMMING_OPEN_WATER',
        'swimming',
        'ROWING_MACHINE',
        'SKIING',
        'CROSS_COUNTRY_SKIING',
        'WHEELCHAIR',
        'ELLIPTICAL',
        'PADDLE_SPORTS',
      ]) {
        expect(onFoot(name), isFalse, reason: name);
      }
    });

    test('a bike ride\'s distance is taken out of the stretches it ran over', () {
      // A 12 km ride from 09:05 to 09:35, and 300 m walked in each quarter-hour.
      final out = onFootDistance(
        [quarter(9, 0, 4300), quarter(9, 15, 6300), quarter(9, 30, 2300), quarter(9, 45, 300)],
        [workout('BIKING', utc(11, 9, 5), utc(11, 9, 35), 12000)],
      );
      expect(out.map((each) => each.value.round()), [300, 300, 300, 300]);
      expect(out.first.start, utc(11, 9));
    });

    test('a run stays in, as in Apple Health, and a ride with no distance changes nothing', () {
      final intervals = [quarter(18, 0, 1700), quarter(18, 15, 1700), quarter(18, 30, 1600)];
      List<num> values(List<HealthWorkoutReading> workouts) =>
          onFootDistance(intervals, workouts).map((each) => each.value).toList();
      expect(values([workout('RUNNING', utc(11, 18), utc(11, 18, 45), 5000)]), [1700, 1700, 1600]);
      expect(values([workout('BIKING', utc(11, 18), utc(11, 18, 45))]), [1700, 1700, 1600]);
      expect(values([]), [1700, 1700, 1600]);
    });

    test('a stretch that held nothing but the ride is left out, and nothing goes below nothing', () {
      // The ride's app counted 9 km; the total holds a little less of it.
      final out = onFootDistance(
        [quarter(7, 0, 4500), quarter(7, 15, 4400), quarter(7, 30, 120)],
        [workout('cycling', utc(11, 7), utc(11, 7, 30), 9000)],
      );
      expect(out.map((each) => '${each.start.toIso8601String()} ${each.value}'), ['2026-11-11T07:30:00.000Z 120.0']);
    });
  });

  group('workouts', () {
    test('the store\'s name for an activity becomes a slug', () {
      expect(activitySlug('RUNNING'), 'running');
      expect(activitySlug('BIKING'), 'cycling');
      expect(activitySlug('HIGH_INTENSITY_INTERVAL_TRAINING'), 'hiit');
      expect(activitySlug('TRADITIONAL_STRENGTH_TRAINING'), 'strength_training');
      expect(activitySlug('OTHER'), 'other');
      expect(activitySlug(''), 'other');
      expect(activitySlug('Trail Run!'), 'other');
    });

    test('a workout carries what was done, and only the figures the store has', () {
      final records = workoutRecords([
        HealthWorkoutReading(
          id: 'W1', start: utc(11, 18), end: utc(11, 18, 45), activity: 'RUNNING',
          energyKcal: 412, distanceM: 7200, sourceApp: 'com.apple.health', device: 'Watch',
        ),
        HealthWorkoutReading(id: 'W2', start: utc(11, 7), end: utc(11, 7, 30), activity: 'YOGA'),
        // No length: nothing to store.
        HealthWorkoutReading(id: 'W3', start: utc(11, 9), end: utc(11, 9), activity: 'WALKING'),
      ]);
      expect(records, hasLength(2));
      final run = records[0].toJson();
      expect(run['type'], 'workout');
      expect(run.containsKey('value'), isFalse);
      expect(run['record_id'], 'W1');
      expect(run['end_at'], '2026-11-11T18:45:00.000Z');
      final detail = run['workout']! as Map<String, Object?>;
      expect(detail['activity'], 'running');
      expect(detail['energy_kcal'].toString(), '412');
      expect(detail['distance_m'].toString(), '7200');
      expect(records[1].toJson()['workout'], {'activity': 'yoga'});
    });
  });

  group('sleep', () {
    HealthSleepSegment watch(String stage, DateTime start, DateTime end) =>
        HealthSleepSegment(stage: stage, start: start, end: end, sourceApp: 'com.apple.health', device: 'Watch');
    HealthSleepSegment phone(String stage, DateTime start, DateTime end) =>
        HealthSleepSegment(stage: stage, start: start, end: end, sourceApp: 'com.apple.health', device: 'iPhone');

    test('a run of stages from one source is one sleep', () {
      final sessions = sleepSessions([
        watch('deep', utc(12, 1), utc(12, 2, 30)),
        watch('light', utc(11, 23, 20), utc(12, 1)),
        watch('awake', utc(11, 23), utc(11, 23, 20)),
        watch('rem', utc(12, 2, 30), utc(12, 6, 40)),
      ]);
      expect(sessions, hasLength(1));
      expect(sessions.single.start, utc(11, 23));
      expect(sessions.single.end, utc(12, 6, 40));
      expect(sessions.single.segments.map((s) => s.stage), ['awake', 'light', 'deep', 'rem']);
    });

    test('a phone and a watch describing one night are two sleeps, one per source', () {
      final sessions = sleepSessions([
        watch('light', utc(11, 23, 20), utc(12, 6, 40)),
        phone('in_bed', utc(11, 23), utc(12, 7)),
      ]);
      expect(sessions.map((s) => s.device), ['iPhone', 'Watch']);
    });

    test('a nap hours later is its own sleep, and a stretch with no length is dropped', () {
      final sessions = sleepSessions([
        watch('light', utc(11, 23), utc(12, 6)),
        watch('awake', utc(12, 6, 30), utc(12, 6, 30)),
        watch('asleep', utc(12, 14), utc(12, 14, 40)),
      ]);
      expect(sessions, hasLength(2));
      expect(sessions[1].start, utc(12, 14));
    });

    test('stretches that never stop do not become one endless sleep', () {
      final sessions = sleepSessions([
        for (var hour = 0; hour < 40; hour++)
          watch('awake', utc(11, 0).add(Duration(hours: hour)), utc(11, 0).add(Duration(hours: hour + 1))),
      ]);
      expect(sessions.length, greaterThan(1));
      for (final session in sessions) {
        expect(session.end.difference(session.start), lessThanOrEqualTo(const Duration(hours: 24)));
      }
    });

    test('a sleep that began before the window is left for the sync that covered it', () {
      final sessions = sleepSessions([
        watch('light', utc(10, 23), utc(11, 6)),
        watch('light', utc(11, 23), utc(12, 6)),
      ]);
      final records = sleepRecords(sessions, from: utc(11, 12));
      expect(records, hasLength(1));
      final night = records.single.toJson();
      expect(night['type'], 'sleep');
      expect(night.containsKey('value'), isFalse);
      expect(night['start_at'], '2026-11-11T23:00:00.000Z');
      expect(night['end_at'], '2026-11-12T06:00:00.000Z');
      expect(night['record_id'], 'sleep|com.apple.health|Watch');
      expect(night['sleep'], {
        'stages': [
          {'stage': 'light', 'start_at': '2026-11-11T23:00:00.000Z', 'end_at': '2026-11-12T06:00:00.000Z'},
        ],
      });
    });
  });
}
