/// Every failure this SDK can raise, as types a caller can switch on (SDK-C3).
///
/// ## Nothing from upstream reaches you through here
///
/// `TrackCoreApiException.message` is TrackCore's own prose, rendered from the
/// contract's catalogue row on the server (PF-X1/PF-X3). When a response is
/// *not* a TrackCore envelope — a proxy's HTML error page, a captive portal, a
/// truncated body — this SDK does not quote it. It raises a
/// [TrackCoreProtocolException] describing the shape of the problem and nothing
/// of its content. An upstream provider's message, a stack frame and an
/// internal URL therefore have no path to a customer's screen.
library;

import '../json/tc_decimal.dart';
import 'error_code.dart';

/// The base of every exception this SDK raises.
sealed class TrackCoreException implements Exception {
  /// Creates an exception with a human-readable [message].
  const TrackCoreException(this.message, {this.requestId});

  /// What happened, in TrackCore's words. Never an upstream provider's text.
  final String message;

  /// The `X-Request-Id` for the call, when one was issued. Quote it in support.
  final String? requestId;

  @override
  String toString() {
    final suffix = requestId == null ? '' : ' (request_id: $requestId)';
    return '$runtimeType: $message$suffix';
  }
}

/// TrackCore answered with an error envelope.
///
/// [code] is the closed enumeration and is the thing to switch on. [httpStatus]
/// is derived from the code on the server, so the two always agree.
final class TrackCoreApiException extends TrackCoreException {
  /// Creates an exception from a decoded error envelope.
  const TrackCoreApiException({
    required this.code,
    required this.rawCode,
    required String message,
    required this.httpStatus,
    required this.docsUrl,
    super.requestId,
    this.retryAfter,
    this.domain,
    this.reason,
    this.fields = const <String, Object?>{},
  }) : super(message);

  /// The contract row, or [TrackCoreErrorCode.unknown] for a code this build
  /// does not know.
  final TrackCoreErrorCode code;

  /// Which feature the failure belongs to: `diary`, `foods`, `nlp`, `image`,
  /// `label`, `health`, `profile`, `auth`, `platform` or `console`.
  ///
  /// The gateway sets it from the route, so every error it serves carries
  /// one. Null only for an envelope built before a route was known.
  final String? domain;

  /// The exact rule that was broken, one level below [code]: a stable slug
  /// such as `meal_minute_taken`, `serving_not_on_food` or
  /// `value_not_accepted`, as the contract's `x-trackcore-error-reasons`
  /// lists them. Each belongs to one code, and [message] is then that
  /// reason's own sentence. Null when the code alone says it all: a
  /// credential code, an upstream failure.
  ///
  /// Branch on [code] for what to do and on this for what to tell the user.
  /// It is the server-side counterpart of
  /// [TrackCoreValidationException.reason].
  final String? reason;

  /// The `code` string exactly as the server sent it.
  ///
  /// Equal to `code.wireName` for every known row. Read it when [code] is
  /// [TrackCoreErrorCode.unknown] — that is the only case where it adds
  /// anything.
  final String rawCode;

  /// The status the response was written with.
  final int httpStatus;

  /// The published page for this error.
  final String docsUrl;

  /// How long to wait before trying again, when the envelope said so.
  ///
  /// Present for [TrackCoreErrorCode.rateLimited] and
  /// [TrackCoreErrorCode.capabilityMaintenance], and possibly for
  /// [TrackCoreErrorCode.quotaExceeded] and
  /// [TrackCoreErrorCode.upstreamUnavailable].
  final Duration? retryAfter;

  /// The code-specific fields the envelope carried beyond the base five.
  ///
  /// For example `limit` on [TrackCoreErrorCode.tooManyIds], `upstream` on
  /// [TrackCoreErrorCode.upstreamUnavailable], `capability` on
  /// [TrackCoreErrorCode.entitlementRequired]. Values are `String`, `bool`,
  /// [TcDecimal], `List` or `Map` — never a `double`.
  final Map<String, Object?> fields;

  /// Whether this is a deliberate maintenance window rather than an outage
  /// (SDK-O5).
  ///
  /// Build a banner on this, not on the status code: `grounds` keys its kill
  /// switch on 502/503 together and therefore cannot tell a planned window from
  /// a provider blip.
  bool get isMaintenance => code == TrackCoreErrorCode.capabilityMaintenance;

  /// Whether the credential is the problem, whatever its specific row.
  bool get isAuthenticationFailure =>
      code.category == TrackCoreErrorCategory.authentication;

  /// Whether the plan or quota is the problem.
  bool get isEntitlementFailure =>
      code.category == TrackCoreErrorCategory.authorization ||
      code == TrackCoreErrorCode.quotaExceeded;

  @override
  String toString() {
    final parts = <String>[
      'TrackCoreApiException(${domain == null ? '' : '$domain/'}$rawCode'
          '${reason == null ? '' : '#$reason'}, HTTP $httpStatus)',
      message,
      if (requestId != null) 'request_id: $requestId',
      'see $docsUrl',
    ];
    return parts.join(' — ');
  }
}

/// The request never produced a TrackCore response.
///
/// A connect failure, a DNS failure, a timeout, or a retry budget exhausted.
/// There is no `code` here because the server never got to choose one.
final class TrackCoreTransportException extends TrackCoreException {
  /// Creates a transport failure.
  const TrackCoreTransportException(
    super.message, {
    required this.attempts,
    required this.kind,
    super.requestId,
    this.cause,
  });

  /// How many attempts were made in total, the first included.
  final int attempts;

  /// What kind of transport failure this was.
  final TrackCoreTransportFailure kind;

  /// The underlying error, for logging. Never shown to an end user.
  final Object? cause;

  @override
  String toString() =>
      'TrackCoreTransportException(${kind.name}, $attempts attempt(s)): $message';
}

/// The classes of transport failure the SDK distinguishes.
enum TrackCoreTransportFailure {
  /// The connection could not be established.
  connectFailed,

  /// The request was sent but no response arrived in time.
  timeout,

  /// The whole call, retries and backoff included, ran out of budget.
  deadlineExceeded,

  /// The request was cancelled by the caller.
  cancelled,

  /// Something else went wrong in the HTTP adapter.
  adapterFailure,
}

/// TrackCore answered, but not with anything this SDK can read.
///
/// A non-JSON body, a JSON body that is not the documented shape, a number this
/// SDK refuses to represent, or a non-2xx response that was not an error
/// envelope. **The offending content is deliberately not carried on this
/// exception** — it may be an upstream provider's error body or a proxy's HTML,
/// and PF-X3 forbids surfacing either.
final class TrackCoreProtocolException extends TrackCoreException {
  /// Creates a protocol failure.
  const TrackCoreProtocolException(
    super.message, {
    required this.httpStatus,
    super.requestId,
    this.contentType,
  });

  /// The status the unreadable response carried.
  final int httpStatus;

  /// The `Content-Type` the unreadable response carried, if any. The header,
  /// not the body.
  final String? contentType;
}

/// The SDK was configured in a way it refuses to run with.
///
/// The commonest case by far is a secret key presented from a client — see
/// `TrackCoreClient.serverSideSecret`.
final class TrackCoreConfigurationException extends TrackCoreException {
  /// Creates a configuration failure.
  const TrackCoreConfigurationException(super.message, {this.code});

  /// The contract row this maps onto, where one applies.
  ///
  /// A malformed key is [TrackCoreErrorCode.credentialMalformed] — the same row
  /// the gateway would return, decided here instead so that no credential ever
  /// leaves the device to be told it was the wrong shape.
  final TrackCoreErrorCode? code;
}

/// The SDK refused a request before sending it.
///
/// Carries the same [TrackCoreErrorCode] the server would have returned, so a
/// caller's `switch` needs no second branch — but [requestId] is `null`,
/// because no request was made. Used where the server's validation is
/// deterministic and documented: a query under 2 or over 200 characters, a
/// batch read over 100 ids.
final class TrackCoreValidationException extends TrackCoreException {
  /// Creates a locally refused request.
  const TrackCoreValidationException(
    super.message, {
    required this.code,
    this.field,
    this.reason,
  });

  /// The contract row this would have been.
  final TrackCoreErrorCode code;

  /// The parameter at fault. The *name* only — the rejected value is the
  /// caller's data and may be a credential (PF-K8), so it is never echoed.
  final String? field;

  /// Which rule was broken, as a stable slug, when one parameter has several
  /// rules that all map onto the same [code].
  ///
  /// `external_id` is the case this exists for: four distinct refusals
  /// (`external_id_untrimmed`, `external_id_empty`, `external_id_too_long`,
  /// `external_id_not_ascii`) that the gateway would all answer with the one
  /// `invalid_request` row, so [code] cannot tell them apart and English
  /// [message] text is no contract at all. The slugs are **the same strings
  /// the JavaScript and React Native SDKs use** for the same refusals
  /// (SDK-C9); see `TrackCoreExternalId`.
  ///
  /// This is **not** a contract error code and never maps onto one. It names a
  /// client-side refusal that no request was ever made for, so the closed
  /// 37-row enumeration has no slot for it and should not grow one.
  ///
  /// `null` wherever [code] alone already says everything — a query under two
  /// characters is `query_too_short` and nothing more. Existing validations
  /// were deliberately left that way rather than retrofitted.
  final String? reason;
}
