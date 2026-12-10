/// The profile, goals with water and steps, and health values (0019).
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

const _profile = '''
{"external_id":"user_123","sex":"female","date_of_birth":"1990-11-12","age":35,"height_cm":170.3,
 "activity_level":"moderate","goal_kind":"lose","target_weight_kg":65.0,
 "current_weight_kg":{"value":72.4,"unit":"kg","measured_on":"2026-11-10"},
 "updated_at":"2026-11-11T09:00:00Z","environment":"live"}''';

const _goal = '''
{"external_id":"user_123","effective_from":"2026-11-11",
 "targets":{"energy":{"value":2200,"unit":"kcal"},"protein":{"value":120.5,"unit":"g"}},
 "formula_version":"user_customised","inputs":null,"calories":2200,"water_ml":2000,"steps":8000,"environment":"live"}''';

const _day = '''
{"app_user":"user_123","local_date":"2026-11-11","timezone":"Europe/London","entries":0,"consumed":{},
 "goal_snapshot":null,"goal_snapshot_reason":"no_goal_in_force","remaining":null,"partial_sum":false,
 "water":{"recorded":750,"target":2000,"remaining":1250,"unit":"ml"},
 "steps":{"recorded":null,"target":8000,"remaining":8000,"unit":"count"},
 "weight_kg":{"value":82.4,"unit":"kg","measured_on":"2026-11-09"},"environment":"live"}''';

const _upload = '''
{"external_id":"user_123","accepted":2,"duplicates_ignored":1,"rejected":1,
 "rejections":[{"index":3,"code":"out_of_range","parameter":"value"}],
 "sync_cursor":{"water":"2026-11-11T13:00:00Z"},"replayed":false,"environment":"live"}''';

void main() {
  (TrackCoreClient, FakeAdapter) device(List<Object> replies) {
    final adapter = FakeAdapter(replies);
    final c = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
      retryPolicy: TrackCoreRetryPolicy.none(),
    );
    addTearDown(c.close);
    return (c, adapter);
  }

  Map<String, Object?> sentJson(FakeAdapter adapter) =>
      jsonDecode(utf8.decode(adapter.sent.single.body!)) as Map<String, Object?>;

  group('profile', () {
    test('set sends only what was passed, null to clear, and keeps the decimals', () async {
      final (c, adapter) = device([FakeReply.json(200, _profile)]);
      final profile = await c.profile.set(
        sex: 'female',
        heightCm: TcDecimal.parse('170.3'),
        targetWeightKg: null,
      );
      expect(adapter.sent.single.method, 'PUT');
      expect(adapter.sent.single.uri.path, '/v1/profile');
      final body = sentJson(adapter);
      expect(body.keys, unorderedEquals(['sex', 'height_cm', 'target_weight_kg']));
      expect(body['height_cm'], 170.3);
      expect(body['target_weight_kg'], isNull);
      expect(body.containsKey('date_of_birth'), isFalse);

      expect(profile.age, 35);
      expect(profile.heightCm.toString(), '170.3');
      expect(profile.targetWeightKg.toString(), '65.0');
      expect(profile.currentWeightKg!.value.toString(), '72.4');
      expect(profile.currentWeightKg!.measuredOn, '2026-11-10');
      expect(profile.updatedAt, '2026-11-11T09:00:00Z');
    });

    test('set sends a typed current weight with the zone that dates it', () async {
      final (c, adapter) = device([FakeReply.json(200, _profile)]);
      final profile = await c.profile.set(
        currentWeightKg: TcDecimal.parse('72.4'),
        timezone: 'Europe/London',
      );
      expect(adapter.sent.single.uri.path, '/v1/profile');
      expect(adapter.sent.single.uri.queryParameters['timezone'], 'Europe/London');
      final body = sentJson(adapter);
      expect(body.keys, ['current_weight_kg']);
      expect(body['current_weight_kg'], 72.4);
      expect(profile.currentWeightKg!.value.toString(), '72.4');
    });

    test('get asks with the zone that decides today', () async {
      final (c, adapter) = device([FakeReply.json(200, _profile.replaceFirst('"age":35', '"age":null'))]);
      final profile = await c.profile.get(timezone: 'Asia/Karachi');
      expect(adapter.sent.single.uri.path, '/v1/profile');
      expect(adapter.sent.single.uri.queryParameters['timezone'], 'Asia/Karachi');
      expect(profile.age, isNull);
    });

    test('a height that is not a TcDecimal is refused before sending', () async {
      final (c, adapter) = device([FakeReply.json(200, _profile)]);
      expect(() => c.profile.set(heightCm: 170), throwsArgumentError);
      expect(adapter.sent, isEmpty);
    });
  });

  group('goals', () {
    test('setGoal sends water and step targets beside the nutrients', () async {
      final (c, adapter) = device([FakeReply.json(200, _goal)]);
      final goal = await c.diary.setGoal(
        targets: {
          'energy': {'value': TcDecimal.parse('2200'), 'unit': 'kcal'},
        },
        timezone: 'Europe/London',
        waterMl: 2000,
        steps: 8000,
      );
      final body = sentJson(adapter);
      expect(body['water_ml'], 2000);
      expect(body['steps'], 8000);
      expect(goal.waterMl, 2000);
      expect(goal.steps, 8000);
      expect(goal.targets['protein']!.value.toString(), '120.5');
    });

    test('setGoal with calories alone sends it by name and reads it back', () async {
      final (c, adapter) = device([FakeReply.json(200, _goal)]);
      final goal = await c.diary.setGoal(timezone: 'Europe/London', calories: TcDecimal.parse('2000'));
      expect(sentJson(adapter).keys, unorderedEquals(['timezone', 'calories']));
      expect(sentJson(adapter)['calories'], 2000);
      expect(goal.calories.toString(), '2200');
    });

    test('setGoal with the water goal alone sends nothing else', () async {
      final (c, adapter) = device([FakeReply.json(200, _goal)]);
      await c.diary.setGoal(timezone: 'Europe/London', waterMl: 2000);
      expect(sentJson(adapter).keys, unorderedEquals(['timezone', 'water_ml']));
      final (c2, adapter2) = device([FakeReply.json(200, _goal)]);
      await c2.diary.setGoal(timezone: 'Europe/London', clearSteps: true);
      final body = sentJson(adapter2);
      expect(body.containsKey('steps'), isTrue);
      expect(body['steps'], isNull);
      expect(() => c2.diary.setGoal(timezone: 'Europe/London'), throwsArgumentError);
    });

    test('a goal without them reads null, not zero', () async {
      final (c, _) = device([
        FakeReply.json(200, _goal.replaceFirst('"water_ml":2000,"steps":8000', '"water_ml":null,"steps":null')),
      ]);
      final goal = await c.diary.goal(date: '2026-11-01');
      expect(goal.waterMl, isNull);
      expect(goal.steps, isNull);
    });
  });

  test('the day keeps the target an int and the recorded total a TcDecimal', () async {
    final (c, _) = device([FakeReply.json(200, _day)]);
    final day = await c.diary.day('2026-11-11');
    expect(day.water.target, 2000);
    expect(day.water.recorded.toString(), '750');
    expect(day.water.remaining.toString(), '1250');
    expect(day.water.unit, 'ml');
    expect(day.steps.recorded, isNull);
    expect(day.steps.target, 8000);
    expect(day.weightKg!.value.toString(), '82.4');
    expect(day.weightKg!.measuredOn, '2026-11-09');
  });

  group('healthData', () {
    test('log sends a batch of one with the app platform', () async {
      final (c, adapter) = device([FakeReply.json(200, _upload)]);
      final result = await c.healthData.log(
        [HealthRecordInput(type: 'water', value: TcDecimal.parse('250'), startAt: '2026-11-11T08:00:00Z')],
        timezone: 'Europe/London',
      );
      expect(adapter.sent.single.method, 'POST');
      expect(adapter.sent.single.uri.path, '/v1/health/records');
      final body = sentJson(adapter);
      expect(body['platform'], 'app');
      expect(body['timezone'], 'Europe/London');
      final record = (body['records']! as List<Object?>).single! as Map<String, Object?>;
      expect(record['type'], 'water');
      expect(record['value'], 250);
      expect(record.containsKey('unit'), isFalse);

      expect(result.accepted, 2);
      expect(result.duplicatesIgnored, 1);
      expect(result.rejections.single.index, 3);
      expect(result.rejections.single.code, 'out_of_range');
      expect(result.syncCursor['water'], '2026-11-11T13:00:00Z');
    });

    test('an idempotency key is sent as the header, and only when one is given', () async {
      final (c, adapter) = device([FakeReply.json(200, _upload), FakeReply.json(200, _upload)]);
      final record = [HealthRecordInput(type: 'water', value: TcDecimal.parse('250'))];
      await c.healthData.log(record, idempotencyKey: 'sync-2026-12-07-a');
      await c.healthData.log(record);
      expect(adapter.sent[0].headers['idempotency-key'], 'sync-2026-12-07-a');
      expect(adapter.sent[1].headers.containsKey('idempotency-key'), isFalse);
    });

    test('a record too old to keep is a rejection with its own code', () async {
      const body = '{"external_id":"user_123","accepted":1,"duplicates_ignored":0,"rejected":1,'
          '"rejections":[{"index":0,"code":"outside_window","parameter":"start_at"}],'
          '"sync_cursor":{},"replayed":false,"environment":"live"}';
      final (c, _) = device([FakeReply.json(200, body)]);
      final result = await c.healthData.log([
        HealthRecordInput(type: 'body_mass', value: TcDecimal.parse('81.5'), startAt: '2019-03-04T07:00:00Z'),
        HealthRecordInput(type: 'water', value: TcDecimal.parse('250')),
      ]);
      expect(result.accepted, 1);
      expect(result.rejections.single.code, 'outside_window');
      expect(result.rejections.single.parameter, 'start_at');
    });

    test('a record with no time is sent without one; the server stamps now', () async {
      final (c, adapter) = device([FakeReply.json(200, _upload)]);
      await c.healthData.log([HealthRecordInput(type: 'water', value: TcDecimal.parse('250'))]);
      final record = (sentJson(adapter)['records']! as List<Object?>).single! as Map<String, Object?>;
      expect(record.containsKey('start_at'), isFalse);
    });

    test('records reads a decrypted value and the window', () async {
      final (c, adapter) = device([
        FakeReply.json(200, '''
{"external_id":"user_123","from":"2026-10-12T00:00:00Z","to":"2026-11-11T10:00:00Z","records":[
 {"type":"body_mass","record_id":"abc","start_at":"2026-11-11T07:00:00Z","end_at":null,"local_date":"2026-11-11",
  "timezone":"Europe/London","value":82.4,"unit":"kg",
  "source":{"platform":"app","native_type":null,"device":null,"source_app":null},"is_user_entered":true,"recorded_at":null}],
 "environment":"live"}'''),
      ]);
      final page = await c.healthData.records(types: ['body_mass', 'water'], limit: 50);
      expect(adapter.sent.single.uri.queryParameters['types'], 'body_mass,water');
      expect(adapter.sent.single.uri.queryParameters['limit'], '50');
      expect(page.records.single.value.toString(), '82.4');
      expect(page.records.single.isUserEntered, isTrue);
      expect(page.records.single.source.platform, 'app');
    });

    test('a workout and a sleep are sent with their detail and no value', () async {
      final (c, adapter) = device([FakeReply.json(200, _upload)]);
      await c.healthData.log(
        [
          HealthRecordInput.workout(
            startAt: '2026-11-11T18:00:00Z',
            endAt: '2026-11-11T18:45:00Z',
            recordId: 'HK-RUN-1',
            workout: HealthWorkout(
              activity: 'running',
              energyKcal: TcDecimal.parse('412.5'),
              distanceM: TcDecimal.parse('7200'),
            ),
          ),
          const HealthRecordInput.workout(startAt: '2026-11-11T07:00:00Z', endAt: '2026-11-11T07:30:00Z'),
          const HealthRecordInput.sleep(
            startAt: '2026-11-11T23:00:00Z',
            endAt: '2026-11-12T07:00:00Z',
            sleep: HealthSleep(stages: [
              HealthSleepStage(stage: 'deep', startAt: '2026-11-12T01:00:00Z', endAt: '2026-11-12T02:30:00Z'),
            ]),
          ),
        ],
        platform: 'healthkit',
        timezone: 'Europe/London',
      );
      final body = sentJson(adapter);
      expect(body['platform'], 'healthkit');
      final records = (body['records']! as List<Object?>).cast<Map<String, Object?>>();

      expect(records[0]['type'], 'workout');
      expect(records[0].containsKey('value'), isFalse);
      expect(records[0].containsKey('unit'), isFalse);
      expect(records[0]['end_at'], '2026-11-11T18:45:00Z');
      expect(records[0]['workout'], {'activity': 'running', 'energy_kcal': 412.5, 'distance_m': 7200});

      // A workout with no detail still says it is one, with no made-up numbers.
      expect(records[1]['workout'], {'activity': 'other'});

      expect(records[2]['type'], 'sleep');
      expect(records[2].containsKey('value'), isFalse);
      expect(records[2]['sleep'], {
        'stages': [
          {'stage': 'deep', 'start_at': '2026-11-12T01:00:00Z', 'end_at': '2026-11-12T02:30:00Z'},
        ],
      });
    });

    test('records reads a session with its detail and a value in minutes', () async {
      final (c, _) = device([
        FakeReply.json(200, '''
{"external_id":"user_123","from":"2026-10-12T00:00:00Z","to":"2026-11-12T10:00:00Z","records":[
 {"type":"sleep","record_id":"s1","start_at":"2026-11-11T23:00:00Z","end_at":"2026-11-12T07:00:00Z","local_date":"2026-11-12",
  "timezone":"Europe/London","value":440,"unit":"min",
  "source":{"platform":"healthkit","native_type":null,"device":"Apple Watch","source_app":"com.apple.health"},
  "is_user_entered":false,"recorded_at":null,
  "sleep":{"stages":[{"stage":"light","start_at":"2026-11-11T23:20:00Z","end_at":"2026-11-12T01:00:00Z"},
                     {"stage":"deep","start_at":"2026-11-12T01:00:00Z","end_at":"2026-11-12T02:30:00Z"}]}},
 {"type":"workout","record_id":"w1","start_at":"2026-11-11T18:00:00Z","end_at":"2026-11-11T18:45:00Z","local_date":"2026-11-11",
  "timezone":"Europe/London","value":45,"unit":"min",
  "source":{"platform":"healthkit","native_type":null,"device":null,"source_app":null},
  "is_user_entered":false,"recorded_at":null,
  "workout":{"activity":"running","energy_kcal":412.5,"distance_m":null}},
 {"type":"water","record_id":"abc","start_at":"2026-11-11T07:00:00Z","end_at":null,"local_date":"2026-11-11",
  "timezone":"Europe/London","value":250,"unit":"ml",
  "source":{"platform":"app","native_type":null,"device":null,"source_app":null},"is_user_entered":true,"recorded_at":null}],
 "environment":"live"}'''),
      ]);
      final page = await c.healthData.records();
      final sleep = page.records[0];
      expect(sleep.value.toString(), '440');
      expect(sleep.unit, 'min');
      expect(sleep.localDate, '2026-11-12');
      expect(sleep.workout, isNull);
      expect(sleep.sleep!.stages.map((s) => s.stage), ['light', 'deep']);
      expect(sleep.sleep!.stages.last.endAt, '2026-11-12T02:30:00Z');

      final run = page.records[1];
      expect(run.sleep, isNull);
      expect(run.workout!.activity, 'running');
      expect(run.workout!.energyKcal.toString(), '412.5');
      expect(run.workout!.distanceM, isNull);

      // A plain value carries neither.
      expect(page.records[2].workout, isNull);
      expect(page.records[2].sleep, isNull);
    });

    test('daily reads counters as ints', () async {
      final (c, adapter) = device([
        FakeReply.json(200, '''
{"external_id":"user_123","from":"2026-11-01","to":"2026-11-11","days":[
 {"local_date":"2026-11-11","values":{"water":{"value":750,"unit":"ml","records":2,"sources":1,"aggregation":"sum"}}}],
 "environment":"live"}'''),
      ]);
      final daily = await c.healthData.daily(from: '2026-11-01', to: '2026-11-11', types: ['water']);
      expect(adapter.sent.single.uri.path, '/v1/health/daily');
      final water = daily.days.single.values['water']!;
      expect(water.value.toString(), '750');
      expect(water.records, 2);
      expect(water.sources, 1);
      expect(water.aggregation, 'sum');
    });

    test('delete is a bounded DELETE with the three parameters', () async {
      final (c, adapter) = device([
        FakeReply.json(200, '{"external_id":"user_123","deleted":2,"days_recomputed":1,"environment":"live"}'),
      ]);
      final result = await c.healthData.delete(
        types: ['water'],
        from: '2026-11-11T00:00:00Z',
        to: '2026-11-12T00:00:00Z',
      );
      expect(adapter.sent.single.method, 'DELETE');
      expect(adapter.sent.single.uri.queryParameters['types'], 'water');
      expect(result.deleted, 2);
      expect(result.daysRecomputed, 1);
    });
  });

  group('the nutrition plan', () {
    const plan =
        '{"external_id":"user_123","ready":true,"missing":[],'
        '"bmr":{"value":1768,"unit":"kcal"},"tdee":{"value":2740,"unit":"kcal"},"energy":{"value":2240,"unit":"kcal"},'
        '"protein":{"value":168,"unit":"g"},"carbohydrate":{"value":263,"unit":"g","basis":"total"},"fat":{"value":57,"unit":"g"},'
        '"daily_energy_delta":{"value":-500,"unit":"kcal"},"macro_split":{"protein":30,"carbohydrate":47,"fat":23},'
        '"weekly_weight_change_kg":-0.45,"estimated_days_to_goal":108,"energy_floor_applied":false,'
        '"formula_version":"mifflin_st_jeor_v1","plan_version":"plan_v1","activity_multiplier":1.550,'
        '"targets":{"energy":{"value":2240,"unit":"kcal"},"protein":{"value":168,"unit":"g"}},'
        '"inputs":{"sex":"male","age":34,"goal_kind":"lose"},"environment":"live"}';

    test('plan reads typed figures and hands its targets to setGoal', () async {
      final (c, adapter) = device([FakeReply.json(200, plan), FakeReply.json(200, _goal)]);
      final read = await c.nutrition.plan(timezone: 'Europe/London');
      expect(adapter.sent.first.method, 'GET');
      expect(adapter.sent.first.uri.path, '/v1/nutrition/plan');
      expect(adapter.sent.first.uri.queryParameters['timezone'], 'Europe/London');
      expect(read.ready, isTrue);
      expect(read.energy.toString(), '2240');
      expect(read.dailyEnergyDelta.toString(), '-500');
      expect(read.carbohydrate.toString(), '263');
      expect(read.macroSplit!.carbohydrate, 47);
      expect(read.weeklyWeightChangeKg.toString(), '-0.45');
      expect(read.estimatedDaysToGoal, 108);
      expect(read.planVersion, 'plan_v1');

      await c.diary.setGoal(
        timezone: 'Europe/London',
        targets: read.targets,
        formulaVersion: read.planVersion,
        inputs: read.inputs,
      );
      final body = jsonDecode(utf8.decode(adapter.sent.last.body!)) as Map<String, Object?>;
      expect((body['targets']! as Map<String, Object?>)['energy'], {'value': 2240, 'unit': 'kcal'});
      expect(body['formula_version'], 'plan_v1');
      expect((body['inputs']! as Map<String, Object?>)['goal_kind'], 'lose');
    });

    test('an incomplete profile is ready false with what is missing, not an error', () async {
      final (c, _) = device([
        FakeReply.json(200,
            '{"external_id":"user_123","ready":false,"missing":["date_of_birth","current_weight_kg"],'
            '"energy":{"value":null,"unit":"kcal"},"macro_split":null,"energy_floor_applied":false,'
            '"formula_version":"","plan_version":null,"targets":null,"inputs":{},"environment":"live"}'),
      ]);
      final read = await c.nutrition.plan();
      expect(read.ready, isFalse);
      expect(read.missing, ['date_of_birth', 'current_weight_kg']);
      expect(read.energy, isNull);
      expect(read.targets, isNull);
    });
  });
}
