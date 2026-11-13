import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  _cookingMethod();
  test('search posts the transcript and keeps 138.000', () async {
    const result =
        '{"text":"chicken salad","page_size":10,"results":[{"servings":[{"nutrition":{"energy":{"value":138.000}}}]}]}';
    final adapter = FakeAdapter([FakeReply.json(200, result)]);
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    final body = await client.nlp.search('chicken salad');

    expect(adapter.sent.single.method, 'POST');
    expect(adapter.sent.single.uri.path, '/v1/nlp');
    expect(adapter.sent.single.headers['content-type'], 'application/json');
    expect(body['text'], 'chicken salad');
    expect(body['page_size'].toString(), '10');
    final rows = body['results']! as List<Object?>;
    final serving = ((rows.single! as Map<String, Object?>)['servings']! as List<Object?>).single! as Map<String, Object?>;
    final nutrition = serving['nutrition']! as Map<String, Object?>;
    final energy = nutrition['energy']! as Map<String, Object?>;
    expect(energy['value'].toString(), '138.000');
  });

  test('fromSpeech posts the recording', () async {
    final adapter = FakeAdapter([FakeReply.json(200, '{"text":"oats","results":[]}')]);
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    final audio = Uint8List.fromList([0x52, 0x49, 0x46, 0x46]);
    await client.nlp.fromSpeech(audio);
    expect(adapter.sent.single.headers['content-type'], startsWith('multipart/form-data'));
    expect(adapter.sent.single.body, containsAll(audio));
  });
}

void _cookingMethod() {
  test('search sends cookingMethod as the cooking_method query parameter', () async {
    final adapter = FakeAdapter([
      FakeReply.json(200, '{"text":"chicken breast","cooking_method":"grilled","items":[],"results":[]}'),
    ]);
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    final body = await client.nlp.search('chicken breast', cookingMethod: 'grilled');

    expect(adapter.sent.single.uri.path, '/v1/nlp');
    expect(adapter.sent.single.uri.queryParameters['cooking_method'], 'grilled');
    expect(body['cooking_method'], 'grilled');
  });
}
