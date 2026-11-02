import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  test('extract posts the photo and returns the extraction', () async {
    const extraction =
        '{"status":"ok","is_product_label":true,"food":{"servings":[{"nutrition":{"energy":{"value":250.000,"unit":"kcal"}}}]},"field_confidence":{"energy":0.90}}';
    final adapter = FakeAdapter([FakeReply.json(200, extraction)]);
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    final photo = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
    final result = await client.label.extract(photo, filename: 'label.jpg');

    expect(adapter.sent, hasLength(1));
    final sent = adapter.sent.single;
    expect(sent.method, 'POST');
    expect(sent.uri.path, '/v1/label');
    expect(sent.headers['content-type'], startsWith('multipart/form-data'));
    expect(sent.body, containsAll(photo));
    final food = result['food']! as Map<String, Object?>;
    final servings = food['servings']! as List<Object?>;
    final nutrition = (servings.single! as Map<String, Object?>)['nutrition']! as Map<String, Object?>;
    final energy = nutrition['energy']! as Map<String, Object?>;
    expect(energy['value'].toString(), '250.000');
    final confidence = result['field_confidence']! as Map<String, Object?>;
    expect(confidence['energy'].toString(), '0.90');
  });

  test('an empty photo is refused before a request', () async {
    final adapter = FakeAdapter.always(FakeReply.json(200, '{}'));
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    await expectLater(
      client.label.extract(Uint8List(0)),
      throwsA(isA<TrackCoreValidationException>()),
    );
    expect(adapter.sent, isEmpty);
  });
}
