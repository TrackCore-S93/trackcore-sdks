/// The default HTTP adapter on the web, over the browser's own `fetch`.
///
/// Written against `dart:js_interop` rather than `package:http` or
/// `package:web` so that the core package keeps a runtime dependency list of
/// zero (SDK-F1). `dart:js_interop` is part of the Dart SDK.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'http_adapter.dart';

/// Builds the adapter this platform uses when the caller supplies none.
TrackCoreHttpAdapter createDefaultAdapter() => FetchHttpAdapter();

@JS('fetch')
external JSPromise<_FetchResponse> _fetch(String input, _FetchInit init);

extension type _FetchInit._(JSObject _) implements JSObject {
  external factory _FetchInit({
    String method,
    JSObject headers,
    JSAny? body,
    JSObject? signal,
    String credentials,
    String redirect,
  });
}

extension type _FetchResponse._(JSObject _) implements JSObject {
  external int get status;
  external _FetchHeaders get headers;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _FetchHeaders._(JSObject _) implements JSObject {
  external void forEach(JSFunction callback);
}

@JS('AbortController')
extension type _AbortController._(JSObject _) implements JSObject {
  external factory _AbortController();
  external JSObject get signal;
  external void abort();
}

/// A [TrackCoreHttpAdapter] over the browser `fetch` API.
///
/// A publishable key is required here: `TrackCoreClient.serverSideSecret`
/// refuses to run on the web at all, so there is no path by which this adapter
/// can put a secret key into a request a browser's devtools can read.
final class FetchHttpAdapter implements TrackCoreHttpAdapter {
  /// Creates the adapter.
  FetchHttpAdapter();

  var _closed = false;

  @override
  Future<TrackCoreRawResponse> send(TrackCoreRawRequest request) async {
    if (_closed) {
      throw const TrackCoreAdapterException(
        'the HTTP adapter is closed',
        kind: TrackCoreAdapterFailureKind.other,
      );
    }

    final controller = _AbortController();
    final headers = JSObject();
    request.headers.forEach((name, value) {
      headers.setProperty(name.toJS, value.toJS);
    });

    final body = request.body;
    final init = _FetchInit(
      method: request.method,
      headers: headers,
      body: body?.toJS,
      signal: controller.signal,
      // No cookies, ever. A TrackCore call is authorised by its header and
      // nothing else; sending ambient credentials would widen what a CSRF
      // against the customer's own site could reach.
      credentials: 'omit',
      redirect: 'follow',
    );

    // The per-attempt budget. `AbortController` is what actually stops the
    // request — a bare `Future.timeout` would complete the Dart future and
    // leave the fetch running.
    // Not a tear-off: `dart:js_interop` forbids tearing off an external
    // extension-type member, and `dart compile js` rejects `controller.abort`.
    // ignore: unnecessary_lambdas
    final timer = Timer(request.readTimeout, () => controller.abort());

    try {
      final response = await _fetch(request.uri.toString(), init).toDart;
      final buffer = await response.arrayBuffer().toDart;

      final collected = <String, String>{};
      response.headers.forEach(
        (JSString value, JSString name) {
          collected[name.toDart.toLowerCase()] = value.toDart;
        }.toJS,
      );

      return TrackCoreRawResponse(
        statusCode: response.status,
        headers: collected,
        bodyBytes: buffer.toDart.asUint8List(),
      );
    } on Object catch (error) {
      // `fetch` rejects with a TypeError for a network failure, a CORS refusal
      // and an abort alike, and the browser deliberately does not say which —
      // so the kind is reported as a timeout when our own timer fired and as a
      // connect failure otherwise, which is the most the platform allows.
      final aborted = !timer.isActive;
      throw TrackCoreAdapterException(
        aborted
            ? 'no response from ${request.uri.host} within '
                '${request.readTimeout.inMilliseconds}ms'
            : 'the request to ${request.uri.host} failed; this is a network '
                'error or a CORS refusal — the browser does not distinguish them',
        kind: aborted
            ? TrackCoreAdapterFailureKind.timeout
            : TrackCoreAdapterFailureKind.connectFailed,
        cause: error,
      );
    } finally {
      timer.cancel();
    }
  }

  @override
  void close() {
    // `fetch` holds no pool of ours; there is nothing to release.
    _closed = true;
  }
}
