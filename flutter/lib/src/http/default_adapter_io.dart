/// The default HTTP adapter on a `dart:io` platform.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'http_adapter.dart';

/// Builds the adapter this platform uses when the caller supplies none.
TrackCoreHttpAdapter createDefaultAdapter() => IoHttpAdapter();

/// A [TrackCoreHttpAdapter] over `dart:io`'s [HttpClient].
///
/// Chosen over `package:http` so that the core package has no runtime
/// dependency at all (SDK-F1), and because [HttpClient] exposes
/// `connectionTimeout` separately from the response deadline — the SDK needs
/// both, and conflating them is how a 2-second connect failure turns into a
/// 10-second hang on a train.
final class IoHttpAdapter implements TrackCoreHttpAdapter {
  /// Creates an adapter, optionally over an [HttpClient] you configured
  /// yourself (a proxy, a certificate pin, a custom bad-certificate callback).
  IoHttpAdapter({HttpClient? client, bool closeUnderlyingClient = true})
      : _client = client ?? HttpClient(),
        _ownsClient = client == null || closeUnderlyingClient;

  final HttpClient _client;
  final bool _ownsClient;
  var _closed = false;

  @override
  Future<TrackCoreRawResponse> send(TrackCoreRawRequest request) async {
    if (_closed) {
      throw const TrackCoreAdapterException(
        'the HTTP adapter is closed',
        kind: TrackCoreAdapterFailureKind.other,
      );
    }

    _client.connectionTimeout = request.connectTimeout;

    HttpClientRequest ioRequest;
    try {
      ioRequest = await _client
          .openUrl(request.method, request.uri)
          .timeout(request.connectTimeout);
    } on TimeoutException catch (error) {
      throw TrackCoreAdapterException(
        'connecting to ${request.uri.host} timed out',
        kind: TrackCoreAdapterFailureKind.connectFailed,
        cause: error,
      );
    } on SocketException catch (error) {
      throw TrackCoreAdapterException(
        'could not reach ${request.uri.host}',
        kind: TrackCoreAdapterFailureKind.connectFailed,
        cause: error,
      );
    } on HandshakeException catch (error) {
      // Not a transient. A pinned or rejected certificate will fail the same
      // way every time, and retrying it only delays the real message.
      throw TrackCoreAdapterException(
        'TLS handshake with ${request.uri.host} failed',
        kind: TrackCoreAdapterFailureKind.other,
        cause: error,
      );
    }

    ioRequest.followRedirects = true;
    ioRequest.maxRedirects = 3;
    request.headers.forEach(ioRequest.headers.set);

    final body = request.body;
    if (body != null) {
      ioRequest.contentLength = body.length;
      ioRequest.add(body);
    }

    try {
      final response = await ioRequest.close().timeout(request.readTimeout);
      final bytes = await _collect(response).timeout(request.readTimeout);
      final headers = <String, String>{};
      response.headers.forEach((name, values) {
        headers[name.toLowerCase()] = values.join(', ');
      });
      return TrackCoreRawResponse(
        statusCode: response.statusCode,
        headers: headers,
        bodyBytes: bytes,
      );
    } on TimeoutException catch (error) {
      throw TrackCoreAdapterException(
        'no response from ${request.uri.host} within '
        '${request.readTimeout.inMilliseconds}ms',
        kind: TrackCoreAdapterFailureKind.timeout,
        cause: error,
      );
    } on SocketException catch (error) {
      throw TrackCoreAdapterException(
        'the connection to ${request.uri.host} dropped',
        kind: TrackCoreAdapterFailureKind.connectFailed,
        cause: error,
      );
    } on HttpException catch (error) {
      throw TrackCoreAdapterException(
        'the response from ${request.uri.host} was malformed at the HTTP level',
        kind: TrackCoreAdapterFailureKind.other,
        cause: error,
      );
    }
  }

  static Future<Uint8List> _collect(HttpClientResponse response) async {
    final chunks = <List<int>>[];
    var total = 0;
    await for (final chunk in response) {
      chunks.add(chunk);
      total += chunk.length;
    }
    final out = Uint8List(total);
    var offset = 0;
    for (final chunk in chunks) {
      out.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    return out;
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    if (_ownsClient) _client.close(force: false);
  }
}
