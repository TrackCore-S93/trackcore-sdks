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
