import 'package:flutter_test/flutter_test.dart';
import 'package:trackcore/trackcore.dart';
import 'package:trackcore_health/trackcore_health.dart';

DateTime utc(int day, int hour, [int minute = 0]) => DateTime.utc(2026, 11, day, hour, minute);

/// A health store that answers from lists and remembers what it was asked.
final class FakeStore implements HealthStore {
  final Map<TrackCoreHealthType, List<HealthInterval>> totals = {};
  final Map<TrackCoreHealthType, List<HealthReading>> values = {};
  List<HealthWorkoutReading> exercise = [];
  List<HealthSleepSegment> nights = [];
  final Set<TrackCoreHealthType> refused = {};
  final List<String> asked = [];
  Set<TrackCoreHealthType>? accessAskedFor;

  @override
  HealthStorePlatform platform = HealthStorePlatform.healthKit;
  bool workoutsRefused = false;

  @override
  Future<HealthAvailability> availability() async => HealthAvailability.available;

  @override
  Future<void> openInstall() async {}

  @override
  Future<bool> requestAccess(Set<TrackCoreHealthType> types) async {
    accessAskedFor = types;
    return true;
  }

  @override
  Future<bool?> hasAccess(Set<TrackCoreHealthType> types) async => null;

  @override
  Future<List<HealthInterval>> intervals(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
    required Duration step,
  }) async {
    asked.add('${type.code} ${from.toIso8601String()} ${step.inMinutes}');
    if (refused.contains(type)) throw StateError('not allowed');
    return totals[type] ?? const [];
  }

  @override
  Future<List<HealthReading>> readings(
    TrackCoreHealthType type, {
    required DateTime from,
    required DateTime to,
  }) async {
    asked.add('${type.code} ${from.toIso8601String()}');
    return values[type] ?? const [];
  }

  @override
  Future<List<HealthWorkoutReading>> workouts({required DateTime from, required DateTime to}) async {
    asked.add('workout ${from.toIso8601String()}');
    if (workoutsRefused) throw StateError('not allowed');
    return exercise;
  }

  @override
  Future<List<HealthSleepSegment>> sleepSegments({required DateTime from, required DateTime to}) async {
    asked.add('sleep ${from.toIso8601String()}');
    return nights;
  }
}

final class Upload {
  Upload(this.records, this.platform, this.timezone);
  final List<HealthRecordInput> records;
  final String platform;
  final String timezone;
}

HealthUploadResult answer(int accepted, {int duplicates = 0, List<HealthRejection> rejections = const []}) =>
    HealthUploadResult(
      externalId: 'user_1',
      accepted: accepted,
      duplicatesIgnored: duplicates,
      rejected: rejections.length,
      rejections: rejections,
      syncCursor: const {},
      replayed: false,
      environment: 'test',
    );

void main() {
  late FakeStore store;
  late List<Upload> uploads;
  late InMemoryHealthSyncCursorStore cursors;
  var now = utc(12, 9, 7);

  TrackCoreHealthSync build({HealthUploader? uploader}) => TrackCoreHealthSync(
        externalId: 'user_1',
        store: store,
        cursors: cursors,
        clock: () => now,
        uploader: uploader ??
            (records, {required platform, required timezone}) async {
              uploads.add(Upload(records, platform, timezone));
              return answer(records.length);
            },
      );

  setUp(() {
    store = FakeStore();
    uploads = [];
    cursors = InMemoryHealthSyncCursorStore();
    now = utc(12, 9, 7);
  });

  test('every kind of value is read and sent, with the platform and the zone', () async {
    store.totals[TrackCoreHealthType.steps] = [HealthInterval(start: utc(12, 8), end: utc(12, 8, 15), value: 300)];
    store.values[TrackCoreHealthType.bodyMass] = [HealthReading(id: 'w', at: utc(12, 7), value: 82.4)];
    store.exercise = [HealthWorkoutReading(id: 'r', start: utc(11, 18), end: utc(11, 18, 45), activity: 'RUNNING')];
    store.nights = [
      HealthSleepSegment(stage: 'light', start: utc(11, 23), end: utc(12, 6), sourceApp: 'a', device: 'Watch'),
    ];

    final result = await build().sync(timezone: 'Europe/London');

    expect(result.ok, isTrue);
    expect(result.stoppedBy, isNull);
    expect(result.types.keys, TrackCoreHealthType.values);
    expect(result.sent, 4);
    expect(result.accepted, 4);
    expect(uploads.map((u) => u.records.single.type), ['steps', 'body_mass', 'workout', 'sleep']);
    expect(uploads.every((u) => u.platform == 'healthkit' && u.timezone == 'Europe/London'), isTrue);
    // A type with nothing new sends nothing at all.
    expect(result.types[TrackCoreHealthType.water]!.sent, 0);
  });

  test('the first sync reads the look-back window, from a quarter-hour', () async {
    await build().sync(timezone: 'UTC', types: {TrackCoreHealthType.steps, TrackCoreHealthType.sleep});
    // 30 days before 09:07 on the 12th, floored to the quarter-hour.
    expect(store.asked[0], 'steps 2026-10-13T09:00:00.000Z 15');
    // Sleep is read from a day earlier still, so a night is seen whole.
    expect(store.asked[1], 'sleep 2026-10-12T09:07:00.000Z');
  });

  test('the next sync reads from a day before the last one', () async {
    final health = build();
    await health.sync(timezone: 'UTC', types: {TrackCoreHealthType.steps});
    now = utc(14, 20, 31);
    await health.sync(timezone: 'UTC', types: {TrackCoreHealthType.steps});
    expect(store.asked[1], 'steps 2026-11-11T09:00:00.000Z 15');
    expect(await cursors.read('user_1', 'steps'), utc(14, 20, 31));
  });

  test('another user on the same phone starts from the beginning', () async {
    await build().sync(timezone: 'UTC', types: {TrackCoreHealthType.steps});
    final other = TrackCoreHealthSync(
      externalId: 'user_2',
      store: store,
      cursors: cursors,
      clock: () => now,
      uploader: (records, {required platform, required timezone}) async => answer(records.length),
    );
    await other.sync(timezone: 'UTC', types: {TrackCoreHealthType.steps});
    expect(store.asked[1], store.asked[0]);
  });

  test('a long history goes up in batches', () async {
    store.totals[TrackCoreHealthType.steps] = [
      for (var i = 0; i < 1201; i++)
        HealthInterval(
          start: utc(1, 0).add(Duration(minutes: 15 * i)),
          end: utc(1, 0).add(Duration(minutes: 15 * (i + 1))),
          value: i,
        ),
    ];
    final result = await build().sync(timezone: 'UTC', types: {TrackCoreHealthType.steps});
    expect(uploads.map((u) => u.records.length), [500, 500, 201]);
    expect(result.types[TrackCoreHealthType.steps]!.sent, 1201);
    expect(result.accepted, 1201);
  });

  test('a type that cannot be read does not stop the others, and is tried again', () async {
    store.refused.add(TrackCoreHealthType.steps);
    store.totals[TrackCoreHealthType.water] = [HealthInterval(start: utc(12, 8), end: utc(12, 8, 15), value: 250)];

    final result = await build().sync(timezone: 'UTC', types: {TrackCoreHealthType.steps, TrackCoreHealthType.water});

    expect(result.ok, isFalse);
    expect(result.stoppedBy, isNull);
    expect(result.types[TrackCoreHealthType.steps]!.error, isA<StateError>());
    expect(result.types[TrackCoreHealthType.water]!.accepted, 1);
    expect(await cursors.read('user_1', 'steps'), isNull);
    expect(await cursors.read('user_1', 'water'), now);
  });

  test('a refused upload stops the sync and leaves the time where it was', () async {
    store.totals[TrackCoreHealthType.steps] = [HealthInterval(start: utc(12, 8), end: utc(12, 8, 15), value: 300)];
    var calls = 0;
    final health = build(uploader: (records, {required platform, required timezone}) async {
      calls++;
      throw StateError('dpa_required');
    });

    final result = await health.sync(timezone: 'UTC');

    expect(calls, 1);
    expect(result.ok, isFalse);
    expect(result.stoppedBy, isA<StateError>());
    expect(result.types.keys, [TrackCoreHealthType.steps]);
    expect(result.types[TrackCoreHealthType.steps]!.sent, 1);
    expect(await cursors.read('user_1', 'steps'), isNull);
  });

  test('duplicates and rejections are reported, and do not hold the sync back', () async {
    store.values[TrackCoreHealthType.restingHeartRate] = [
      HealthReading(id: 'a', at: utc(12, 6), value: 58),
      HealthReading(id: 'b', at: utc(12, 7), value: 2),
    ];
    final health = build(uploader: (records, {required platform, required timezone}) async => answer(
          0,
          duplicates: 1,
          rejections: const [HealthRejection(index: 1, code: 'out_of_range', parameter: 'value')],
        ));
    final result = await health.sync(timezone: 'UTC', types: {TrackCoreHealthType.restingHeartRate});
    final resting = result.types[TrackCoreHealthType.restingHeartRate]!;
    expect(resting.ok, isTrue);
    expect(resting.duplicatesIgnored, 1);
    expect(resting.rejections.single.code, 'out_of_range');
    expect(await cursors.read('user_1', 'resting_heart_rate'), now);
  });

  test('a bike ride is taken out of Android\'s walking distance, and the workouts are read once', () async {
    HealthInterval quarter(int minute, num value) =>
        HealthInterval(start: utc(12, 8, minute), end: utc(12, 8, minute + 15), value: value);
    store.platform = HealthStorePlatform.healthConnect;
    store.totals[TrackCoreHealthType.distanceWalkingRunning] = [quarter(0, 6200), quarter(15, 6200), quarter(30, 200)];
    store.exercise = [
      HealthWorkoutReading(id: 'ride', start: utc(12, 8, 0), end: utc(12, 8, 30), activity: 'BIKING', distanceM: 12000),
      HealthWorkoutReading(id: 'run', start: utc(12, 8, 30), end: utc(12, 8, 45), activity: 'RUNNING', distanceM: 200),
    ];
    final types = {TrackCoreHealthType.distanceWalkingRunning, TrackCoreHealthType.workout};
    final result = await build().sync(timezone: 'UTC', types: types);
    expect(result.ok, isTrue);
    expect(uploads[0].records.map((r) => '${r.startAt} ${r.value}'), [
      '2026-11-12T08:00:00.000Z 200',
      '2026-11-12T08:15:00.000Z 200',
      '2026-11-12T08:30:00.000Z 200',
    ]);
    // Both workouts are still sent as workouts, the ride's distance with it.
    expect(uploads[1].records.map((r) => '${r.recordId} ${r.workout?.distanceM}'), ['ride 12000', 'run 200']);
    expect(store.asked.where((each) => each.startsWith('workout')).length, 1);

    // On an iPhone the distance is already walking and running only.
    store.platform = HealthStorePlatform.healthKit;
    uploads.clear();
    cursors = InMemoryHealthSyncCursorStore();
    await build().sync(timezone: 'UTC', types: {TrackCoreHealthType.distanceWalkingRunning});
    expect(uploads[0].records.map((r) => '${r.value}'), ['6200', '6200', '200']);
  });

  test('Android\'s distance still syncs when workouts cannot be read', () async {
    store.platform = HealthStorePlatform.healthConnect;
    store.workoutsRefused = true;
    store.totals[TrackCoreHealthType.distanceWalkingRunning] = [
      HealthInterval(start: utc(12, 8), end: utc(12, 8, 15), value: 640),
    ];
    final result = await build().sync(timezone: 'UTC', types: {TrackCoreHealthType.distanceWalkingRunning});
    expect(result.ok, isTrue);
    expect(uploads[0].records.map((r) => '${r.value}'), ['640']);
  });

  test('access is asked for every type unless some are named', () async {
    final health = build();
    await health.requestAccess();
    expect(store.accessAskedFor, TrackCoreHealthType.values.toSet());
    await health.requestAccess({TrackCoreHealthType.sleep});
    expect(store.accessAskedFor, {TrackCoreHealthType.sleep});
    expect(await health.hasAccess(), isNull);
  });
}
