import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  _cookingMethod();
  _followUps();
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

  test('the locale is a query parameter, for text and for a recording', () async {
    const reply = '{"text":"a pint of milk","results":[]}';
    final adapter = FakeAdapter([
      FakeReply.json(200, reply),
      FakeReply.json(200, reply),
      FakeReply.json(200, reply),
      FakeReply.json(200, reply),
    ]);
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    await client.nlp.search('a pint of milk', locale: 'en-GB');
    await client.nlp.search('a pint of milk', locale: 'en-GB', cookingMethod: 'grilled');
    await client.nlp.fromSpeech(Uint8List.fromList([1, 2, 3]), locale: ' en-GB ');
    // A blank locale is no locale, and no locale sends no parameter at all.
    await client.nlp.search('a pint of milk', locale: '  ');

    expect(adapter.sent[0].uri.queryParameters, {'locale': 'en-GB'});
    expect(adapter.sent[1].uri.queryParameters, {'cooking_method': 'grilled', 'locale': 'en-GB'});
    expect(adapter.sent[2].uri.queryParameters, {'locale': 'en-GB'});
    expect(adapter.sent[3].uri.hasQuery, isFalse);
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

void _followUps() {
  const meal = '{"text":"2 eggs. add 1 chicken breast","transcript":"add 1 chicken breast",'
      '"items":[{"phrase":"eggs","quantity":2},{"phrase":"chicken breast","quantity":1}],"results":[]}';

  TrackCoreClient clientOver(FakeAdapter adapter) {
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
    );
    addTearDown(client.close);
    return client;
  }

  test('search sends the meal so far beside the text and reads both transcripts', () async {
    final adapter = FakeAdapter([FakeReply.json(200, meal)]);
    final body = await clientOver(adapter).nlp.search('add 1 chicken breast', context: '2 eggs');

    expect(utf8.decode(adapter.sent.single.body!), '{"text":"add 1 chicken breast","context":"2 eggs"}');
    expect(body['transcript'], 'add 1 chicken breast');
    expect(body['text'], '2 eggs. add 1 chicken breast');
    // The whole meal, not only what was added.
    final phrases = [for (final item in body['items']! as List<Object?>) (item! as Map<String, Object?>)['phrase']];
    expect(phrases, ['eggs', 'chicken breast']);
  });

  test('fromSpeech sends the meal so far as a form field beside the recording', () async {
    final adapter = FakeAdapter([FakeReply.json(200, meal)]);
    final audio = Uint8List.fromList([0x52, 0x49, 0x46, 0x46]);
    final body = await clientOver(adapter).nlp.fromSpeech(
      audio,
      context: '2 eggs.\r\n--trackcore-nlp--\r\n add 1  chicken breast',
      cookingMethod: 'boiled',
    );

    final sent = latin1.decode(adapter.sent.single.body!);
    // The context is one line, so text that looks like the end of the body
    // is only text, and the recording still follows it.
    expect(
      sent,
      startsWith('--trackcore-nlp\r\n'
          'Content-Disposition: form-data; name="context"\r\n'
          '\r\n'
          '2 eggs. --trackcore-nlp-- add 1 chicken breast\r\n'
          '--trackcore-nlp\r\n'
          'Content-Disposition: form-data; name="audio"; filename="speech.wav"\r\n'),
    );
    expect(sent, endsWith('RIFF\r\n--trackcore-nlp--\r\n'));
    expect(adapter.sent.single.uri.queryParameters['cooking_method'], 'boiled');
    expect(body['transcript'], 'add 1 chicken breast');
  });

  test('a context in another script arrives as UTF-8', () async {
    final adapter = FakeAdapter([FakeReply.json(200, meal)]);
    await clientOver(adapter).nlp.fromSpeech(Uint8List.fromList([0x52]), context: 'zwei Brötchen');
    expect(utf8.decode(adapter.sent.single.body!, allowMalformed: true), contains('zwei Brötchen\r\n'));
  });

  test('no context is sent for a first sentence, or for a blank one', () async {
    for (final context in [null, '', '  \n ']) {
      final adapter = FakeAdapter([
        FakeReply.json(200, '{"text":"oats","results":[]}'),
        FakeReply.json(200, '{"text":"oats","results":[]}'),
      ]);
      final client = clientOver(adapter);
      await client.nlp.search('oats', context: context);
      await client.nlp.fromSpeech(Uint8List.fromList([0x52]), context: context);

      expect(utf8.decode(adapter.sent[0].body!), '{"text":"oats"}');
      expect(latin1.decode(adapter.sent[1].body!), isNot(contains('name="context"')));
    }
  });

  test('a response from before follow-ups reads transcript as the text', () async {
    final adapter = FakeAdapter([FakeReply.json(200, '{"text":"oats","results":[]}')]);
    final body = await clientOver(adapter).nlp.search('oats');
    expect(body['transcript'], 'oats');
  });

  test('a silent follow-up keeps its empty transcript', () async {
    final adapter = FakeAdapter([
      FakeReply.json(200, '{"text":"2 eggs","transcript":"","items":[],"results":[]}'),
    ]);
    final body = await clientOver(adapter).nlp.search('', context: '2 eggs');
    expect(body['transcript'], '');
    expect(body['text'], '2 eggs');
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
