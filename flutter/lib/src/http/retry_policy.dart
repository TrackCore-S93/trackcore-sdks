/// When the SDK tries again, and when it refuses to (SDK-C4).
library;

import 'dart:math';

import '../errors/error_code.dart';
import 'http_adapter.dart';

/// What the transport decided to do after one attempt.
enum RetryDecision {
  /// Hand the response (or the failure) to the caller.
  stop,

  /// Wait, then try again.
  retry,
}

/// A bounded exponential backoff with full jitter, and the rules about which
/// failures are worth repeating.
final class TrackCoreRetryPolicy {
  /// Creates a policy.
  ///
  /// Throws [ArgumentError] if [badGatewayMaxAttempts] exceeds [maxAttempts].
  /// That combination is meaningless — the 502 cap can only ever narrow the
  /// general budget — and letting it through once produced BUG-001 on the
  /// server side of this same system, where a configuration that read as
  /// "retry a 502 more than anything else" silently did nothing.
  TrackCoreRetryPolicy({
    this.maxAttempts = 3,
    this.badGatewayMaxAttempts = 2,
    this.backoffBase = const Duration(milliseconds: 200),
    this.backoffMax = const Duration(seconds: 2),
    this.totalDeadline = const Duration(seconds: 20),
    this.maxRetryAfter = const Duration(seconds: 30),
    Random? random,
  }) : _random = random ?? Random() {
    if (maxAttempts < 1) {
      throw ArgumentError.value(maxAttempts, 'maxAttempts', 'must be at least 1');
    }
    if (badGatewayMaxAttempts < 1) {
      throw ArgumentError.value(
          badGatewayMaxAttempts, 'badGatewayMaxAttempts', 'must be at least 1');
    }
    if (badGatewayMaxAttempts > maxAttempts) {
      throw ArgumentError.value(
        badGatewayMaxAttempts,
        'badGatewayMaxAttempts',
        'must not exceed maxAttempts ($maxAttempts)',
      );
    }
  }

  /// A policy that never retries. Useful in tests and in a foreground path
  /// where a fast failure beats a slow success.
  factory TrackCoreRetryPolicy.none() =>
      TrackCoreRetryPolicy(maxAttempts: 1, badGatewayMaxAttempts: 1);

  /// Total attempts for a clearly transient failure, the first included.
  final int maxAttempts;

  /// Total attempts when the failure is a bare `502` — **the one cap that
  /// matters**.
  ///
  /// A 502 from TrackCore means "something I depend on did not answer me". It
  /// is produced both by a genuine provider outage, which a retry may well
  /// survive, and by a request the provider refused as malformed, which no
  /// number of retries can ever fix. The two are indistinguishable from the
  /// client: the envelope carries `upstream: "fatsecret"` and nothing more,
  /// deliberately, because PF-X3 forbids leaking the provider's own status or
  /// message.
  ///
  /// So a 502 gets exactly one more go, not [maxAttempts]. A malformed-request
  /// 502 then costs one wasted call instead of a full backoff ladder against a
  /// provider that was never going to answer differently — which is the shape
  /// of outage the customer's existing kill switch was built to survive.
  ///
  /// Default `2`, matching `FOOD_API_BAD_GATEWAY_MAX_ATTEMPTS` on the server.
  /// Set it to `1` to never retry a 502 at all.
  final int badGatewayMaxAttempts;

  /// The first backoff interval. Doubles each attempt, capped at [backoffMax].
  final Duration backoffBase;

  /// The longest backoff interval.
  final Duration backoffMax;

  /// The ceiling across **all** attempts of one logical call, backoff included.
  ///
  /// Nothing below may exceed it: a retry whose backoff would run past the
  /// deadline is not taken, and the caller gets
  /// `TrackCoreTransportFailure.deadlineExceeded` rather than a hang.
  final Duration totalDeadline;

  /// The longest `Retry-After` the SDK will honour before capping it.
  ///
  /// A server asking a foreground UI to sleep for an hour is not a thing to
  /// obey silently.
  final Duration maxRetryAfter;

  final Random _random;

  /// Whether a transport failure is worth repeating.
  ///
  /// Connect failures and timeouts are. A TLS handshake failure, a cancelled
  /// request and anything the adapter could not classify are not: they fail the
  /// same way every time, and retrying only delays the real message.
  bool shouldRetryTransport(TrackCoreAdapterFailureKind kind) => switch (kind) {
        TrackCoreAdapterFailureKind.connectFailed => true,
        TrackCoreAdapterFailureKind.timeout => true,
        TrackCoreAdapterFailureKind.cancelled => false,
        TrackCoreAdapterFailureKind.other => false,
      };

  /// Whether a response is worth repeating.
  ///
  /// * `429`, `503`, `504` and a bare `502` — yes, subject to the attempt caps.
  /// * `500` — **no**. `internal_error` says TrackCore itself failed and says
  ///   nothing about that being transient; hammering it makes an incident
  ///   worse.
  /// * `503 capability_maintenance` — **no**. That is a decision, not an
  ///   outage. The envelope's `retry_after_seconds` says when to come back and
  ///   the customer is expected to show a banner (SDK-O5). Retrying it burns
  ///   the deadline against a service that is deliberately switched off.
  /// * Every `4xx` other than `429` — no. The request was wrong; it will be
  ///   wrong next time.
  bool shouldRetryStatus(int statusCode, TrackCoreErrorCode? code) {
    if (code == TrackCoreErrorCode.capabilityMaintenance) return false;
    return switch (statusCode) {
      429 => true,
      502 => true,
      503 => true,
      504 => true,
      _ => false,
    };
  }

  /// The attempt ceiling that applies to this status.
  int attemptCeilingFor(int statusCode) =>
      statusCode == 502 ? badGatewayMaxAttempts : maxAttempts;

  /// How long to wait before attempt number [attempt] (1 is the first retry).
  ///
  /// Full jitter: a uniform draw from `[0, base * 2^(attempt-1)]`, capped at
  /// [backoffMax]. Full rather than equal jitter because the failure mode this
  /// guards against is a thundering herd of phones reconnecting together after
  /// a provider blip, and full jitter spreads them widest.
  ///
  /// [retryAfter] overrides the computation when the server supplied one, and
  /// is clamped to [maxRetryAfter].
  Duration backoffFor(int attempt, {Duration? retryAfter}) {
    if (retryAfter != null) {
      return retryAfter > maxRetryAfter ? maxRetryAfter : retryAfter;
    }
    final exponent = attempt - 1;
    // 1 << 30 ms is already far past backoffMax; stop doubling before an int
    // overflow on the web, where ints are 53-bit doubles.
    final shift = exponent > 30 ? 30 : exponent;
    var ceiling = backoffBase.inMicroseconds * (1 << shift);
    final maximum = backoffMax.inMicroseconds;
    if (ceiling > maximum) ceiling = maximum;
    if (ceiling <= 0) return Duration.zero;
    return Duration(microseconds: _random.nextInt(ceiling) + 1);
  }

  /// Whether a request using [method] may be retried at all.
  ///
  /// A GET is idempotent and always may. A non-idempotent method may only be
  /// retried when an `Idempotency-Key` is set, or a retry after an ambiguous
  /// failure risks a duplicate write (SDK-C4, PF-X5). Every endpoint in this
  /// release is a GET; the rule is implemented now so that the write endpoints
  /// cannot land without it.
  bool methodIsRetryable(String method, {required bool hasIdempotencyKey}) {
    const alwaysSafe = {'GET', 'HEAD', 'OPTIONS', 'TRACE'};
    if (alwaysSafe.contains(method.toUpperCase())) return true;
    return hasIdempotencyKey;
  }
}
