import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  test('searchOwnFoods returns typed results', () async {
    final adapter = FakeAdapter([
      FakeReply.json(200,
          '{"external_id":"user_1","query":"lasagne","results":[{"food_id":"tc_food_1","food_type":"recipe","name":"Lasagne","brand":null,"default_serving_id":"tc_srv_1","updated_at":"2026-11-14T09:30:00Z"}],"environment":"test"}'),
    ]);
    final client = TrackCoreClient.publishable(publishableKey: testPublishableKey, httpAdapter: adapter);
    addTearDown(client.close);

    final found = await client.diary.searchOwnFoods('lasagne');

    expect(adapter.sent.single.uri.path, '/v1/diary/foods/search');
    expect(found.query, 'lasagne');
    expect(found.results.single.foodType, 'recipe');
    expect(found.results.single.defaultServingId, 'tc_srv_1');
  });

  test('addFavourite returns the card', () async {
    final adapter = FakeAdapter([
      FakeReply.json(201,
          '{"food_id":"tc_food_1","name":"Apples","brand":null,"default_serving_id":"fs:1:1","serving_description":"medium","nutrition":{"energy":{"value":72,"unit":"kcal"}},"favourited_at":"2026-11-14T09:30:00Z","card_refreshed_at":"2026-11-14T09:30:00Z"}'),
    ]);
    final client = TrackCoreClient.publishable(publishableKey: testPublishableKey, httpAdapter: adapter);
    addTearDown(client.close);

    final card = await client.diary.addFavourite('tc_food_1');

    expect(adapter.sent.single.method, 'POST');
    expect(card.name, 'Apples');
    expect(card.favouritedAt, '2026-11-14T09:30:00Z');
  });
}
