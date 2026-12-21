/// A meal's health score, as `diary.meals` reads it.
library;

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

String _meal(String name, String? score) =>
    '{"meal_id":"tc_meal_$name","meal_name":"$name","eaten_at":"2026-12-14T19:00:00Z",'
    '"flags":{"eaten":true,"custom":false,"treat":false,"social":false},"entries":[],'
    '"nutrition_total":{"energy":{"value":600,"unit":"kcal"}},"partial_sum":false'
    '${score == null ? '' : ',"health_score":$score'}}';

String _meals(List<String> meals) =>
    '{"app_user":"user_123","local_date":"2026-12-14","timezone":"Europe/London",'
    '"meals":[${meals.join(',')}],"environment":"live"}';

void main() {
  Future<DiaryMeals> read(String body) async {
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: FakeAdapter([FakeReply.json(200, body)]),
      retryPolicy: TrackCoreRetryPolicy.none(),
    );
    addTearDown(client.close);
    client.setSession('tc_st_test');
    return client.diary.meals('2026-12-14', timezone: 'Europe/London');
  }

  test('every meal carries its score, a whole number, and its reasons', () async {
    final day = await read(_meals([
      _meal('Dinner',
          '{"score":9,"version":"hs-1.0","positives":["High protein","High fibre"],"negatives":[],"complete":true}'),
      _meal('Snack',
          '{"score":3,"version":"hs-1.0","positives":[],"negatives":["High sugar","High saturated fat"],"complete":true}'),
    ]));
    expect(day.meals, hasLength(2));

    final dinner = day.meals[0].healthScore!;
    expect(dinner.score, 9);
    expect(dinner.version, 'hs-1.0');
    expect(dinner.positives, ['High protein', 'High fibre']);
    expect(dinner.negatives, isEmpty);
    expect(dinner.complete, isTrue);

    final snack = day.meals[1].healthScore!;
    expect(snack.score, 3);
    expect(snack.positives, isEmpty);
    expect(snack.negatives, ['High sugar', 'High saturated fat']);
  });

  test('the score is null, and not complete, when there is not enough to go on', () async {
    final day = await read(_meals([
      _meal('Late', '{"score":null,"version":"hs-1.0","positives":[],"negatives":[],"complete":false}'),
    ]));
    final late = day.meals.single.healthScore!;
    expect(late.score, isNull);
    expect(late.complete, isFalse);
    expect(late.positives, isEmpty);
    expect(late.negatives, isEmpty);
  });

  test('a server that does not send a score leaves it null', () async {
    final day = await read(_meals([_meal('Dinner', null)]));
    expect(day.meals.single.healthScore, isNull);
    expect(day.meals.single.nutritionTotal, isNotNull);
  });
}
