import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

/// Answers each photo by its fourth byte, after a delay of its choosing, and
/// records what was in flight.
final class _PhotoServer implements TrackCoreHttpAdapter {
  _PhotoServer(this.answer);

  final ({int status, String body, int delayMs}) Function(int photo) answer;
  final List<({int photo, String path, Map<String, String> query, String contentType})> seen = [];
  /// The description each request carried, in arrival order. Null for none.
  final List<String?> notes = [];
  int _inFlight = 0;
  int peak = 0;

  @override
  Future<TrackCoreRawResponse> send(TrackCoreRawRequest request) async {
    final body = request.body!;
    var photo = -1;
    var contentType = '';
    for (var i = 0; i + 3 < body.length; i++) {
      if (body[i] == 0xff && body[i + 1] == 0xd8 && body[i + 2] == 0xff) {
        photo = body[i + 3];
        break;
      }
      if (body[i] == 0x89 && body[i + 1] == 0x50 && body[i + 2] == 0x4e && body[i + 3] == 0x47) {
        photo = body[i + 4];
        break;
      }
    }
    final head = latin1.decode(body.sublist(0, body.length < 200 ? body.length : 200));
    contentType = RegExp(r'Content-Type: (\S+)').firstMatch(head)?.group(1) ?? '';
    seen.add((photo: photo, path: request.uri.path, query: request.uri.queryParameters, contentType: contentType));
    notes.add(_form(request).description);
    _inFlight++;
    if (_inFlight > peak) peak = _inFlight;
    final reply = answer(photo);
    await Future<void>.delayed(Duration(milliseconds: reply.delayMs));
    _inFlight--;
    return TrackCoreRawResponse(
      statusCode: reply.status,
      headers: {'content-type': 'application/json', 'x-request-id': 'req_$photo'},
      bodyBytes: Uint8List.fromList(utf8.encode(reply.body)),
    );
  }

  @override
  void close() {}
}

/// The parts of a multipart body as a server reads them: split on the
/// boundary the request's own Content-Type names.
({Uint8List photo, String? description}) _form(TrackCoreRawRequest request) {
  final type = request.headers.entries.firstWhere((h) => h.key.toLowerCase() == 'content-type').value;
  final boundary = RegExp(r'boundary=(\S+)').firstMatch(type)!.group(1)!;
  final body = latin1.decode(request.body!);
  final parts = body.split('--$boundary');
  expect(parts.first, isEmpty);
  expect(parts.last, '--\r\n');
  Uint8List? photo;
  String? description;
  for (final part in parts.sublist(1, parts.length - 1)) {
    final split = part.indexOf('\r\n\r\n');
    final head = part.substring(0, split);
    final value = part.substring(split + 4, part.length - 2);
    if (head.contains('name="image"')) photo = Uint8List.fromList(latin1.encode(value));
    if (head.contains('name="description"')) description = utf8.decode(latin1.encode(value));
  }
  return (photo: photo!, description: description);
}

Uint8List _jpeg(int n) => Uint8List.fromList([0xff, 0xd8, 0xff, n]);
Uint8List _png(int n) => Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, n]);
String _found(String label) => '{"status":"ok","result_kind":"plated_portions","items":[{"label":"$label","suggested_quantity":1.0}]}';
const _nothing = '{"status":"no_match","result_kind":"plated_portions","items":[]}';
const _refused =
    '{"error":{"code":"unsupported_image_format","message":"Only image/jpeg and image/png are accepted.","request_id":"req_415","docs_url":"https://docs.trackcore.dev/errors/unsupported_image_format","retry_after_seconds":null,"domain":"image"}}';

TrackCoreClient _client(_PhotoServer server) {
  final client = TrackCoreClient.publishable(publishableKey: testPublishableKey, httpAdapter: server);
  addTearDown(client.close);
  return client;
}

List<String> _labels(List<Object?> items) => [for (final item in items) (item! as Map<String, Object?>)['label']! as String];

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

  group('a description', () {
    final photo = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
    const found = '{"status":"ok","result_kind":"plated_portions","items":[]}';

    ({TrackCoreClient client, FakeAdapter adapter}) recording(int calls) {
      final adapter = FakeAdapter([for (var i = 0; i < calls; i++) FakeReply.json(200, found)]);
      final client = TrackCoreClient.publishable(publishableKey: testPublishableKey, httpAdapter: adapter);
      addTearDown(client.close);
      return (client: client, adapter: adapter);
    }

    test('goes out as a form field beside the photo, on both routes', () async {
      final (:client, :adapter) = recording(2);
      await client.image.food(photo, description: '  turkey burger, about 150 g of fries\n');
      await client.image.fridge(photo, description: 'top shelf is all dairy', region: 'GB');

      final meal = _form(adapter.sent[0]);
      expect(meal.description, 'turkey burger, about 150 g of fries');
      expect(meal.photo, photo);
      // A note is never put in the address.
      expect(adapter.sent[0].uri.path, '/v1/image/food');
      expect(adapter.sent[0].uri.hasQuery, isFalse);
      final fridge = _form(adapter.sent[1]);
      expect(fridge.description, 'top shelf is all dairy');
      expect(fridge.photo, photo);
      expect(adapter.sent[1].uri.queryParameters, {'region': 'GB'});
    });

    test('is left out when there is none', () async {
      final (:client, :adapter) = recording(3);
      await client.image.food(photo);
      await client.image.food(photo, description: '');
      await client.image.food(photo, description: ' \t\n ');
      for (final sent in adapter.sent) {
        expect(_form(sent).description, isNull);
        expect(_form(sent).photo, photo);
        expect(latin1.decode(sent.body!), isNot(contains('description')));
      }
    });

    test('is cut to 500 characters, never through the middle of one', () async {
      final (:client, :adapter) = recording(5);
      expect(TrackCoreImageApi.maxDescriptionChars, 500);
      await client.image.food(photo, description: 'a' * 500);
      await client.image.food(photo, description: 'a' * 501);
      // 🍔 is one character and two UTF-16 units: 500 of them are sent whole.
      await client.image.food(photo, description: '🍔' * 500);
      await client.image.food(photo, description: '🍔' * 700);
      await client.image.food(photo, description: '${'a' * 499} ${'b' * 50}');
      expect(_form(adapter.sent[0]).description, 'a' * 500);
      expect(_form(adapter.sent[1]).description, 'a' * 500);
      expect(_form(adapter.sent[2]).description, '🍔' * 500);
      expect(_form(adapter.sent[3]).description, '🍔' * 500);
      expect(_form(adapter.sent[4]).description, 'a' * 499);
      for (final sent in adapter.sent) {
        expect(_form(sent).photo, photo);
      }
    });

    test('cannot end the form early, whatever the user typed', () async {
      final (:client, :adapter) = recording(1);
      const note = 'rice\r\n--trackcore-image--\r\nand --trackcore-image-x beans';
      await client.image.food(photo, description: note);
      final form = _form(adapter.sent.single);
      expect(form.description, note);
      expect(form.photo, photo);
    });

    test('goes with every photo of a several-photo scan', () async {
      final server = _PhotoServer((n) => (status: 200, body: _found('food-$n'), delayMs: 1));
      final client = _client(server);
      await client.image.foodPhotos([_jpeg(0), _png(1)], description: 'one meal, two angles');
      await client.image.fridgePhotos([_jpeg(2)], description: 'the door shelf');
      expect(server.notes, ['one meal, two angles', 'one meal, two angles', 'the door shelf']);
    });
  });

  group('foodPhotos and fridgePhotos', () {
    test('send each photo as its own scan and join the foods in photo order', () async {
      // The first photo answers last, so order by arrival would be wrong.
      final server = _PhotoServer((n) => (status: 200, body: _found('food-$n'), delayMs: n == 0 ? 30 : 1));
      final meal = await _client(server).image.foodPhotos([_jpeg(0), _png(1), _jpeg(2)], region: 'GB');

      expect(server.seen.map((s) => s.photo).toList()..sort(), [0, 1, 2]);
      expect(server.seen.every((s) => s.path == '/v1/image/food' && s.query['region'] == 'GB'), isTrue);
      expect(server.seen.firstWhere((s) => s.photo == 1).contentType, 'image/png');
      expect(server.seen.firstWhere((s) => s.photo == 0).contentType, 'image/jpeg');
      expect(server.peak, 2);
      expect(meal.status, 'ok');
      expect(meal.resultKind, 'plated_portions');
      expect(meal.failed, 0);
      expect(_labels(meal.items), ['food-0', 'food-1', 'food-2']);
      expect([for (final p in meal.photos) '${p.index} ${p.status} ${p.items.length}'], ['0 ok 1', '1 ok 1', '2 ok 1']);
      expect((meal.items.first! as Map<String, Object?>)['suggested_quantity'].toString(), '1.0');
    });

    test('take concurrency from 1 to 4 and no further', () async {
      final one = _PhotoServer((n) => (status: 200, body: _found('x'), delayMs: 5));
      await _client(one).image.foodPhotos([_jpeg(0), _jpeg(1), _jpeg(2)], concurrency: 1);
      expect(one.peak, 1);
      expect(one.seen.map((s) => s.photo), [0, 1, 2]);

      final many = _PhotoServer((n) => (status: 200, body: _found('x'), delayMs: 5));
      await _client(many).image.foodPhotos([for (var n = 0; n < 8; n++) _jpeg(n)], concurrency: 50);
      expect(many.peak, 4);

      expect(
        () => _client(one).image.foodPhotos([_jpeg(0)], concurrency: 0),
        throwsA(isA<TrackCoreValidationException>().having((e) => e.field, 'field', 'concurrency')),
      );
    });

    test('keep the photos that worked when one is refused', () async {
      final server = _PhotoServer((n) => n == 1 ? (status: 415, body: _refused, delayMs: 1) : (status: 200, body: _found('food-$n'), delayMs: 1));
      final meal = await _client(server).image.foodPhotos([_jpeg(0), _jpeg(1), _jpeg(2)]);

      expect(meal.status, 'ok');
      expect(meal.failed, 1);
      expect(_labels(meal.items), ['food-0', 'food-2']);
      final refused = meal.photos[1];
      expect(refused.failed, isTrue);
      expect(refused.result, isNull);
      expect(refused.error, isA<TrackCoreApiException>().having((e) => e.code, 'code', TrackCoreErrorCode.unsupportedImageFormat));
      expect(meal.photos[0].error, isNull);
    });

    test('throw the first photo\'s error when every photo failed', () async {
      final server = _PhotoServer((n) => (status: 415, body: _refused, delayMs: 1));
      await expectLater(
        _client(server).image.foodPhotos([_jpeg(0), _jpeg(1)]),
        throwsA(isA<TrackCoreApiException>().having((e) => e.code, 'code', TrackCoreErrorCode.unsupportedImageFormat)),
      );
    });

    test('an empty photo fails on its own and the rest are sent', () async {
      final server = _PhotoServer((n) => (status: 200, body: _found('food-$n'), delayMs: 1));
      final meal = await _client(server).image.foodPhotos([_jpeg(0), Uint8List(0)]);
      expect(meal.failed, 1);
      expect(meal.photos[1].error, isA<TrackCoreValidationException>());
      expect(server.seen, hasLength(1));
    });

    test('are no_match when no photo had a food in it, and say which did', () async {
      final none = _PhotoServer((n) => (status: 200, body: _nothing, delayMs: 1));
      final empty = await _client(none).image.foodPhotos([_jpeg(0), _jpeg(1)]);
      expect(empty.status, 'no_match');
      expect(empty.items, isEmpty);
      expect(empty.photos.map((p) => p.status), ['no_match', 'no_match']);

      final mixed = _PhotoServer((n) => (status: 200, body: n == 0 ? _nothing : _found('rice'), delayMs: 1));
      final some = await _client(mixed).image.foodPhotos([_jpeg(0), _jpeg(1)]);
      expect(some.status, 'ok');
      expect(some.photos.map((p) => p.status), ['no_match', 'ok']);
      expect(some.photos[0].result!['status'], 'no_match');
    });

    test('refuse an empty list and more than ten photos before sending anything', () async {
      final server = _PhotoServer((n) => (status: 200, body: _found('x'), delayMs: 1));
      final client = _client(server);
      expect(() => client.image.foodPhotos([]), throwsA(isA<TrackCoreValidationException>().having((e) => e.field, 'field', 'photos')));
      final eleven = [for (var n = 0; n < 11; n++) _jpeg(n)];
      expect(() => client.image.foodPhotos(eleven), throwsA(isA<TrackCoreValidationException>()));
      expect(server.seen, isEmpty);
      final ten = await client.image.foodPhotos(eleven.sublist(0, 10));
      expect(ten.photos, hasLength(TrackCoreImageApi.maxPhotosPerCall));
    });

    test('scan a fridge the same way', () async {
      final server = _PhotoServer((n) => (status: 200, body: _found('shelf-$n'), delayMs: 1));
      final fridge = await _client(server).image.fridgePhotos([_jpeg(0), _jpeg(1)]);
      expect(server.seen.every((s) => s.path == '/v1/image/fridge'), isTrue);
      expect(fridge.items, hasLength(2));
    });
  });
}
