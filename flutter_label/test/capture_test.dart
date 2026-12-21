import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trackcore/trackcore.dart';
import 'package:trackcore_label/trackcore_label.dart';

void main() {
  test('content type follows the file, and an unknown type is jpeg', () {
    expect(
      trackCoreLabelContentType(mimeType: 'image/png', filename: 'label.jpg'),
      'image/png',
    );
    expect(
      trackCoreLabelContentType(mimeType: 'IMAGE/HEIF', filename: 'label.bin'),
      'image/heic',
    );
    expect(
      trackCoreLabelContentType(filename: 'panel.webp'),
      'image/webp',
    );
    expect(
      trackCoreLabelContentType(filename: 'panel'),
      'image/jpeg',
    );
  });

  test('cancelling the picker does not send a photo', () async {
    final adapter = _RecordingAdapter();
    final client = TrackCoreClient.publishable(
      publishableKey: 'tc_pk_test_${'a' * 40}',
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    final result = await captureLabel(
      client: client,
      source: TrackCoreLabelSource.camera,
      photos: _Cancelled(),
    );

    expect(result, isNull);
    expect(adapter.sent, isEmpty);
  });

  test('a picked photo is posted', () async {
    final adapter = _RecordingAdapter(
      statusCode: 200,
      body: '{"status":"not_a_label","is_product_label":false,"food":null}',
    );
    final client = TrackCoreClient.publishable(
      publishableKey: 'tc_pk_test_${'a' * 40}',
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    final result = await captureLabel(
      client: client,
      source: TrackCoreLabelSource.gallery,
      photos: _Fixed(Uint8List.fromList([1, 2, 3, 4])),
    );

    expect(result, isNotNull);
    expect(adapter.sent, hasLength(1));
    expect(adapter.sent.single.method, 'POST');
    expect(adapter.sent.single.body, containsAll([1, 2, 3, 4]));
  });

  test('a meal photo is posted to food recognition', () async {
    final adapter = _RecordingAdapter(
      statusCode: 200,
      body: '{"status":"ok","result_kind":"plated_portions","items":[]}',
    );
    final client = TrackCoreClient.publishable(
      publishableKey: 'tc_pk_test_${'a' * 40}',
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    final result = await captureFood(
      client: client,
      source: TrackCoreLabelSource.camera,
      photos: _Fixed(Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9])),
      region: 'US',
    );

    expect(result, isNotNull);
    expect(adapter.sent.single.uri.path, '/v1/image/food');
    expect(adapter.sent.single.uri.queryParameters['region'], 'US');
  });

  test("the user's note about the photo is sent with it", () async {
    final adapter = _RecordingAdapter(
      statusCode: 200,
      body: '{"status":"ok","result_kind":"plated_portions","items":[]}',
    );
    final client = TrackCoreClient.publishable(
      publishableKey: 'tc_pk_test_${'a' * 40}',
      httpAdapter: adapter,
    );
    addTearDown(client.close);
    final picked = _Fixed(Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]));

    await captureFood(
      client: client,
      source: TrackCoreLabelSource.camera,
      photos: picked,
      description: 'turkey burger, about 150 g of fries',
    );
    await captureFridge(
      client: client,
      source: TrackCoreLabelSource.gallery,
      photos: picked,
      description: 'top shelf is all dairy',
    );
    await captureFood(client: client, source: TrackCoreLabelSource.camera, photos: picked);

    String body(int at) => latin1.decode(adapter.sent[at].body!);
    expect(adapter.sent[0].uri.path, '/v1/image/food');
    expect(body(0), contains('name="description"\r\n\r\nturkey burger, about 150 g of fries\r\n--'));
    expect(adapter.sent[1].uri.path, '/v1/image/fridge');
    expect(body(1), contains('name="description"\r\n\r\ntop shelf is all dairy\r\n--'));
    expect(body(2), isNot(contains('description')));
  });

  test('a photo that is not jpeg or png is not sent', () async {
    final adapter = _RecordingAdapter();
    final client = TrackCoreClient.publishable(
      publishableKey: 'tc_pk_test_${'a' * 40}',
      httpAdapter: adapter,
    );
    addTearDown(client.close);

    await expectLater(
      captureFridge(
        client: client,
        source: TrackCoreLabelSource.gallery,
        photos: _Fixed(Uint8List.fromList([1, 2, 3, 4])),
      ),
      throwsA(isA<TrackCoreValidationException>()),
    );
    expect(adapter.sent, isEmpty);
  });

  group('captureFoodPhotos and captureFridgePhotos', () {
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
    final png = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    const found = '{"status":"ok","result_kind":"food","items":[{"label":"rice"}]}';

    TrackCoreClient clientOver(_RecordingAdapter adapter) {
      final client = TrackCoreClient.publishable(publishableKey: 'tc_pk_test_${'a' * 40}', httpAdapter: adapter);
      addTearDown(client.close);
      return client;
    }

    test('the gallery is asked for several photos at meal size and each is scanned', () async {
      final adapter = _RecordingAdapter(statusCode: 200, body: found);
      final gallery = _Gallery([jpeg, png]);
      final meal = await captureFoodPhotos(client: clientOver(adapter), photos: gallery, limit: 5, region: 'GB');

      expect(gallery.asked, [(limit: 5, maxWidth: 512, imageQuality: 85)]);
      expect(adapter.sent, hasLength(2));
      expect(adapter.sent.every((r) => r.uri.path == '/v1/image/food' && r.uri.queryParameters['region'] == 'GB'), isTrue);
      expect(meal!.status, 'ok');
      expect(meal.items, hasLength(2));
      expect(meal.failed, 0);
    });

    test('ten photos by default, and the fridge route', () async {
      final adapter = _RecordingAdapter(statusCode: 200, body: found);
      final gallery = _Gallery([jpeg]);
      await captureFridgePhotos(client: clientOver(adapter), photos: gallery);
      expect(gallery.asked.single.limit, 10);
      expect(adapter.sent.single.uri.path, '/v1/image/fridge');
    });

    test('nothing past the limit is sent when a gallery ignores it', () async {
      final adapter = _RecordingAdapter(statusCode: 200, body: found);
      await captureFoodPhotos(client: clientOver(adapter), photos: _Gallery([jpeg, jpeg, jpeg]), limit: 2);
      expect(adapter.sent, hasLength(2));
    });

    test('cancelling sends nothing', () async {
      final adapter = _RecordingAdapter(statusCode: 200, body: found);
      expect(await captureFoodPhotos(client: clientOver(adapter), photos: _Gallery(null)), isNull);
      expect(adapter.sent, isEmpty);
    });

    test('one photo that is not jpeg or png refuses the whole selection', () async {
      final adapter = _RecordingAdapter(statusCode: 200, body: found);
      await expectLater(
        captureFoodPhotos(client: clientOver(adapter), photos: _Gallery([jpeg, Uint8List.fromList([1, 2, 3, 4])])),
        throwsA(isA<TrackCoreValidationException>().having((e) => e.code, 'code', TrackCoreErrorCode.unsupportedImageFormat)),
      );
      expect(adapter.sent, isEmpty);
    });

    test('a limit outside 1 to 10 is refused before the gallery opens', () async {
      final adapter = _RecordingAdapter(statusCode: 200, body: found);
      final gallery = _Gallery([jpeg]);
      for (final limit in [0, 11]) {
        await expectLater(
          captureFoodPhotos(client: clientOver(adapter), photos: gallery, limit: limit),
          throwsA(isA<TrackCoreValidationException>().having((e) => e.field, 'field', 'limit')),
        );
      }
      expect(gallery.asked, isEmpty);
    });
  });
}

final class _Gallery implements TrackCoreGalleryPhotos {
  _Gallery(this.photos);

  final List<Uint8List>? photos;
  final List<({int limit, int maxWidth, int imageQuality})> asked = [];

  @override
  Future<List<TrackCoreLabelPhoto>?> pickMany({
    required int limit,
    int maxWidth = 2000,
    int imageQuality = 90,
  }) async {
    asked.add((limit: limit, maxWidth: maxWidth, imageQuality: imageQuality));
    return photos == null
        ? null
        : [for (final bytes in photos!) TrackCoreLabelPhoto(bytes: bytes, filename: 'IMG.JPG', contentType: 'image/jpeg')];
  }
}


final class _Cancelled implements TrackCoreLabelPhotos {
  @override
  Future<TrackCoreLabelPhoto?> pick(
    TrackCoreLabelSource source, {
    int maxWidth = 2000,
    int imageQuality = 90,
  }) async =>
      null;
}

final class _Fixed implements TrackCoreLabelPhotos {
  _Fixed(this.bytes);

  final Uint8List bytes;

  @override
  Future<TrackCoreLabelPhoto?> pick(
    TrackCoreLabelSource source, {
    int maxWidth = 2000,
    int imageQuality = 90,
  }) async {
    return TrackCoreLabelPhoto(
      bytes: bytes,
      filename: 'label.jpg',
      contentType: 'image/jpeg',
    );
  }
}

final class _RecordingAdapter implements TrackCoreHttpAdapter {
  _RecordingAdapter({this.statusCode = 500, this.body = '{}'});

  final int statusCode;
  final String body;
  final List<TrackCoreRawRequest> sent = [];

  @override
  Future<TrackCoreRawResponse> send(TrackCoreRawRequest request) async {
    sent.add(request);
    return TrackCoreRawResponse(
      statusCode: statusCode,
      headers: const {
        'content-type': 'application/json',
        'x-request-id': 'req_test',
      },
      bodyBytes: Uint8List.fromList(body.codeUnits),
    );
  }

  @override
  void close() {}
}
