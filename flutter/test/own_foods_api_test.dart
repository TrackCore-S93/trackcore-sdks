import 'dart:convert';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

/// One custom food as the API returns it, with a photo link.
const _food = '{"food_id":"tc_food_1","food_type":"custom_food","name":"Protein bar","brand":null,'
    '"image_url":"https://cdn.example.com/bar.jpg",'
    '"servings":[{"serving_id":"tc_srv_1_0","serving_id_version":1,"description":"1 bar","household_unit":null,'
    '"base_quantity":1,"metric_amount":60.0,"metric_unit":"g","gram_weight_per_household_unit":null,'
    '"is_metric_default":false,"is_synthesised":false,"nutrition":{"energy":{"value":212.50,"unit":"kcal"}}}],'
    '"default_serving_id":"tc_srv_1_0",'
    '"measurements":[{"label":"bar","detail":null,"kind":"portion","serving_id":"tc_srv_1_0",'
    '"consumed_quantity_per_unit":1,"default_amount":1,"weight_g":60.0,"volume_ml":null,"is_default":true,'
    '"nutrition":{"energy":{"value":212.50,"unit":"kcal"}}}],'
    '"data_quality":"ok","ingredients":null,"directions":null,"recipe_servings":null,'
    '"energy_reconciliation":null,"tolerance_version":null,'
    '"provenance":{"source":"end_user","upstream_id":null,"upstream_version":null,"fields":{}},'
    '"updated_at":"2026-11-23T10:00:00Z","etag":"W/\\"abc\\""}';

TrackCoreClient _client(FakeAdapter adapter) {
  final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey, httpAdapter: adapter);
  addTearDown(client.close);
  return client;
}

Map<String, Object?> _sentBody(FakeAdapter adapter) =>
    jsonDecode(utf8.decode(adapter.sent.single.body!)) as Map<String, Object?>;

final _serving = CustomServing(
  description: '1 bar',
  baseQuantity: TcDecimal.parse('1'),
  nutrition: {
    'energy': {'value': TcDecimal.parse('212.50'), 'unit': 'kcal'},
  },
);

void main() {
  group('the end user\'s own foods: list, edit, photo', () {
    test('listOwnFoods returns whole foods and the cursor for the next page',
        () async {
      final adapter = FakeAdapter([
        FakeReply.json(200,
            '{"external_id":"user_1","foods":[$_food],"next_cursor":"bmV4dA","environment":"test"}'),
      ]);

      final page = await _client(adapter).diary.listOwnFoods(
          limit: 8, cursor: 'abc', type: FoodType.customFood);

      final sent = adapter.sent.single;
      expect(sent.method, 'GET');
      expect(sent.uri.path, '/v1/diary/foods');
      expect(sent.uri.queryParameters,
          {'limit': '8', 'cursor': 'abc', 'type': 'custom_food'});
      expect(page.nextCursor, 'bmV4dA');
      expect(page.hasMore, isTrue);
      // A row needs no second read: the portion, its numbers and the unit
      // list are all here, and the digits are the server's.
      final food = page.foods.single;
      expect(food.imageUrl, 'https://cdn.example.com/bar.jpg');
      expect(food.servings.single.nutrition['energy']?.value.toString(), '212.50');
      expect(food.measurements.single.label, 'bar');
    });

    test('the first page takes no parameters and the last page has no cursor',
        () async {
      final adapter = FakeAdapter([
        FakeReply.json(200,
            '{"external_id":"user_1","foods":[],"next_cursor":null,"environment":"test"}'),
      ]);

      final page = await _client(adapter).diary.listOwnFoods();

      expect(adapter.sent.single.uri.hasQuery, isFalse);
      expect(page.foods, isEmpty);
      expect(page.nextCursor, isNull);
      expect(page.hasMore, isFalse);
    });

    test('listOwnFoods refuses a kind an end user cannot make', () {
      final adapter = FakeAdapter([]);
      expect(() => _client(adapter).diary.listOwnFoods(type: FoodType.searchFood),
          throwsArgumentError);
      expect(adapter.sent, isEmpty);
    });

    test('updateCustom sends only what was passed', () async {
      final adapter = FakeAdapter([FakeReply.json(200, _food)]);

      final food = await _client(adapter)
          .ownFoods
          .updateCustom('tc_food_1', name: 'Protein bar');

      expect(adapter.sent.single.method, 'PATCH');
      expect(adapter.sent.single.uri.path, '/v1/foods/custom/tc_food_1');
      expect(_sentBody(adapter), {'name': 'Protein bar'});
      expect(food.name, 'Protein bar');
    });

    test('updateCustom removes a brand or a photo with a null', () async {
      final adapter = FakeAdapter([FakeReply.json(200, _food)]);

      await _client(adapter)
          .ownFoods
          .updateCustom('tc_food_1', removeBrand: true, removeImage: true);

      expect(_sentBody(adapter), {'brand': null, 'image_url': null});
    });

    test('updateCustom names the serving an edited one replaces', () async {
      final adapter = FakeAdapter([FakeReply.json(200, _food)]);

      await _client(adapter).ownFoods.updateCustom(
        'tc_food_1',
        defaultServingId: 'tc_srv_1_0',
        servings: [
          CustomServing(
            servingId: 'tc_srv_1_0',
            description: '1 bar',
            baseQuantity: TcDecimal.parse('1'),
            nutrition: _serving.nutrition,
          ),
          _serving,
        ],
      );

      final body = _sentBody(adapter);
      final servings = (body['servings']! as List<Object?>).cast<Map<String, Object?>>();
      expect(body['default_serving_id'], 'tc_srv_1_0');
      expect(servings.first['serving_id'], 'tc_srv_1_0');
      // A new serving carries no id: the server names it.
      expect(servings.last.containsKey('serving_id'), isFalse);
      // A nutrient leaves as a bare number, with the digits that were written.
      expect(utf8.decode(adapter.sent.single.body!), contains('"value":212.50'));
    });

    test('updateCustom refuses an edit of nothing, and a value with its removal',
        () {
      final adapter = FakeAdapter([]);
      final own = _client(adapter).ownFoods;
      expect(() => own.updateCustom('tc_food_1'), throwsArgumentError);
      expect(() => own.updateCustom('tc_food_1', brand: 'Own', removeBrand: true),
          throwsArgumentError);
      expect(
          () => own.updateCustom('tc_food_1',
              imageUrl: 'https://cdn.example.com/1.jpg', removeImage: true),
          throwsArgumentError);
      expect(adapter.sent, isEmpty);
    });

    test('createCustom sends the photo link', () async {
      final adapter = FakeAdapter([FakeReply.json(201, _food)]);

      final food = await _client(adapter).ownFoods.createCustom(
        name: 'Protein bar',
        imageUrl: 'https://cdn.example.com/bar.jpg',
        servings: [_serving],
      );

      expect(_sentBody(adapter)['image_url'], 'https://cdn.example.com/bar.jpg');
      expect(food.imageUrl, 'https://cdn.example.com/bar.jpg');
    });

    test('a food with no photo reads as null, and so does one sent before the field existed',
        () {
      final without = Food.fromJson(const {'food_id': 'tc_food_1', 'name': 'x'});
      expect(without.imageUrl, isNull);
    });
  });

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
