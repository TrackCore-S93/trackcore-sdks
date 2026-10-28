/// Loading the captured responses, and a fake adapter to serve them through.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:trackcore/trackcore.dart';

/// The captured response files. See `test/fixtures/README.md`.
abstract final class Fixtures {
  /// `GET /v1/foods/tc_food_0H0MSKADSH7000000000000000` — 200.
  static const String foodDetail = 'food_detail.json';

  /// `GET /v1/foods/search?q=apple&page_size=2` — 200.
  static const String searchApple = 'search_apple_page_size_2.json';

  /// `GET /v1/foods?ids=<one real>,not_a_food_id` — 200, one missing.
  static const String foodsBatch = 'foods_batch.json';

  /// `GET /healthz` — 200.
  static const String healthz = 'healthz.json';

  /// 400 `query_too_short`.
  static const String errorQueryTooShort = 'error_query_too_short.json';

  /// 410 `food_gone`.
  static const String errorFoodGone = 'error_food_gone.json';

  /// 404 `resource_not_found`.
  static const String errorResourceNotFound = 'error_resource_not_found.json';

  /// 502 `upstream_unavailable`.
  static const String errorUpstreamUnavailable =
      'error_upstream_unavailable.json';

  /// The food id the captured detail response is for.
  static const String appleFoodId = 'tc_food_0H0MSKADSH7000000000000000';

  /// The raw bytes of a fixture, exactly as the server sent them.
  static Uint8List bytes(String name) =>
      File('test/fixtures/$name').readAsBytesSync();

  /// A fixture as text, exactly as the server sent it.
  static String text(String name) => File('test/fixtures/$name').readAsStringSync();

  /// A fixture decoded by the SDK's own exact decoder.
  static Map<String, Object?> object(String name) =>
      TcJson.decodeObject(text(name));
}

/// One canned response for [FakeAdapter].
final class FakeReply {
  /// A reply with a JSON body.
  FakeReply.json(
    this.statusCode,
    String body, {
    Map<String, String> headers = const {},
  })  : bodyBytes = Uint8List.fromList(utf8.encode(body)),
        headers = {
          'content-type': 'application/json',
          'x-request-id': 'req_test',
          ...headers,
        };

  /// A reply whose body came from a captured fixture.
  factory FakeReply.fixture(
    int statusCode,
    String name, {
    Map<String, String> headers = const {},
  }) =>
      FakeReply.json(statusCode, Fixtures.text(name), headers: headers);

  /// A reply with a body that is not a TrackCore envelope at all.
  FakeReply.raw(
    this.statusCode,
    String body, {
    String contentType = 'text/html',
  })  : bodyBytes = Uint8List.fromList(utf8.encode(body)),
        headers = {'content-type': contentType};

  /// A 304 with no body.
  FakeReply.notModified({required String etag})
      : statusCode = 304,
        bodyBytes = Uint8List(0),
        headers = {'etag': etag, 'x-request-id': 'req_test_304'};

  /// The status to answer with.
  final int statusCode;

  /// The body bytes.
  final Uint8List bodyBytes;

  /// Lower-cased response headers.
  final Map<String, String> headers;
}

/// An adapter that replays a scripted list of replies and records the requests.
///
/// Every reply is consumed in order. A failure is scripted by putting a
/// [TrackCoreAdapterException] in the list instead of a [FakeReply].
final class FakeAdapter implements TrackCoreHttpAdapter {
  /// Creates an adapter that answers with [replies], in order.
  FakeAdapter(this.replies);

  /// Creates an adapter that answers every request with the same reply.
  FakeAdapter.always(Object reply)
      : replies = <Object>[],
        _repeating = reply;

  /// The scripted replies. Each is a [FakeReply] or a
  /// [TrackCoreAdapterException].
  final List<Object> replies;
  Object? _repeating;

  /// Every request this adapter was asked to send, in order.
  final List<TrackCoreRawRequest> sent = [];

  /// Whether [close] has been called.
  bool closed = false;

  @override
  Future<TrackCoreRawResponse> send(TrackCoreRawRequest request) async {
    sent.add(request);
    final next = _repeating ??
        (replies.isEmpty
            ? throw StateError('FakeAdapter ran out of replies')
            : replies.removeAt(0));
    if (next is TrackCoreAdapterException) throw next;
    final reply = next as FakeReply;
    return TrackCoreRawResponse(
      statusCode: reply.statusCode,
      headers: reply.headers,
      bodyBytes: reply.bodyBytes,
    );
  }

  @override
  void close() => closed = true;
}

/// A publishable key of the right shape, for tests.
String get testPublishableKey => 'tc_pk_test_${'a' * 40}';

/// A secret key of the right shape, for tests.
String get testSecretKey => 'tc_sk_live_${'b' * 44}';
