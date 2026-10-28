/// The secret-key guard: the thing this SDK is partly here to make hard.
library;

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  group('parsing', () {
    test('accepts the four shapes the gateway issues', () {
      expect(TrackCoreApiKey.parse('tc_pk_live_${'a' * 40}').kind,
          TrackCoreKeyKind.publishable);
      expect(TrackCoreApiKey.parse('tc_sk_live_${'a' * 40}').kind,
          TrackCoreKeyKind.secret);
      expect(TrackCoreApiKey.parse('tc_pk_test_${'a' * 86}').environment,
          TrackCoreEnvironment.test);
      expect(TrackCoreApiKey.parse('tc_sk_test_${'a' * 64}').environment,
          TrackCoreEnvironment.test);
    });

    test('refuses anything else, as credential_malformed, before any call', () {
      for (final bad in [
        '',
        'sk_live_abc',
        'tc_pk_live_',
        'tc_pk_live_${'a' * 39}', // one short of the 40-char minimum
        'tc_pk_live_${'a' * 87}', // one over the 86-char maximum
        'tc_xk_live_${'a' * 40}',
        'tc_pk_prod_${'a' * 40}',
        'tc_pk_live_${'a' * 39}!',
        'Bearer tc_pk_live_${'a' * 40}',
      ]) {
        expect(
          () => TrackCoreApiKey.parse(bad),
          throwsA(isA<TrackCoreConfigurationException>().having(
            (e) => e.code,
            'code',
            TrackCoreErrorCode.credentialMalformed,
          )),
          reason: 'accepted "$bad"',
        );
      }
    });

    test('never prints the key (PF-K8 / SDK-C7)', () {
      final key = TrackCoreApiKey.parse('tc_sk_live_${'z' * 48}');
      expect(key.toString(), 'tc_sk_live_••••••••');
      expect(key.toString(), isNot(contains('zzz')));
      expect('$key', isNot(contains('zzz')));
      // The value is reachable, but only through a call you have to write.
      expect(key.reveal(), 'tc_sk_live_${'z' * 48}');
    });
  });

  group('the guard', () {
    final publishable = TrackCoreApiKey.parse('tc_pk_live_${'a' * 40}');
    final secret = TrackCoreApiKey.parse('tc_sk_live_${'a' * 40}');

    test('a publishable key is allowed everywhere', () {
      for (final surface in TrackCoreRuntimeSurface.values) {
        for (final acknowledged in [true, false]) {
          expect(
            guardSecretKey(
              key: publishable,
              surface: surface,
              acknowledgedServerSideOnly: acknowledged,
            ).allowed,
            isTrue,
            reason: '$surface',
          );
        }
      }
    });

    test('a secret key is refused on web and mobile, flag or no flag', () {
      for (final surface in [
        TrackCoreRuntimeSurface.web,
        TrackCoreRuntimeSurface.mobile,
      ]) {
        for (final acknowledged in [true, false]) {
          final decision = guardSecretKey(
            key: secret,
            surface: surface,
            acknowledgedServerSideOnly: acknowledged,
          );
          expect(decision.allowed, isFalse,
              reason: '$surface, acknowledged: $acknowledged');
          expect(decision.refusal, contains('tc_sk_live'));
          expect(decision.refusal, isNot(contains('aaaa')),
              reason: 'the refusal must not echo the key');
          expect(decision.refusal, contains('tc_pk_'),
              reason: 'say what to do instead');
          expect(decision.enforce,
              throwsA(isA<TrackCoreConfigurationException>()));
        }
      }
    });

    test('a secret key on desktop needs the explicit acknowledgement', () {
      expect(
        guardSecretKey(
          key: secret,
          surface: TrackCoreRuntimeSurface.desktop,
          acknowledgedServerSideOnly: false,
        ).allowed,
        isFalse,
      );
      expect(
        guardSecretKey(
          key: secret,
          surface: TrackCoreRuntimeSurface.desktop,
          acknowledgedServerSideOnly: true,
        ).allowed,
        isTrue,
      );
    });
  });

  group('the client constructors', () {
    test('publishable() refuses a secret key outright', () {
      expect(
        () => TrackCoreClient.publishable(publishableKey: testSecretKey),
        throwsA(isA<TrackCoreConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('secret key'),
        )),
      );
    });

    test('publishable() accepts a publishable key', () {
      final client = TrackCoreClient.publishable(
        publishableKey: testPublishableKey,
        httpAdapter: FakeAdapter(const []),
      );
      addTearDown(client.close);
      expect(client.environment, TrackCoreEnvironment.test);
    });

    test('serverSideSecret() refuses without the acknowledgement', () {
      expect(
        () => TrackCoreClient.serverSideSecret(
          secretKey: testSecretKey,
          iUnderstandThisKeyMustNeverShipInAnAppBinary: false,
          httpAdapter: FakeAdapter(const []),
        ),
        throwsA(isA<TrackCoreConfigurationException>()),
      );
    });

    test('serverSideSecret() is allowed here, because this is a test host', () {
      // These tests run on `dart:io` desktop, which is the one surface where
      // the acknowledgement can unlock a secret key.
      expect(currentRuntimeSurface, TrackCoreRuntimeSurface.desktop);
      final client = TrackCoreClient.serverSideSecret(
        secretKey: testSecretKey,
        iUnderstandThisKeyMustNeverShipInAnAppBinary: true,
        httpAdapter: FakeAdapter(const []),
      );
      addTearDown(client.close);
      expect(client.environment, TrackCoreEnvironment.live);
    });

    test('a plain-http base URL is refused, except on loopback', () {
      expect(
        () => TrackCoreClient.publishable(
          publishableKey: testPublishableKey,
          baseUrl: Uri.parse('http://api.example.com'),
          httpAdapter: FakeAdapter(const []),
        ),
        throwsA(isA<TrackCoreConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('https'),
        )),
      );

      for (final local in [
        'http://localhost:8080',
        'http://127.0.0.1:9912',
        'http://10.0.2.2:8080',
      ]) {
        final client = TrackCoreClient.publishable(
          publishableKey: testPublishableKey,
          baseUrl: Uri.parse(local),
          httpAdapter: FakeAdapter(const []),
        );
        addTearDown(client.close);
      }
    });

    test('the key goes out as a bearer token and nowhere else', () async {
      final adapter = FakeAdapter([
        FakeReply.fixture(200, Fixtures.healthz),
      ]);
      final client = TrackCoreClient.publishable(
        publishableKey: testPublishableKey,
        baseUrl: Uri.parse('http://localhost:9912'),
        httpAdapter: adapter,
      );
      addTearDown(client.close);

      await client.health();

      final request = adapter.sent.single;
      expect(request.headers['authorization'], 'Bearer $testPublishableKey');
      expect(request.uri.toString(), isNot(contains('tc_pk')),
          reason: 'a credential never belongs in a URL');
      expect(request.headers['user-agent'], startsWith('trackcore-dart/'));
    });
  });
}
