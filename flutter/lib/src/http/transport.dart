/// One request in, one decoded body out — with the retry, backoff,
/// revalidation and error translation that every method shares.
library;

import 'dart:async';
import 'dart:typed_data';

import '../auth/api_key.dart';
import '../auth/external_id.dart';
import '../errors/error_code.dart';
import '../errors/error_envelope.dart';
import '../errors/exceptions.dart';
import '../json/tc_json.dart';
import '../json/tc_json_exception.dart';
import 'etag_cache.dart';
import 'http_adapter.dart';
import 'retry_policy.dart';

/// The end-user header as it goes on the wire, derived from the public name.
///
/// [TrackCoreExternalId.headerName] carries the canonical cross-SDK spelling,
/// `X-External-Id`. `TrackCoreRawRequest.headers` keys are lower-case by
/// contract, so the fold happens here — at the one boundary that requires it —
/// and nowhere else. Derived rather than retyped so that the public constant
/// and the emitted key cannot drift apart; `external_id_test.dart` asserts
/// they are the same name ignoring case.
final String _externalIdHeaderKey =
    TrackCoreExternalId.headerName.toLowerCase();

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

  /// The API root, for example `https://api.trackcore.app`.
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

  /// Called once per request when the server answers `401 session_expired`.
  /// Returns a fresh session token, which replaces the current one before the
  /// request is sent again, or null to surface the error. `TrackCore.instance`
  /// installs one that mints a new token for the same user.
  Future<String?> Function()? onSessionExpired;

  final Future<void> Function(Duration) _sleep;
  final DateTime Function() _clock;

  String? _externalId;

  /// The end user every request is attributed to, or `null` for none.
  ///
  /// Set through `TrackCoreClient.setUser`. It lives here, one level below
  /// every API class, so that the header is added where requests are actually
  /// built: an API class that had to remember to pass it would one day forget,
  /// and a call that quietly reaches the gateway with nobody attached is
  /// exactly the class of gap this SDK exists to remove (DM-T3, T-047).
  String? get externalId => _externalId;

  /// Validates and stores the id, or clears it when given `null`.
  ///
  /// Throws [TrackCoreValidationException] for an id the gateway would refuse;
  /// see [TrackCoreExternalId] for the four rules and why the fourth one is
  /// stricter than the server's. Nothing is sent: this is a local decision,
  /// and a rejected id leaves the previous one in place.
  set externalId(String? value) {
    _externalId = value == null ? null : TrackCoreExternalId.checked(value);
  }

  /// The headers every request carries, whatever its method.
  ///
  /// The end-user header is **omitted entirely** when no user is set, rather
  /// than sent empty. Not because a blank one would be refused — it would not.
  /// `provisionUser` reads it with Go's `Header.Get`, which returns the empty
  /// string for an absent header and for a present-but-blank one alike
  /// (`net/textproto` having already stripped the padding), and both take the
  /// same early return. Absent and blank are **indistinguishable to the
  /// gateway** and both mean "provision nobody"; neither is an error. Only a
  /// genuinely non-empty id the gateway refuses — a padded `a `, or one over
  /// 255 code points — is a `400`.
  ///
  /// Omitting it is still the right call, and is the stricter of the two: it
  /// states "nobody" unambiguously on the wire instead of relying on a blank
  /// value being read as absent, and it stays correct if the blank case is
  /// ever tightened into a refusal.
  /// The end-user session token, or null when none is set.
  String? get sessionToken => _sessionToken;

  /// Sets or clears the session token. Null clears.
  ///
  /// A device carries two credentials: a publishable key saying which customer,
  /// and this saying which end user. No validation beyond the prefix — the
  /// token is opaque and only the server can say whether it is live, so
  /// refusing one here on a guess would refuse a credential the server would
  /// have accepted.
  set sessionToken(String? value) {
    if (value != null && !value.startsWith('tc_st_')) {
      throw const TrackCoreValidationException(
        'A session token starts with tc_st_. A tc_sk_ or tc_pk_ value is an '
        'API key and belongs in the client factory, not here.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'session_token',
      );
    }
    _sessionToken = value;
  }

  String? _sessionToken;

  Map<String, String> _baseHeaders() {
    final user = _externalId;
    final session = _sessionToken;
    return <String, String>{
      'authorization': 'Bearer ${apiKey.reveal()}',
      'accept': 'application/json',
      'user-agent': userAgent,
      if (user != null) _externalIdHeaderKey: user,
      // The device half of the credential, written here beside the external id
      // so that no API class can forget it.
      if (session != null) 'x-trackcore-session': session,
    };
  }

  /// Performs a `GET` and returns its decoded body.
  ///
  /// [cacheable] turns on `If-None-Match` revalidation for this path. Only the
  /// food reads are cacheable: a search page is pinned per query and per
  /// session and is not a stable representation.
  /// A `GET`, with retries, revalidation when [cacheable], and session
  /// renewal on `session_expired`.
  Future<TransportResult> get(
    String path, {
    Map<String, String> query = const {},
    bool cacheable = false,
  }) =>
      _renewingSession(() => _get(path, query: query, cacheable: cacheable));

  /// A body-carrying request, one attempt, with session renewal on
  /// `session_expired`. [method] is `POST` unless a caller says otherwise.
  Future<TransportResult> post(
    String path, {
    required Uint8List body,
    required String contentType,
    Map<String, String>? query,
    Duration? readTimeout,
    Duration? deadline,
    String method = 'POST',
    String? idempotencyKey,
  }) =>
      _renewingSession(() => _post(path,
          body: body,
          contentType: contentType,
          query: query,
          readTimeout: readTimeout,
          deadline: deadline,
          method: method,
          idempotencyKey: idempotencyKey));

  /// Runs one request; on `session_expired`, renews the session through
  /// [onSessionExpired] and runs it once more with the new token. Not a retry
  /// under the policy: the request was fine, only the credential had aged.
  Future<TransportResult> _renewingSession(
      Future<TransportResult> Function() send) async {
    try {
      return await send();
    } on TrackCoreApiException catch (error) {
      final renew = onSessionExpired;
      if (error.code != TrackCoreErrorCode.sessionExpired || renew == null) {
        rethrow;
      }
      final fresh = await renew();
      if (fresh == null) rethrow;
      sessionToken = fresh;
      return send();
    }
  }

  /// Drops what the cache holds for a `GET` of [path], so the next read of
  /// it goes to the server.
  ///
  /// Called after a write that changes what that read returns. Inside the
  /// freshness window the cache answers with no network call, so without
  /// this a food read after an edit would be the food from before the edit,
  /// and after a photo change it would name a photo that has been deleted.
  void forget(String path) => cache.evict(baseUrl
      .replace(path: _joinPaths(baseUrl.path, path), queryParameters: null)
      .toString());

  Future<TransportResult> _get(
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
      ..._baseHeaders(),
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
  Future<TransportResult> _post(
    String path, {
    required Uint8List body,
    required String contentType,
    Map<String, String>? query,
    Duration? readTimeout,
    Duration? deadline,
    /// The HTTP method. `POST` unless a caller says otherwise.
    ///
    /// Generalised rather than copied into a `patch` and a `delete`: this path
    /// is a single attempt with no retry and no cache, and that is true of
    /// every body-carrying or state-changing method for the same reason — a
    /// replayed write is a second write unless the server was told it is a
    /// replay (US-20's Idempotency-Key). Three copies of it would be three
    /// places for that reasoning to drift.
    String method = 'POST',

    /// Sent as the `Idempotency-Key` header when the caller gave one. The app
    /// makes the key up; this SDK never invents one. The server answers a
    /// second request carrying the same key with the first one's response, so
    /// a write the app sends again after a lost connection lands once.
    String? idempotencyKey,
  }) async {
    var uri = baseUrl.replace(path: _joinPaths(baseUrl.path, path));
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }
    final started = _clock();
    final until = started.add(deadline ?? retryPolicy.totalDeadline);
    final key = idempotencyKey?.trim();
    final headers = <String, String>{
      ..._baseHeaders(),
      'content-type': contentType,
      if (key != null && key.isNotEmpty) 'idempotency-key': key,
    };

    try {
      final response = await adapter.send(TrackCoreRawRequest(
        method: method,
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
          method: method,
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
        method: method,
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
      _reportFailure(path, 1, started, method: method);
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
