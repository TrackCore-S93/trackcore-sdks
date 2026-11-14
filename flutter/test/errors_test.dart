/// The closed enumeration, and the rule that no upstream text reaches a caller.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:trackcore/src/errors/error_envelope.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  group('the enumeration', () {
    test('carries all 37 contract rows and no more', () {
      // The authority is libs/contract/codes.go. If a row is added there this
      // fails, which is the point: SDK-C9 says the SDKs may not drift.
      expect(TrackCoreErrorCode.contractCodes, hasLength(37));
    });

    test('every row has a unique wire name and a status in the whitelist', () {
      const allowed = {400, 401, 402, 403, 404, 410, 413, 415, 422, 429, 500,
        502, 503};
      final seen = <String>{};
      for (final code in TrackCoreErrorCode.contractCodes) {
        expect(code.wireName, matches(RegExp(r'^[a-z][a-z0-9_]*$')),
            reason: '${code.name} is not lower_snake_case');
        expect(seen.add(code.wireName), isTrue,
            reason: '${code.wireName} is duplicated');
        expect(allowed, contains(code.httpStatus),
            reason: '${code.wireName} has status ${code.httpStatus}');
        expect(code.docsUrl, 'https://docs.trackcore.dev/errors/${code.wireName}');
      }
    });

    test('exactly one row is a 503 (P-020)', () {
      final maintenance = TrackCoreErrorCode.contractCodes
          .where((c) => c.httpStatus == 503)
          .toList();
      expect(maintenance, [TrackCoreErrorCode.capabilityMaintenance]);
    });

    test('the two codes that must carry retry_after_seconds say so', () {
      expect(TrackCoreErrorCode.rateLimited.retryAfterPolicy,
          RetryAfterPolicy.required);
      expect(TrackCoreErrorCode.capabilityMaintenance.retryAfterPolicy,
          RetryAfterPolicy.required);
      expect(TrackCoreErrorCode.foodGone.retryAfterPolicy,
          RetryAfterPolicy.forbidden);
    });

    test('an unknown code degrades instead of crashing', () {
      // An SDK older than the API is an ordinary fact of mobile releases.
      expect(TrackCoreErrorCode.fromWireName('a_code_from_the_future'),
          TrackCoreErrorCode.unknown);
      expect(TrackCoreErrorCode.fromWireName('food_gone'),
          TrackCoreErrorCode.foodGone);
    });
  });

  group('decoding a captured envelope', () {
    TrackCoreException decode(int status, String fixture,
            {Map<String, String> headers = const {}}) =>
        decodeErrorResponse(
          httpStatus: status,
          bodyBytes: Fixtures.bytes(fixture),
          headers: {'x-request-id': 'req_header', ...headers},
        );

    test('400 query_too_short, with its code-specific field', () {
      final error = decode(400, Fixtures.errorQueryTooShort)
          as TrackCoreApiException;
      expect(error.code, TrackCoreErrorCode.queryTooShort);
      expect(error.httpStatus, 400);
      expect(error.message, 'The search query is shorter than 2 characters.');
      expect(error.requestId, 'f4b321d42aece4c6eac4f862e510d5f2');
      expect(error.docsUrl,
          'https://docs.trackcore.dev/errors/query_too_short');
      expect(error.retryAfter, isNull);
      // `limit` is not one of the five base fields, so it lands in `fields`.
      expect(error.fields.keys, ['limit']);
      expect(error.fields['limit'].toString(), '2');
    });

    test('410 food_gone is distinguishable from 404 resource_not_found', () {
      final gone = decode(410, Fixtures.errorFoodGone) as TrackCoreApiException;
      final missing = decode(404, Fixtures.errorResourceNotFound)
          as TrackCoreApiException;

      expect(gone.code, TrackCoreErrorCode.foodGone);
      expect(missing.code, TrackCoreErrorCode.resourceNotFound);
      // The distinction a client acts on: only `food_gone` justifies pruning.
      expect(gone.code != missing.code, isTrue);
    });

    test('502 upstream_unavailable names the provider and nothing else', () {
      final error = decode(502, Fixtures.errorUpstreamUnavailable)
          as TrackCoreApiException;
      expect(error.code, TrackCoreErrorCode.upstreamUnavailable);
      expect(error.fields['upstream'], 'fatsecret');
      // PF-X3: a provider *name*. Never its status, its URL or its message.
      expect(error.message, 'A service TrackCore depends on is unavailable.');
      expect(error.fields.keys, ['upstream']);
    });

    test('reads retry_after_seconds from the body', () {
      final error = decodeErrorResponse(
        httpStatus: 429,
        bodyBytes: Fixtures.bytes(Fixtures.errorQueryTooShort),
        headers: const {},
      );
      expect(error, isA<TrackCoreApiException>());

      final limited = decodeErrorResponse(
        httpStatus: 429,
        bodyBytes: _body('''
{"error":{"code":"rate_limited","message":"Too many requests.",
"request_id":"req_1","docs_url":"https://docs.trackcore.dev/errors/rate_limited",
"retry_after_seconds":12}}'''),
        headers: const {},
      ) as TrackCoreApiException;
      expect(limited.code, TrackCoreErrorCode.rateLimited);
      expect(limited.retryAfter, const Duration(seconds: 12));
      expect(limited.isMaintenance, isFalse);
    });

    test('falls back to the Retry-After header when the body has none', () {
      final error = decodeErrorResponse(
        httpStatus: 503,
        bodyBytes: _body('''
{"error":{"code":"capability_maintenance","message":"Out of service.",
"request_id":"req_2","docs_url":"x","retry_after_seconds":null}}'''),
        headers: const {'retry-after': '90'},
      ) as TrackCoreApiException;
      expect(error.retryAfter, const Duration(seconds: 90));
      expect(error.isMaintenance, isTrue, reason: 'SDK-O5: a catchable state');
    });

    test('an unknown code keeps the raw string and does not throw', () {
      final error = decodeErrorResponse(
        httpStatus: 418,
        bodyBytes: _body('''
{"error":{"code":"teapot_overheating","message":"Something went wrong.",
"request_id":"req_3","docs_url":"x","retry_after_seconds":null}}'''),
        headers: const {},
      ) as TrackCoreApiException;
      expect(error.code, TrackCoreErrorCode.unknown);
      expect(error.rawCode, 'teapot_overheating');
      expect(error.httpStatus, 418);
    });
  });

  group('the per-feature detail', () {
    test('domain and reason become fields of their own, out of `fields`', () {
      const body =
          '{"error":{"code":"invalid_request","message":"Another meal already occupies that minute on that day.","request_id":"req_1","docs_url":"https://docs.trackcore.dev/errors/invalid_request","retry_after_seconds":null,"domain":"diary","parameter":"eaten_at","reason":"meal_minute_taken"}}';
      final error = decodeErrorResponse(
        httpStatus: 400,
        bodyBytes: Uint8List.fromList(utf8.encode(body)),
        headers: const {},
      ) as TrackCoreApiException;
      expect(error.code, TrackCoreErrorCode.invalidRequest);
      expect(error.domain, 'diary');
      expect(error.reason, 'meal_minute_taken');
      expect(error.fields.keys, ['parameter']);
      expect(error.message, 'Another meal already occupies that minute on that day.');
      expect(error.toString(), contains('diary/invalid_request#meal_minute_taken'));
    });

    test('are null when the envelope carries none', () {
      const body =
          '{"error":{"code":"credential_missing","message":"x","request_id":null,"docs_url":"https://docs.trackcore.dev/errors/credential_missing","retry_after_seconds":null}}';
      final error = decodeErrorResponse(
        httpStatus: 401,
        bodyBytes: Uint8List.fromList(utf8.encode(body)),
        headers: const {},
      ) as TrackCoreApiException;
      expect(error.domain, isNull);
      expect(error.reason, isNull);
    });
  });

  group('a response that is not a TrackCore envelope', () {
    test('never reaches the caller as text', () {
      const html = '<html><body>502 Bad Gateway — nginx/1.18.0 '
          'upstream fatsecret-api-prod-7 said: invalid oauth_signature</body></html>';
      final error = decodeErrorResponse(
        httpStatus: 502,
        bodyBytes: _body(html),
        headers: const {'content-type': 'text/html', 'x-request-id': 'req_4'},
      );

      expect(error, isA<TrackCoreProtocolException>());
      final protocol = error as TrackCoreProtocolException;
      expect(protocol.httpStatus, 502);
      expect(protocol.contentType, 'text/html');
      expect(protocol.requestId, 'req_4');

      // The point of the whole exercise: nothing of the body survives, in the
      // message or in toString(). An upstream provider's prose is not ours to
      // show, and it is the thing that leaks internal hostnames.
      expect(protocol.message, isNot(contains('nginx')));
      expect(protocol.message, isNot(contains('fatsecret-api-prod-7')));
      expect(protocol.message, isNot(contains('oauth_signature')));
      expect(protocol.toString(), isNot(contains('nginx')));
    });

    test('JSON that is not an envelope is a protocol failure, not an API one',
        () {
      for (final body in ['{"ok":false}', '[]', '{"error":"a string"}']) {
        final error = decodeErrorResponse(
          httpStatus: 500,
          bodyBytes: _body(body),
          headers: const {},
        );
        expect(error, isA<TrackCoreProtocolException>(), reason: body);
      }
    });
  });

  group('exception ergonomics', () {
    test('a locally refused request carries the code the server would have', () {
      const refused = TrackCoreValidationException(
        'The search query is shorter than 2 characters.',
        code: TrackCoreErrorCode.queryTooShort,
        field: 'q',
      );
      expect(refused.code, TrackCoreErrorCode.queryTooShort);
      expect(refused.requestId, isNull,
          reason: 'no request was made, so there is no id to quote');
    });

    test('category helpers group the rows a caller treats the same way', () {
      const unauthorised = TrackCoreApiException(
        code: TrackCoreErrorCode.credentialRevoked,
        rawCode: 'credential_revoked',
        message: 'x',
        httpStatus: 401,
        docsUrl: 'x',
      );
      expect(unauthorised.isAuthenticationFailure, isTrue);
      expect(unauthorised.isEntitlementFailure, isFalse);

      const unentitled = TrackCoreApiException(
        code: TrackCoreErrorCode.entitlementRequired,
        rawCode: 'entitlement_required',
        message: 'x',
        httpStatus: 403,
        docsUrl: 'x',
      );
      expect(unentitled.isEntitlementFailure, isTrue);
    });
  });
}

Uint8List _body(String text) => Uint8List.fromList(utf8.encode(text));
