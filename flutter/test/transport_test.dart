/// Retry, backoff, revalidation and the 502 cap.
library;

import 'dart:math';

import 'package:test/test.dart';
import 'package:trackcore/src/http/transport.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  /// Builds a transport over [adapter], with time under the test's control.
  ///
  /// [slept] records every backoff so a test can assert the ladder without
  /// waiting for it.
  (TrackCoreTransport, List<Duration>, List<TrackCoreResponseMeta>) build(
    TrackCoreHttpAdapter adapter, {
    TrackCoreRetryPolicy? policy,
    TrackCoreCacheOptions cache = const TrackCoreCacheOptions(),
    DateTime Function()? clock,
  }) {
    final slept = <Duration>[];
    final seen = <TrackCoreResponseMeta>[];
    final transport = TrackCoreTransport(
      baseUrl: Uri.parse('https://api.trackcore.dev'),
      apiKey: TrackCoreApiKey.parse(testPublishableKey),
      adapter: adapter,
      retryPolicy: policy ??
          TrackCoreRetryPolicy(random: Random(1), backoffMax: const Duration(seconds: 2)),
      cache: TrackCoreEtagCache(cache),
      userAgent: 'trackcore-dart/test',
      onResponse: seen.add,
      sleep: (d) async => slept.add(d),
      clock: clock,
    );
    return (transport, slept, seen);
  }

  group('the 502 cap', () {
    test('a 502 is retried once and then given up on, not laddered', () async {
      // A malformed-parameter 502 and a provider outage are indistinguishable
      // from here — the envelope carries `upstream: fatsecret` and nothing
      // more. Laddering would be three guaranteed-useless calls on the common
      // case.
      final adapter = FakeAdapter([
        FakeReply.fixture(502, Fixtures.errorUpstreamUnavailable),
        FakeReply.fixture(502, Fixtures.errorUpstreamUnavailable),
        FakeReply.fixture(200, Fixtures.foodDetail),
      ]);
      final (transport, slept, _) = build(adapter);

      await expectLater(
        transport.get('/v1/foods/x'),
        throwsA(isA<TrackCoreApiException>().having(
          (e) => e.code,
          'code',
          TrackCoreErrorCode.upstreamUnavailable,
        )),
      );

      expect(adapter.sent, hasLength(2),
          reason: 'badGatewayMaxAttempts is 2, so exactly one retry');
      expect(slept, hasLength(1));
    });

    test('a 502 can be made non-retryable, and a 503 still is', () async {
      final adapter = FakeAdapter([
        FakeReply.fixture(502, Fixtures.errorUpstreamUnavailable),
        FakeReply.fixture(200, Fixtures.foodDetail),
      ]);
      final (transport, _, _) = build(
        adapter,
        policy: TrackCoreRetryPolicy(
          maxAttempts: 3,
          badGatewayMaxAttempts: 1,
          random: Random(1),
        ),
      );
      await expectLater(
          transport.get('/v1/foods/x'), throwsA(isA<TrackCoreApiException>()));
      expect(adapter.sent, hasLength(1));
    });

    test('the cap may not exceed the general budget (the BUG-001 guard)', () {
      expect(
        () => TrackCoreRetryPolicy(maxAttempts: 2, badGatewayMaxAttempts: 3),
        throwsA(isA<ArgumentError>()),
      );
      expect(() => TrackCoreRetryPolicy(maxAttempts: 0), throwsArgumentError);
    });

    test('503 and 504 use the general budget, not the 502 cap', () {
      final policy = TrackCoreRetryPolicy(maxAttempts: 4, badGatewayMaxAttempts: 2);
      expect(policy.attemptCeilingFor(502), 2);
      expect(policy.attemptCeilingFor(503), 4);
      expect(policy.attemptCeilingFor(504), 4);
      expect(policy.attemptCeilingFor(429), 4);
    });
  });

  group('what is and is not retried', () {
    test('500 internal_error is not retried', () async {
      final adapter = FakeAdapter.always(FakeReply.json(
        500,
        '{"error":{"code":"internal_error","message":"Something went wrong.",'
        '"request_id":"r","docs_url":"d","retry_after_seconds":null}}',
      ));
      final (transport, _, _) = build(adapter);
      await expectLater(
          transport.get('/v1/foods/x'), throwsA(isA<TrackCoreApiException>()));
      expect(adapter.sent, hasLength(1),
          reason: 'nothing says internal_error is transient');
    });

    test('503 capability_maintenance is not retried (SDK-O5)', () async {
      // It is a decision, not an outage. The banner is the correct response.
      final adapter = FakeAdapter.always(FakeReply.json(
        503,
        '{"error":{"code":"capability_maintenance",'
        '"message":"This capability is temporarily out of service.",'
        '"request_id":"r","docs_url":"d","retry_after_seconds":600,'
        '"capability":"nutrition.database"}}',
      ));
      final (transport, _, _) = build(adapter);

      await expectLater(
        transport.get('/v1/foods/x'),
        throwsA(isA<TrackCoreApiException>()
            .having((e) => e.isMaintenance, 'isMaintenance', isTrue)
            .having((e) => e.retryAfter, 'retryAfter',
                const Duration(minutes: 10))
            .having((e) => e.fields['capability'], 'capability',
                'nutrition.database')),
      );
      expect(adapter.sent, hasLength(1));
    });

    test('a bare 503 with no envelope IS retried', () async {
      final adapter = FakeAdapter([
        FakeReply.raw(503, 'upstream temporarily unavailable'),
        FakeReply.fixture(200, Fixtures.foodDetail),
      ]);
      final (transport, _, _) = build(adapter);
      final result = await transport.get('/v1/foods/x');
      expect(result.meta.attempts, 2);
      expect(adapter.sent, hasLength(2));
    });

    test('429 is retried and honours Retry-After over the backoff', () async {
      final adapter = FakeAdapter([
        FakeReply.json(
          429,
          '{"error":{"code":"rate_limited","message":"Too many requests.",'
          '"request_id":"r","docs_url":"d","retry_after_seconds":3}}',
        ),
        FakeReply.fixture(200, Fixtures.foodDetail),
      ]);
      final (transport, slept, _) = build(adapter);
      await transport.get('/v1/foods/x');
      expect(slept, [const Duration(seconds: 3)]);
    });

    test('a Retry-After far in the future is capped, not obeyed', () async {
      final adapter = FakeAdapter([
        FakeReply.json(
          429,
          '{"error":{"code":"rate_limited","message":"Too many requests.",'
          '"request_id":"r","docs_url":"d","retry_after_seconds":3600}}',
        ),
        FakeReply.fixture(200, Fixtures.foodDetail),
      ]);
      final (transport, slept, _) = build(
        adapter,
        policy: TrackCoreRetryPolicy(
          random: Random(1),
          maxRetryAfter: const Duration(seconds: 30),
          totalDeadline: const Duration(minutes: 5),
        ),
      );
      await transport.get('/v1/foods/x');
      expect(slept, [const Duration(seconds: 30)]);
    });

    test('400 is never retried', () async {
      final adapter =
          FakeAdapter.always(FakeReply.fixture(400, Fixtures.errorQueryTooShort));
      final (transport, _, _) = build(adapter);
      await expectLater(
          transport.get('/v1/foods/search'), throwsA(isA<TrackCoreApiException>()));
      expect(adapter.sent, hasLength(1));
    });

    test('a connect failure and a timeout are retried; a TLS failure is not',
        () async {
      for (final (kind, expectedAttempts) in [
        (TrackCoreAdapterFailureKind.connectFailed, 3),
        (TrackCoreAdapterFailureKind.timeout, 3),
        (TrackCoreAdapterFailureKind.other, 1),
        (TrackCoreAdapterFailureKind.cancelled, 1),
      ]) {
        final adapter = FakeAdapter.always(
          TrackCoreAdapterException('x', kind: kind),
        );
        final (transport, _, _) = build(adapter);
        await expectLater(transport.get('/v1/foods/x'),
            throwsA(isA<TrackCoreTransportException>()));
        expect(adapter.sent, hasLength(expectedAttempts), reason: '$kind');
      }
    });

    test('a non-idempotent method is only retried with an idempotency key', () {
      final policy = TrackCoreRetryPolicy();
      expect(policy.methodIsRetryable('GET', hasIdempotencyKey: false), isTrue);
      expect(policy.methodIsRetryable('POST', hasIdempotencyKey: false), isFalse);
      expect(policy.methodIsRetryable('POST', hasIdempotencyKey: true), isTrue);
      expect(policy.methodIsRetryable('delete', hasIdempotencyKey: false),
          isFalse);
    });
  });

  group('backoff', () {
    test('is bounded, jittered and never zero', () {
      final policy = TrackCoreRetryPolicy(
        backoffBase: const Duration(milliseconds: 200),
        backoffMax: const Duration(seconds: 2),
        random: Random(7),
      );
      final draws = <int>[];
      for (var attempt = 1; attempt <= 6; attempt++) {
        for (var i = 0; i < 50; i++) {
          final wait = policy.backoffFor(attempt);
          expect(wait, greaterThan(Duration.zero));
          expect(wait, lessThanOrEqualTo(const Duration(seconds: 2)));
          final ceiling = min(200 * (1 << (attempt - 1)), 2000);
          expect(wait.inMicroseconds, lessThanOrEqualTo(ceiling * 1000));
          draws.add(wait.inMicroseconds);
        }
      }
      // Full jitter: the draws must actually vary, or a thundering herd of
      // phones reconnects in lockstep after a provider blip.
      expect(draws.toSet().length, greaterThan(draws.length ~/ 2));
    });

    test('does not overflow at an absurd attempt number', () {
      final policy = TrackCoreRetryPolicy(random: Random(1));
      expect(policy.backoffFor(1000), lessThanOrEqualTo(const Duration(seconds: 2)));
    });
  });

  group('the total deadline', () {
    test('stops the ladder rather than running past it', () async {
      var now = DateTime.utc(2026, 10, 27);
      final adapter = FakeAdapter.always(
        const TrackCoreAdapterException(
          'unreachable',
          kind: TrackCoreAdapterFailureKind.connectFailed,
        ),
      );
      final (transport, _, _) = build(
        adapter,
        policy: TrackCoreRetryPolicy(
          maxAttempts: 10,
          badGatewayMaxAttempts: 1,
          backoffBase: const Duration(seconds: 1),
          totalDeadline: const Duration(seconds: 2),
          random: Random(1),
        ),
        clock: () => now = now.add(const Duration(milliseconds: 900)),
      );

      await expectLater(
        transport.get('/v1/foods/x'),
        throwsA(isA<TrackCoreTransportException>().having(
          (e) => e.kind,
          'kind',
          TrackCoreTransportFailure.deadlineExceeded,
        )),
      );
      expect(adapter.sent.length, lessThan(10));
    });
  });

  group('ETag revalidation (SDK-O4)', () {
    test('a 304 returns the cached body and makes no second decode', () async {
      const etag = 'W/"1d0ff0a209171ea4827de46a0acd2d67"';
      final adapter = FakeAdapter([
        FakeReply.fixture(200, Fixtures.foodDetail, headers: {'etag': etag}),
        FakeReply.notModified(etag: etag),
      ]);
      // ttl: zero forces a revalidation rather than a straight cache hit.
      final (transport, _, seen) = build(
        adapter,
        cache: const TrackCoreCacheOptions(ttl: Duration.zero),
      );

      final first = await transport.get('/v1/foods/x', cacheable: true);
      final second = await transport.get('/v1/foods/x', cacheable: true);

      expect(adapter.sent, hasLength(2));
      expect(adapter.sent[0].headers.containsKey('if-none-match'), isFalse);
      expect(adapter.sent[1].headers['if-none-match'], etag);

      expect(second.meta.statusCode, 304);
      expect(second.meta.revalidated, isTrue);
      expect(second.meta.servedFromCache, isTrue);
      expect(second.body, same(first.body));
      expect(seen.last.requestId, 'req_test_304');
    });

    test('inside the TTL there is no network call at all', () async {
      final adapter = FakeAdapter([
        FakeReply.fixture(200, Fixtures.foodDetail,
            headers: {'etag': 'W/"abc"'}),
      ]);
      final (transport, _, seen) = build(
        adapter,
        cache: const TrackCoreCacheOptions(ttl: Duration(minutes: 15)),
      );

      await transport.get('/v1/foods/x', cacheable: true);
      final second = await transport.get('/v1/foods/x', cacheable: true);

      expect(adapter.sent, hasLength(1));
      expect(second.meta.servedFromCache, isTrue);
      expect(second.meta.revalidated, isFalse);
      expect(second.meta.attempts, 0);
      expect(seen.last.elapsed, Duration.zero);
    });

    test('a 304 with no cached entry is a protocol failure, not an empty body',
        () async {
      final adapter =
          FakeAdapter([FakeReply.notModified(etag: 'W/"abc"')]);
      final (transport, _, _) = build(adapter);
      await expectLater(
        transport.get('/v1/foods/x', cacheable: true),
        throwsA(isA<TrackCoreProtocolException>()),
      );
    });

    test('an uncacheable path is never stored', () async {
      final adapter = FakeAdapter([
        FakeReply.fixture(200, Fixtures.searchApple,
            headers: {'etag': 'W/"abc"'}),
        FakeReply.fixture(200, Fixtures.searchApple),
      ]);
      final (transport, _, _) = build(adapter);
      await transport.get('/v1/foods/search');
      await transport.get('/v1/foods/search');
      expect(adapter.sent, hasLength(2));
      expect(adapter.sent[1].headers.containsKey('if-none-match'), isFalse);
    });

    test('the cache is bounded and evicts least-recently-used first', () {
      final cache =
          TrackCoreEtagCache(const TrackCoreCacheOptions(maxEntries: 2));
      TrackCoreCacheEntry entry(String tag) => TrackCoreCacheEntry(
            etag: tag,
            body: const {},
            storedAt: DateTime.utc(2026),
            requestId: null,
          );
      cache
        ..write('a', entry('a'))
        ..write('b', entry('b'));
      cache.read('a'); // a is now most recently used
      cache.write('c', entry('c'));

      expect(cache.length, 2);
      expect(cache.read('b'), isNull, reason: 'b was least recently used');
      expect(cache.read('a'), isNotNull);
      expect(cache.read('c'), isNotNull);
    });
  });

  group('instrumentation', () {
    test('records the path but never the query, which is end-user text',
        () async {
      final adapter = FakeAdapter([FakeReply.fixture(200, Fixtures.searchApple)]);
      final (transport, _, seen) = build(adapter);
      await transport.get('/v1/foods/search',
          query: {'q': 'my private search text'});

      expect(seen, hasLength(1));
      expect(seen.single.path, '/v1/foods/search');
      expect(seen.single.statusCode, 200);
      expect(seen.single.attempts, 1);
      // US-6: an end user's own search text is theirs.
      expect(seen.single.path, isNot(contains('private')));
    });

    test('reports the contract row on a failure', () async {
      final adapter =
          FakeAdapter.always(FakeReply.fixture(410, Fixtures.errorFoodGone));
      final (transport, _, seen) = build(adapter);
      await expectLater(
          transport.get('/v1/foods/x'), throwsA(isA<TrackCoreApiException>()));
      expect(seen.single.errorCode, TrackCoreErrorCode.foodGone);
      expect(seen.single.statusCode, 410);
    });
  });
}
