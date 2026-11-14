/// Reading TrackCore's one error envelope (PF-X1) off the wire.
library;

import 'dart:typed_data';

import '../json/tc_decimal.dart';
import '../json/tc_json.dart';
import '../json/tc_json_exception.dart';
import 'error_code.dart';
import 'exceptions.dart';

/// The five fields every envelope carries, in the order the server writes them.
const List<String> envelopeBaseFields = <String>[
  'code',
  'message',
  'request_id',
  'docs_url',
  'retry_after_seconds',
];

/// Turns a non-2xx response body into a typed exception.
///
/// Returns a [TrackCoreApiException] when the body is a TrackCore envelope, and
/// a [TrackCoreProtocolException] when it is anything else — never a quoted
/// fragment of the unknown body.
TrackCoreException decodeErrorResponse({
  required int httpStatus,
  required Uint8List bodyBytes,
  required Map<String, String> headers,
}) {
  final requestIdHeader = headers['x-request-id'];

  Object? decoded;
  try {
    decoded = TcJson.decodeBytes(bodyBytes);
  } on TcJsonException {
    return TrackCoreProtocolException(
      'HTTP $httpStatus with a body that is not JSON',
      httpStatus: httpStatus,
      requestId: requestIdHeader,
      contentType: headers['content-type'],
    );
  }

  if (decoded is! Map<String, Object?>) {
    return TrackCoreProtocolException(
      'HTTP $httpStatus with a JSON body that is not an object',
      httpStatus: httpStatus,
      requestId: requestIdHeader,
      contentType: headers['content-type'],
    );
  }

  final error = decoded['error'];
  if (error is! Map<String, Object?>) {
    return TrackCoreProtocolException(
      'HTTP $httpStatus with no "error" object; not a TrackCore envelope',
      httpStatus: httpStatus,
      requestId: requestIdHeader,
      contentType: headers['content-type'],
    );
  }

  final rawCode = error['code'];
  final message = error['message'];
  if (rawCode is! String || message is! String) {
    return TrackCoreProtocolException(
      'HTTP $httpStatus with an "error" object missing code or message',
      httpStatus: httpStatus,
      requestId: requestIdHeader,
      contentType: headers['content-type'],
    );
  }

  final code = TrackCoreErrorCode.fromWireName(rawCode);
  final requestId = switch (error['request_id']) {
    final String value when value.isNotEmpty => value,
    _ => requestIdHeader,
  };
  final docsUrl = switch (error['docs_url']) {
    final String value when value.isNotEmpty => value,
    _ => code.docsUrl,
  };

  // The body is authoritative; the Retry-After header is the fallback, because
  // PF-R2/PF-X4 send both and a proxy is far likelier to drop a header than to
  // rewrite a body.
  final retryAfter = _retryAfterFromBody(error['retry_after_seconds']) ??
      _retryAfterFromHeader(headers['retry-after']);

  // `domain` and `reason` have properties of their own; `fields` keeps the
  // code-specific extras only.
  final domain = error['domain'];
  final reason = error['reason'];
  final fields = <String, Object?>{
    for (final entry in error.entries)
      if (!envelopeBaseFields.contains(entry.key) &&
          entry.key != 'domain' &&
          entry.key != 'reason')
        entry.key: entry.value,
  };

  return TrackCoreApiException(
    code: code,
    rawCode: rawCode,
    message: message,
    httpStatus: httpStatus,
    docsUrl: docsUrl,
    requestId: requestId,
    retryAfter: retryAfter,
    domain: domain is String && domain.isNotEmpty ? domain : null,
    reason: reason is String && reason.isNotEmpty ? reason : null,
    fields: Map.unmodifiable(fields),
  );
}

Duration? _retryAfterFromBody(Object? value) {
  if (value is! TcDecimal || value.isNegative) return null;
  final seconds = value.toBigIntExact();
  if (seconds == null) {
    // A fractional retry_after_seconds is not something the contract emits; be
    // generous rather than dropping the signal, and round up.
    final rounded = value.toDoubleLossy().ceil();
    return rounded <= 0 ? null : Duration(seconds: rounded);
  }
  if (seconds > BigInt.from(86400)) return const Duration(days: 1);
  return Duration(seconds: seconds.toInt());
}

Duration? _retryAfterFromHeader(String? value) {
  if (value == null || value.isEmpty) return null;
  final seconds = int.tryParse(value.trim());
  if (seconds != null) {
    return seconds <= 0 ? null : Duration(seconds: seconds.clamp(0, 86400));
  }
  // RFC 9110 allows an HTTP-date. Parse it if we can; ignore it if we cannot.
  final date = DateTime.tryParse(value.trim());
  if (date == null) return null;
  final delta = date.toUtc().difference(DateTime.now().toUtc());
  return delta.isNegative ? null : delta;
}
