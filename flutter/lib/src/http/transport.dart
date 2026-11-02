/// One request in, one decoded body out — with the retry, backoff,
/// revalidation and error translation that every method shares.
library;

import 'dart:async';
import 'dart:typed_data';

import '../auth/api_key.dart';
import '../errors/error_code.dart';
import '../errors/error_envelope.dart';
import '../errors/exceptions.dart';
import '../json/tc_json.dart';
import '../json/tc_json_exception.dart';
import 'etag_cache.dart';
import 'http_adapter.dart';
import 'retry_policy.dart';

/// What a call cost and where it came from.
///
/// Passed to `TrackCoreClient.onResponse` for instrumentation. It carries no
/// credential and no response content — the analytics SDK-C7 permits, and
/// nothing more.
final class TrackCoreResponseMeta {
  /// Creates a record of one completed call.
  const TrackCoreResponseMeta({
    required this.method,
    required this.path,
    required this.statusCode,
    required this.attempts,
    required this.elapsed,
    required this.servedFromCache,
    required this.revalidated,
    this.requestId,
    this.errorCode,
  });

  /// The HTTP method.
  final String method;

  /// The path called, without the query string. The query may carry an end
  /// user's own search text, which is theirs and is not logged (US-6).
  final String path;

  /// The status of the final attempt. `0` when no response ever arrived.
  final int statusCode;

  /// How many attempts were made, the first included.
  final int attempts;

  /// Wall time across every attempt and backoff.
  final Duration elapsed;

  /// Whether the body came from the cache with no network call at all.
  final bool servedFromCache;

  /// Whether the body came from the cache after a `304`.
  final bool revalidated;

  /// The `X-Request-Id`, when one came back.
  final String? requestId;

  /// The contract row, when the call failed with an envelope.
  final TrackCoreErrorCode? errorCode;
}

/// One decoded successful response.
final class TransportResult {
  /// Creates a result.
  const TransportResult({
    required this.body,
    required this.meta,
    this.etag,
  });

  /// The decoded JSON object. Numbers inside are `TcDecimal`.
  final Map<String, Object?> body;

  /// What the call cost.
  final TrackCoreResponseMeta meta;

  /// The response's `ETag`, when it carried one.
  final String? etag;
}

/// The shared request path for every TrackCore API method.
final class TrackCoreTransport {
  /// Creates a transport.
  TrackCoreTransport({
    required this.baseUrl,
    required this.apiKey,
    required this.adapter,
    required this.retryPolicy,
    required this.cache,
    required this.userAgent,
    this.connectTimeout = const Duration(seconds: 5),
    this.readTimeout = const Duration(seconds: 10),
    this.onResponse,
    Future<void> Function(Duration)? sleep,
    DateTime Function()? clock,
  })  : _sleep = sleep ?? Future.delayed,
        _clock = clock ?? DateTime.now;

  /// The API root, for example `https://api.trackcore.dev`.
  final Uri baseUrl;

  /// The credential sent on every request.
  final TrackCoreApiKey apiKey;

  /// How requests are actually performed.
  final TrackCoreHttpAdapter adapter;

  /// When to try again.
  final TrackCoreRetryPolicy retryPolicy;

  /// The revalidating response cache.
  final TrackCoreEtagCache cache;

  /// The `User-Agent` sent on every request. Carries the SDK version, which is
  /// how adoption per platform is measured.
  final String userAgent;

  /// Per-attempt connect budget.
  final Duration connectTimeout;

  /// Per-attempt response budget.
  final Duration readTimeout;

  /// Called once per completed call, successful or not.
  final void Function(TrackCoreResponseMeta)? onResponse;

  final Future<void> Function(Duration) _sleep;
  final DateTime Function() _clock;

  /// Performs a `GET` and returns its decoded body.
  ///
  /// [cacheable] turns on `If-None-Match` revalidation for this path. Only the
  /// food reads are cacheable: a search page is pinned per query and per
  /// session and is not a stable representation.
  Future<TransportResult> get(
    String path, {
    Map<String, String> query = const {},
    bool cacheable = false,
  }) async {
    final uri = baseUrl.replace(
      path: _joinPaths(baseUrl.path, path),
      queryParameters: query.isEmpty ? null : query,
    );
    final cacheKey = uri.toString();
    final started = _clock();

    TrackCoreCacheEntry? cached;
    if (cacheable) {
      cached = cache.read(cacheKey);
      if (cached != null && cache.isFresh(cached, now: started)) {
        final meta = TrackCoreResponseMeta(
          method: 'GET',
          path: path,
          statusCode: 200,
          attempts: 0,
          elapsed: Duration.zero,
          servedFromCache: true,
          revalidated: false,
          requestId: cached.requestId,
        );
        onResponse?.call(meta);
        return TransportResult(
          body: cached.body,
          meta: meta,
          etag: cached.etag,
        );
      }
    }

    final headers = <String, String>{
      'authorization': 'Bearer ${apiKey.reveal()}',
      'accept': 'application/json',
      'user-agent': userAgent,
      if (cached != null) 'if-none-match': cached.etag,
    };

    final deadline = started.add(retryPolicy.totalDeadline);
    var attempt = 0;
    Object? lastFailure;
    var lastKind = TrackCoreTransportFailure.adapterFailure;
    var lastMessage = 'the request did not complete';

    while (true) {
      attempt++;
      final request = TrackCoreRawRequest(
        method: 'GET',
        uri: uri,
        headers: headers,
        connectTimeout: _clampToDeadline(connectTimeout, deadline),
        readTimeout: _clampToDeadline(readTimeout, deadline),
      );

      TrackCoreRawResponse? response;
      try {
        response = await adapter.send(request);
      } on TrackCoreAdapterException catch (error) {
        lastFailure = error.cause ?? error;
        lastMessage = error.message;
        lastKind = switch (error.kind) {
          TrackCoreAdapterFailureKind.connectFailed =>
            TrackCoreTransportFailure.connectFailed,
          TrackCoreAdapterFailureKind.timeout =>
            TrackCoreTransportFailure.timeout,
          TrackCoreAdapterFailureKind.cancelled =>
            TrackCoreTransportFailure.cancelled,
          TrackCoreAdapterFailureKind.other =>
            TrackCoreTransportFailure.adapterFailure,
        };
        final mayRetry = retryPolicy.shouldRetryTransport(error.kind) &&
            attempt < retryPolicy.maxAttempts;
        if (!mayRetry) {
          _reportFailure(path, attempt, started);
          throw TrackCoreTransportException(
            lastMessage,
            attempts: attempt,
            kind: lastKind,
            cause: lastFailure,
          );
        }
        if (!await _waitBeforeRetry(attempt, deadline, null)) {
          _reportFailure(path, attempt, started);
          throw TrackCoreTransportException(
            'gave up after ${retryPolicy.totalDeadline.inMilliseconds}ms: '
            '$lastMessage',
            attempts: attempt,
            kind: TrackCoreTransportFailure.deadlineExceeded,
            cause: lastFailure,
          );
        }
        continue;
      }

      final requestId = response.headers['x-request-id'];
      final status = response.statusCode;

      if (status == 304) {
        if (cached == null) {
          // A 304 to a request that carried no validator is a broken
          // intermediary, not a cache hit. Never silently return nothing.
          throw TrackCoreProtocolException(
            'HTTP 304 for a request that sent no If-None-Match',
            httpStatus: 304,
            requestId: requestId,
          );
        }
        cache.touch(cacheKey, requestId: requestId, now: _clock());
        final meta = TrackCoreResponseMeta(
          method: 'GET',
          path: path,
          statusCode: 304,
          attempts: attempt,
          elapsed: _clock().difference(started),
          servedFromCache: true,
          revalidated: true,
          requestId: requestId,
        );
        onResponse?.call(meta);
        return TransportResult(
          body: cached.body,
          meta: meta,
          etag: cached.etag,
        );
      }

      if (status >= 200 && status < 300) {
        final Map<String, Object?> body;
        try {
          final decoded = TcJson.decodeBytes(response.bodyBytes);
          if (decoded is! Map<String, Object?>) {
            throw const TcJsonException('the body is not a JSON object');
          }
          body = decoded;
        } on TcJsonException catch (error) {
          throw TrackCoreProtocolException(
            'HTTP $status with an unreadable body: ${error.message}',
            httpStatus: status,
            requestId: requestId,
            contentType: response.headers['content-type'],
          );
        }

        final etag = response.headers['etag'];
        if (cacheable && etag != null && etag.isNotEmpty) {
          cache.write(
            cacheKey,
            TrackCoreCacheEntry(
              etag: etag,
              body: body,
              storedAt: _clock(),
              requestId: requestId,
            ),
          );
        }

        final meta = TrackCoreResponseMeta(
          method: 'GET',
          path: path,
          statusCode: status,
          attempts: attempt,
          elapsed: _clock().difference(started),
          servedFromCache: false,
          revalidated: false,
          requestId: requestId,
        );
        onResponse?.call(meta);
        return TransportResult(body: body, meta: meta, etag: etag);
      }

      // Non-2xx. Decode it before deciding, because the decision depends on the
      // contract row and not only on the status: a 503 capability_maintenance
      // must not be retried, while a bare 503 should be.
      final failure = decodeErrorResponse(
        httpStatus: status,
        bodyBytes: response.bodyBytes,
        headers: response.headers,
      );
      final code =
          failure is TrackCoreApiException ? failure.code : null;
      final retryAfter =
          failure is TrackCoreApiException ? failure.retryAfter : null;

      final ceiling = retryPolicy.attemptCeilingFor(status);
      final mayRetry =
          retryPolicy.shouldRetryStatus(status, code) && attempt < ceiling;

      if (!mayRetry) {
        onResponse?.call(TrackCoreResponseMeta(
          method: 'GET',
          path: path,
          statusCode: status,
          attempts: attempt,
          elapsed: _clock().difference(started),
          servedFromCache: false,
          revalidated: false,
          requestId: requestId,
          errorCode: code,
        ));
        throw failure;
      }

      if (!await _waitBeforeRetry(attempt, deadline, retryAfter)) {
        onResponse?.call(TrackCoreResponseMeta(
          method: 'GET',
          path: path,
          statusCode: status,
          attempts: attempt,
          elapsed: _clock().difference(started),
          servedFromCache: false,
          revalidated: false,
          requestId: requestId,
          errorCode: code,
        ));
        // The deadline ran out mid-ladder. Surface the server's own answer
        // rather than a synthetic timeout: it is more specific and the caller
        // can switch on it.
        throw failure;
      }
    }
  }

  /// Waits for the backoff, unless doing so would run past [deadline].
  ///
  /// Returns `false` when there is not enough budget left to both wait and make
  /// another attempt, which is the only honest way to respect a total deadline.
  Future<bool> _waitBeforeRetry(
    int attempt,
    DateTime deadline,
    Duration? retryAfter,
  ) async {
    final wait = retryPolicy.backoffFor(attempt, retryAfter: retryAfter);
    final remaining = deadline.difference(_clock());
    if (remaining <= wait) return false;
    await _sleep(wait);
    return true;
  }

  void _reportFailure(
    String path,
    int attempts,
    DateTime started, {
    String method = 'GET',
  }) {
    onResponse?.call(TrackCoreResponseMeta(
      method: method,
      path: path,
      statusCode: 0,
      attempts: attempts,
      elapsed: _clock().difference(started),
      servedFromCache: false,
      revalidated: false,
    ));
  }

  Duration _clampToDeadline(Duration budget, DateTime deadline) {
    final remaining = deadline.difference(_clock());
    if (remaining <= Duration.zero) return const Duration(milliseconds: 1);
    return remaining < budget ? remaining : budget;
  }

  static String _joinPaths(String base, String path) {
    final left = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    final right = path.startsWith('/') ? path : '/$path';
    return '$left$right';
  }

  /// Sends one `POST` and returns its decoded body.
  ///
  /// One attempt. A label photo is not sent again: a second try is a second
  /// scan. [readTimeout] and [deadline] override the budgets used for a food
  /// read, because a scan takes longer.
  Future<TransportResult> post(
    String path, {
    required Uint8List body,
    required String contentType,
    Map<String, String>? query,
    Duration? readTimeout,
    Duration? deadline,
  }) async {
    var uri = baseUrl.replace(path: _joinPaths(baseUrl.path, path));
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }
    final started = _clock();
    final until = started.add(deadline ?? retryPolicy.totalDeadline);
    final headers = <String, String>{
      'authorization': 'Bearer ${apiKey.reveal()}',
      'accept': 'application/json',
      'content-type': contentType,
      'user-agent': userAgent,
    };

    try {
      final response = await adapter.send(TrackCoreRawRequest(
        method: 'POST',
        uri: uri,
        headers: headers,
        body: body,
        connectTimeout: _clampToDeadline(connectTimeout, until),
        readTimeout: _clampToDeadline(readTimeout ?? this.readTimeout, until),
      ));
      final requestId = response.headers['x-request-id'];
      final status = response.statusCode;
      if (status >= 200 && status < 300) {
        final Map<String, Object?> decodedBody;
        try {
          final decoded = TcJson.decodeBytes(response.bodyBytes);
          if (decoded is! Map<String, Object?>) {
            throw const TcJsonException('the body is not a JSON object');
          }
          decodedBody = decoded;
        } on TcJsonException catch (error) {
          throw TrackCoreProtocolException(
            'HTTP $status with an unreadable body: ${error.message}',
            httpStatus: status,
            requestId: requestId,
            contentType: response.headers['content-type'],
          );
        }
        final meta = TrackCoreResponseMeta(
          method: 'POST',
          path: path,
          statusCode: status,
          attempts: 1,
          elapsed: _clock().difference(started),
          servedFromCache: false,
          revalidated: false,
          requestId: requestId,
        );
        onResponse?.call(meta);
        return TransportResult(
          body: decodedBody,
          meta: meta,
          etag: response.headers['etag'],
        );
      }

      final failure = decodeErrorResponse(
        httpStatus: status,
        bodyBytes: response.bodyBytes,
        headers: response.headers,
      );
      onResponse?.call(TrackCoreResponseMeta(
        method: 'POST',
        path: path,
        statusCode: status,
        attempts: 1,
        elapsed: _clock().difference(started),
        servedFromCache: false,
        revalidated: false,
        requestId: requestId,
        errorCode: failure is TrackCoreApiException ? failure.code : null,
      ));
      throw failure;
    } on TrackCoreAdapterException catch (error) {
      _reportFailure(path, 1, started, method: 'POST');
      throw TrackCoreTransportException(
        error.message,
        attempts: 1,
        kind: switch (error.kind) {
          TrackCoreAdapterFailureKind.connectFailed =>
            TrackCoreTransportFailure.connectFailed,
          TrackCoreAdapterFailureKind.timeout =>
            TrackCoreTransportFailure.timeout,
          TrackCoreAdapterFailureKind.cancelled =>
            TrackCoreTransportFailure.cancelled,
          TrackCoreAdapterFailureKind.other =>
            TrackCoreTransportFailure.adapterFailure,
        },
        cause: error.cause ?? error,
      );
    }
  }

  /// Releases the adapter.
  void close() => adapter.close();
}
