/// The one seam between this SDK and however you want to do HTTP.
///
/// The core takes no HTTP package dependency (see `pubspec.yaml` for why), so
/// the default adapter is built on `dart:io` on native and `fetch` on the web.
/// If you already have a configured `dio` or `package:http` client — a
/// corporate proxy, a certificate pin, a logging interceptor — implement
/// [TrackCoreHttpAdapter] over it and pass it to the client. The README has a
/// 20-line `package:http` adapter you can copy.
library;

import 'dart:typed_data';

/// One outbound HTTP request.
final class TrackCoreRawRequest {
  /// Creates a request.
  const TrackCoreRawRequest({
    required this.method,
    required this.uri,
    required this.headers,
    this.body,
    this.connectTimeout = const Duration(seconds: 5),
    this.readTimeout = const Duration(seconds: 10),
  });

  /// `GET`, `POST`, and so on.
  final String method;

  /// The absolute URL to call.
  final Uri uri;

  /// Request headers. Keys are already lower-case.
  ///
  /// Contains the `Authorization` header. An adapter that logs must redact it
  /// (PF-K8); the bundled adapters log nothing at all.
  final Map<String, String> headers;

  /// The request body, if any. `null` for a GET. A label photo is the bytes.
  final Uint8List? body;

  /// How long to wait for the connection to be established.
  final Duration connectTimeout;

  /// How long to wait for the response once the request is sent.
  ///
  /// This is a per-attempt budget. The whole-call budget is
  /// `TrackCoreRetryPolicy.totalDeadline` and is enforced above the adapter.
  final Duration readTimeout;
}

/// One inbound HTTP response, before anything has been parsed.
final class TrackCoreRawResponse {
  /// Creates a response.
  const TrackCoreRawResponse({
    required this.statusCode,
    required this.headers,
    required this.bodyBytes,
  });

  /// The HTTP status.
  final int statusCode;

  /// Response headers with **lower-case** keys. The transport looks up
  /// `etag`, `retry-after` and `x-request-id`, so an adapter that preserves the
  /// server's casing will silently break revalidation.
  final Map<String, String> headers;

  /// The raw body. Decoded as UTF-8 JSON by the SDK, never by the adapter.
  final Uint8List bodyBytes;
}

/// What an adapter throws when the request never produced a response.
///
/// Translated into a `TrackCoreTransportException` by the transport, which is
/// what decides whether to retry.
final class TrackCoreAdapterException implements Exception {
  /// Creates an adapter failure.
  const TrackCoreAdapterException(this.message, {required this.kind, this.cause});

  /// A short description. Never contains response content.
  final String message;

  /// Which kind of failure this was; drives the retry decision.
  final TrackCoreAdapterFailureKind kind;

  /// The underlying error object, for logging.
  final Object? cause;

  @override
  String toString() => 'TrackCoreAdapterException(${kind.name}): $message';
}

/// The classes of failure an adapter must distinguish.
///
/// The distinction matters: a connect failure and a timeout are clear
/// transients and are retried; anything the adapter cannot classify is not.
enum TrackCoreAdapterFailureKind {
  /// The TCP/TLS connection could not be made, or DNS failed.
  connectFailed,

  /// The connection was made but the response did not arrive in time.
  timeout,

  /// The request was cancelled.
  cancelled,

  /// Anything else.
  other,
}

/// Performs HTTP requests on behalf of the SDK.
///
/// Implementations must:
///
/// * return every response, including 4xx and 5xx, as a
///   [TrackCoreRawResponse] — status codes are not failures;
/// * throw [TrackCoreAdapterException] only when no response arrived;
/// * lower-case response header names;
/// * never log, store or transmit the `Authorization` header.
abstract interface class TrackCoreHttpAdapter {
  /// Sends one request and returns its response.
  Future<TrackCoreRawResponse> send(TrackCoreRawRequest request);

  /// Releases any connection pool this adapter holds.
  ///
  /// Called by `TrackCoreClient.close()`. An adapter the caller supplied is
  /// closed too, so pass a fresh one per client if you share the underlying
  /// transport elsewhere.
  void close();
}
