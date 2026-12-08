/// The optional idempotency key on the diary writes.
library;

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

const _logged = '''
{"entry_id":"tc_log_01","meal_id":"tc_meal_01","meal_name":"Breakfast","external_id":"user_123",
 "food_id":"tc_food_01","food_type":"search","consumed_quantity":1.5,"nutrition":{},"food_snapshot":{},
 "selected_serving_id":"fs:1:1","eaten_at":"2026-12-07T08:00:00Z","local_date":"2026-12-07",
 "timezone":"Europe/London","environment":"live"}''';

const _copied = '{"external_id":"user_123","meals":[],"target_dates":["2026-12-08"],"environment":"live"}';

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

  Future<LoggedFood> log(TrackCoreClient c, {String? key}) => c.diary.log(
        foodId: 'tc_food_01',
        selectedServingId: 'fs:1:1',
        consumedQuantity: TcDecimal.parse('1.5'),
        timezone: 'Europe/London',
        idempotencyKey: key,
      );

  test('log sends the key the app made up as the Idempotency-Key header', () async {
    final (c, adapter) = device([FakeReply.json(201, _logged)]);
    final entry = await log(c, key: 'log-7f3a');
    expect(adapter.sent.single.uri.path, '/v1/diary/entries');
    expect(adapter.sent.single.headers['idempotency-key'], 'log-7f3a');
    expect(entry.entryId, 'tc_log_01');
  });

  test('the SDK never makes a key up: none given, none sent', () async {
    final (c, adapter) = device([FakeReply.json(201, _logged), FakeReply.json(201, _logged)]);
    await log(c);
    await log(c, key: '   ');
    expect(adapter.sent[0].headers.containsKey('idempotency-key'), isFalse);
    // A blank key is no key. Sending it would be a key every user shares.
    expect(adapter.sent[1].headers.containsKey('idempotency-key'), isFalse);
  });

  test('the same key is sent again on a second call, which is what makes a retry safe', () async {
    final (c, adapter) = device([FakeReply.json(201, _logged), FakeReply.json(200, _logged)]);
    await log(c, key: 'log-7f3a');
    await log(c, key: 'log-7f3a');
    expect(adapter.sent.map((r) => r.headers['idempotency-key']), ['log-7f3a', 'log-7f3a']);
  });

  test('copyMeal and copyDay send the key', () async {
    final (c, adapter) = device([FakeReply.json(201, _copied), FakeReply.json(201, _copied)]);
    await c.diary.copyMeal('tc_meal_01', targetDates: ['2026-12-08'], idempotencyKey: 'copy-meal-1');
    await c.diary.copyDay(localDate: '2026-12-07', targetDates: ['2026-12-08'], idempotencyKey: 'copy-day-1');
    expect(adapter.sent[0].uri.path, '/v1/diary/meals/tc_meal_01/copy');
    expect(adapter.sent[0].headers['idempotency-key'], 'copy-meal-1');
    expect(adapter.sent[1].uri.path, '/v1/diary/day/copy');
    expect(adapter.sent[1].headers['idempotency-key'], 'copy-day-1');
  });
}
