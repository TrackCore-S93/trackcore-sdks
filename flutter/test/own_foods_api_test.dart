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
  group('recipes: ingredients on every read, and a rename in place', () {
    const recipe = '{"food_id":"tc_food_9","food_type":"recipe","name":"Monday breakfast","brand":null,'
        '"image_url":null,'
        '"servings":[{"serving_id":"tc_srv_9_0","serving_id_version":1,"description":"1 serving","household_unit":null,'
        '"base_quantity":1,"metric_amount":null,"metric_unit":null,"gram_weight_per_household_unit":null,'
        '"is_metric_default":false,"is_synthesised":true,"nutrition":{"energy":{"value":239.0,"unit":"kcal"}}}],'
        '"default_serving_id":"tc_srv_9_0","measurements":[],'
        '"package_quantity":null,"package_unit":null,"servings_per_container":null,'
        '"data_quality":"ok",'
        '"ingredients":['
        '{"food_id":"tc_food_1","serving_id":"tc_srv_1_0","quantity":40,"note":null,"name":"Porridge oats"},'
        '{"food_id":"tc_food_0H0MSKADSH7000000000000000","serving_id":"fs:35718:58449","quantity":0.50,"note":"peeled","name":"Apples"},'
        '{"food_id":"tc_food_0H0WRKJC1J6RTKE00000000000","serving_id":"fs:1:2","quantity":1,"note":null,"name":null}],'
        '"directions":null,"recipe_servings":2,'
        '"energy_reconciliation":null,"tolerance_version":null,'
        '"provenance":{"source":"computed","upstream_id":null,"upstream_version":null,"fields":{}},'
        '"updated_at":"2026-12-07T10:00:00Z","etag":"W/\\"r1\\""}';

    test('a recipe carries its ingredients, typed, quantities as written',
        () async {
      final adapter = FakeAdapter([FakeReply.json(200, recipe)]);
      final food = await _client(adapter).foods.get('tc_food_9');

      final lines = food.ingredients!;
      expect(lines, hasLength(3));
      expect(lines[0].name, 'Porridge oats');
      expect(lines[0].foodId, 'tc_food_1');
      expect(lines[0].servingId, 'tc_srv_1_0');
      expect(lines[0].quantity.toString(), '40');
      expect(lines[0].note, isNull);
      // 0.50 stays 0.50: a quantity is never a double.
      expect(lines[1].quantity.toString(), '0.50');
      expect(lines[1].note, 'peeled');
      // A name that could not be learned is null, and the line is still there.
      expect(lines[2].name, isNull);
      expect(lines[2].foodId, 'tc_food_0H0WRKJC1J6RTKE00000000000');
    });

    test('a food that is not a recipe has null ingredients', () async {
      final adapter = FakeAdapter([FakeReply.json(200, _food)]);
      expect((await _client(adapter).foods.get('tc_food_1')).ingredients,
          isNull);
    });

    test('updateRecipe renames with one PATCH and keeps the id', () async {
      final adapter = FakeAdapter([FakeReply.json(200, recipe)]);

      final food = await _client(adapter)
          .ownFoods
          .updateRecipe('tc_food_9', name: 'Monday breakfast');

      expect(adapter.sent.single.method, 'PATCH');
      expect(adapter.sent.single.uri.path, '/v1/foods/custom/tc_food_9');
      expect(_sentBody(adapter), {'name': 'Monday breakfast'});
      expect(food.foodId, 'tc_food_9');
      expect(food.ingredients, hasLength(3));
    });

    test('updateRecipe sets or removes the brand and sends nothing else',
        () async {
      final adapter = FakeAdapter(
          [FakeReply.json(200, recipe), FakeReply.json(200, recipe)]);
      final client = _client(adapter);

      await client.ownFoods.updateRecipe('tc_food_9', removeBrand: true);
      expect(jsonDecode(utf8.decode(adapter.sent[0].body!)), {'brand': null});

      await client.ownFoods
          .updateRecipe('tc_food_9', name: 'A', brand: 'Home');
      expect(jsonDecode(utf8.decode(adapter.sent[1].body!)),
          {'name': 'A', 'brand': 'Home'});
    });

    test('updateRecipe refuses nothing-to-change before sending', () async {
      final adapter = FakeAdapter([]);
      final client = _client(adapter);

      expect(() => client.ownFoods.updateRecipe('tc_food_9'),
          throwsArgumentError);
      expect(() => client.ownFoods.updateRecipe('', name: 'x'),
          throwsArgumentError);
      expect(
          () => client.ownFoods
              .updateRecipe('tc_food_9', brand: 'Home', removeBrand: true),
          throwsArgumentError);
      expect(adapter.sent, isEmpty);
    });
  });
}
