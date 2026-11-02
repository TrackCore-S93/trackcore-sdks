import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  test('food posts the photo and keeps 138.000', () async {
    const recognition =
        '{"status":"ok","result_kind":"plated_portions","items":[{"suggested_quantity":1.0,"food":{"servings":[{"nutrition":{"energy":{"value":138.000}}}]}}]}';
    final adapter = FakeAdapter([FakeReply.json(200, recognition)]);
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    final photo = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
    final result = await client.image.food(
      photo,
      filename: 'meal.jpg',
      region: 'US',
      language: 'en',
    );

    expect(adapter.sent, hasLength(1));
    final sent = adapter.sent.single;
    expect(sent.method, 'POST');
    expect(sent.uri.path, '/v1/image/food');
    expect(sent.uri.queryParameters['region'], 'US');
    expect(sent.uri.queryParameters['language'], 'en');
    expect(sent.headers['content-type'], startsWith('multipart/form-data'));
    expect(sent.body, containsAll(photo));
    final items = result['items']! as List<Object?>;
    final item = items.single! as Map<String, Object?>;
    final food = item['food']! as Map<String, Object?>;
    final servings = food['servings']! as List<Object?>;
    final nutrition = (servings.single! as Map<String, Object?>)['nutrition']! as Map<String, Object?>;
    final energy = nutrition['energy']! as Map<String, Object?>;
    expect(energy['value'].toString(), '138.000');
    expect(item['suggested_quantity'].toString(), '1.0');
  });

  test('fridge posts to the fridge route', () async {
    final adapter = FakeAdapter([FakeReply.json(200, '{"status":"no_match","result_kind":"owned_ingredients","items":[]}')]);
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    await client.image.fridge(Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]));
    expect(adapter.sent.single.uri.path, '/v1/image/fridge');
  });
}
