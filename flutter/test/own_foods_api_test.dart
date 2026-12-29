import 'dart:convert';
import 'dart:typed_data';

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

/// The same food after TrackCore stored a photo for it: two links.
final _stored = _food.replaceFirst(
    '"image_url":"https://cdn.example.com/bar.jpg",',
    '"image_url":"https://files.example.com/my-foods/aa.jpg",'
        '"image_small_url":"https://files.example.com/my-foods/aa_512.jpg",');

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
      expect(without.imageSmallUrl, isNull);
    });
  });

  group('a food\'s photo, stored by TrackCore', () {
    final photo = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);

    test('uploadImage sends the file as it is and reads both links', () async {
      final adapter = FakeAdapter([FakeReply.json(200, _stored)]);

      final food = await _client(adapter).ownFoods.uploadImage('tc_food_1', photo);

      final sent = adapter.sent.single;
      expect(sent.method, 'PUT');
      expect(sent.uri.path, '/v1/foods/custom/tc_food_1/image');
      expect(sent.headers['content-type'], 'application/octet-stream');
      expect(sent.body, photo);
      expect(food.imageUrl, 'https://files.example.com/my-foods/aa.jpg');
      expect(food.imageSmallUrl, 'https://files.example.com/my-foods/aa_512.jpg');
    });

    test('uploadImage refuses an empty photo and an empty id before sending',
        () {
      final adapter = FakeAdapter([]);
      final own = _client(adapter).ownFoods;
      expect(() => own.uploadImage('tc_food_1', Uint8List(0)), throwsArgumentError);
      expect(() => own.uploadImage('', photo), throwsArgumentError);
      expect(() => own.removeImage(''), throwsArgumentError);
      expect(adapter.sent, isEmpty);
    });

    test('a photo the server cannot take is an exception with its reason',
        () async {
      final adapter = FakeAdapter([
        FakeReply.json(
            415,
            '{"error":{"code":"unsupported_image_format","message":"This photo format is not supported.",'
            '"request_id":"req_1","docs_url":"https://docs.example.com/e","retry_after_seconds":null,'
            '"reason":"food_image_format_unsupported"}}'),
      ]);

      await expectLater(
        _client(adapter).ownFoods.uploadImage('tc_food_1', photo),
        throwsA(isA<TrackCoreApiException>()
            .having((e) => e.httpStatus, 'httpStatus', 415)
            .having((e) => e.reason, 'reason', 'food_image_format_unsupported')),
      );
    });

    test('createCustom with a photo creates the food, then sends the photo',
        () async {
      final adapter = FakeAdapter(
          [FakeReply.json(201, _food), FakeReply.json(200, _stored)]);

      final food = await _client(adapter).ownFoods.createCustom(
          name: 'Protein bar', image: photo, servings: [_serving]);

      expect(adapter.sent.map((r) => '${r.method} ${r.uri.path}'), [
        'POST /v1/foods/custom',
        'PUT /v1/foods/custom/tc_food_1/image',
      ]);
      final created =
          jsonDecode(utf8.decode(adapter.sent.first.body!)) as Map<String, Object?>;
      expect(created.containsKey('image_url'), isFalse);
      expect(adapter.sent.last.body, photo);
      expect(food.imageSmallUrl, 'https://files.example.com/my-foods/aa_512.jpg');
    });

    test('createCustom removes the food again when its photo cannot be stored',
        () async {
      final adapter = FakeAdapter([
        FakeReply.json(201, _food),
        FakeReply.json(
            502,
            '{"error":{"code":"upstream_unavailable","message":"The photo could not be stored.",'
            '"request_id":"req_2","docs_url":"https://docs.example.com/e","retry_after_seconds":null,'
            '"upstream":"storage"}}'),
        FakeReply.json(200,
            '{"deleted":true,"food_id":"tc_food_1","request_id":"req_3"}'),
      ]);

      await expectLater(
        _client(adapter)
            .ownFoods
            .createCustom(name: 'Protein bar', image: photo, servings: [_serving]),
        throwsA(isA<TrackCoreApiException>()
            .having((e) => e.httpStatus, 'httpStatus', 502)),
      );
      expect(adapter.sent.map((r) => '${r.method} ${r.uri.path}'), [
        'POST /v1/foods/custom',
        'PUT /v1/foods/custom/tc_food_1/image',
        'DELETE /v1/foods/custom/tc_food_1',
      ]);
    });

    test('updateCustom applies the other changes first, then the photo',
        () async {
      final adapter = FakeAdapter(
          [FakeReply.json(200, _food), FakeReply.json(200, _stored)]);

      final food = await _client(adapter)
          .ownFoods
          .updateCustom('tc_food_1', name: 'Protein bar', image: photo);

      expect(adapter.sent.map((r) => '${r.method} ${r.uri.path}'), [
        'PATCH /v1/foods/custom/tc_food_1',
        'PUT /v1/foods/custom/tc_food_1/image',
      ]);
      expect(jsonDecode(utf8.decode(adapter.sent.first.body!)),
          {'name': 'Protein bar'});
      expect(food.imageUrl, 'https://files.example.com/my-foods/aa.jpg');
    });

    test('updateCustom with only a photo sends only the photo', () async {
      final adapter = FakeAdapter([FakeReply.json(200, _stored)]);

      await _client(adapter).ownFoods.updateCustom('tc_food_1', image: photo);

      expect(adapter.sent.single.method, 'PUT');
    });

    test('a photo is said one way in one call', () {
      final adapter = FakeAdapter([]);
      final own = _client(adapter).ownFoods;
      const link = 'https://cdn.example.com/1.jpg';
      expect(
          () => own.createCustom(
              name: 'x', image: photo, imageUrl: link, servings: [_serving]),
          throwsArgumentError);
      expect(() => own.updateCustom('tc_food_1', image: photo, imageUrl: link),
          throwsArgumentError);
      expect(() => own.updateCustom('tc_food_1', image: photo, removeImage: true),
          throwsArgumentError);
      expect(() => own.updateRecipe('tc_food_1', image: photo, imageUrl: link),
          throwsArgumentError);
      expect(() => own.updateCustom('tc_food_1', image: Uint8List(0)),
          throwsArgumentError);
      expect(adapter.sent, isEmpty);
    });

    test('a read after a photo change is the food as it now is, not the cached one',
        () async {
      final adapter = FakeAdapter([
        FakeReply.json(200, _food, headers: {'etag': 'W/"abc"'}),
        FakeReply.json(200, _stored),
        FakeReply.json(200, _stored, headers: {'etag': 'W/"def"'}),
        FakeReply.json(200, _food),
        FakeReply.json(200, _food, headers: {'etag': 'W/"ghi"'}),
        FakeReply.json(200,
            '{"deleted":true,"food_id":"tc_food_1","request_id":"req_3"}'),
        FakeReply.json(200, _food, headers: {'etag': 'W/"jkl"'}),
      ]);
      final client = _client(adapter);

      // Inside the cache's freshness window a second read makes no call.
      await client.foods.get('tc_food_1');
      await client.foods.get('tc_food_1');
      expect(adapter.sent, hasLength(1));

      await client.ownFoods.uploadImage('tc_food_1', photo);
      final afterUpload = await client.foods.get('tc_food_1');
      expect(afterUpload.imageUrl, 'https://files.example.com/my-foods/aa.jpg');

      await client.ownFoods.updateCustom('tc_food_1', name: 'Protein bar');
      await client.foods.get('tc_food_1');
      await client.ownFoods.deleteCustom('tc_food_1');
      await client.foods.get('tc_food_1');

      expect(adapter.sent.map((r) => '${r.method} ${r.uri.path}'), [
        'GET /v1/foods/tc_food_1',
        'PUT /v1/foods/custom/tc_food_1/image',
        'GET /v1/foods/tc_food_1',
        'PATCH /v1/foods/custom/tc_food_1',
        'GET /v1/foods/tc_food_1',
        'DELETE /v1/foods/custom/tc_food_1',
        'GET /v1/foods/tc_food_1',
      ]);
    });

    test('removeImage clears the photo', () async {
      final adapter = FakeAdapter([FakeReply.json(200, _food)]);

      await _client(adapter).ownFoods.removeImage('tc_food_1');

      final sent = adapter.sent.single;
      expect(sent.method, 'PATCH');
      expect(sent.uri.path, '/v1/foods/custom/tc_food_1');
      expect(_sentBody(adapter), {'image_url': null});
    });

    test('a recipe takes a photo on create and on edit', () async {
      final adapter = FakeAdapter([
        FakeReply.json(201, _food),
        FakeReply.json(200, _stored),
        FakeReply.json(200, _stored),
        FakeReply.json(200, _food),
        FakeReply.json(201, _food),
      ]);
      final own = _client(adapter).ownFoods;
      final ingredients = [
        RecipeIngredient(
            foodId: 'tc_food_9',
            servingId: 'tc_srv_9_0',
            quantity: TcDecimal.parse('1')),
      ];

      final made = await own.createRecipe(
          name: 'Bowl',
          recipeServings: TcDecimal.parse('2'),
          ingredients: ingredients,
          image: photo);
      expect(made.imageSmallUrl, 'https://files.example.com/my-foods/aa_512.jpg');
      await own.updateRecipe('tc_food_1', image: photo);
      await own.updateRecipe('tc_food_1', removeImage: true);
      await own.createRecipe(
          name: 'Bowl',
          recipeServings: TcDecimal.parse('2'),
          ingredients: ingredients,
          imageUrl: 'https://cdn.example.com/bowl.jpg');

      expect(adapter.sent.map((r) => '${r.method} ${r.uri.path}'), [
        'POST /v1/foods/recipes',
        'PUT /v1/foods/custom/tc_food_1/image',
        'PUT /v1/foods/custom/tc_food_1/image',
        'PATCH /v1/foods/custom/tc_food_1',
        'POST /v1/foods/recipes',
      ]);
      expect(jsonDecode(utf8.decode(adapter.sent[3].body!)), {'image_url': null});
      final linked =
          jsonDecode(utf8.decode(adapter.sent[4].body!)) as Map<String, Object?>;
      expect(linked['image_url'], 'https://cdn.example.com/bowl.jpg');
      final first =
          jsonDecode(utf8.decode(adapter.sent[0].body!)) as Map<String, Object?>;
      expect(first.containsKey('image_url'), isFalse);
    });

    test('a search result of the user\'s own foods carries both links', () {
      final hit = OwnFoodSearchResult.fromJson(const {
        'food_id': 'tc_food_1',
        'food_type': 'custom_food',
        'name': 'Protein bar',
        'image_url': 'https://files.example.com/my-foods/aa.jpg',
        'image_small_url': 'https://files.example.com/my-foods/aa_512.jpg',
        'updated_at': '2026-12-28T10:00:00Z',
      });
      expect(hit.imageUrl, 'https://files.example.com/my-foods/aa.jpg');
      expect(hit.imageSmallUrl, 'https://files.example.com/my-foods/aa_512.jpg');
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
