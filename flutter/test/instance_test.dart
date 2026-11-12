/// `TrackCore.instance`: configure once, initialize mints the session with the
/// publishable key, calls carry it, expiry is renewed inside the SDK.
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

String _session(String token) =>
    '{"session_token":"$token","external_id":"user_42","expires_at":"2026-11-13T06:00:00Z","issued_at":"2026-11-12T06:00:00Z","ttl_seconds":86400,"environment":"live","token_type":"opaque"}';
const _day =
    '{"app_user":"user_42","local_date":"2026-11-12","timezone":"UTC","entries":0,"consumed":{},"goal_snapshot":null,"remaining":null,"partial_sum":false,"water":{"recorded":null,"target":null,"remaining":null,"unit":"ml"},"steps":{"recorded":null,"target":null,"remaining":null,"unit":"count"},"weight_kg":null,"environment":"live"}';
const _expired =
    '{"error":{"code":"session_expired","message":"The end-user session token has expired.","request_id":"req_x","docs_url":"https://docs.trackcore.dev/errors/session_expired"}}';

void main() {
  tearDown(() async => TrackCore.instance.signOut());

  test('is refused before configure and user data before initialize', () async {
    await TrackCore.instance.configure(
      apiKey: testPublishableKey,
      baseUrl: 'http://127.0.0.1:1',
      httpAdapter: FakeAdapter([]),
    );
    expect(() => TrackCore.instance.foods, returnsNormally);
    expect(() => TrackCore.instance.diary, throwsA(isA<TrackCoreConfigurationException>()));
  });

  test('initialize mints with the publishable key, calls carry it, expiry is renewed', () async {
    final adapter = FakeAdapter([
      FakeReply.json(201, _session('tc_st_1')),
      FakeReply.json(401, _expired),
      FakeReply.json(201, _session('tc_st_2')),
      FakeReply.json(200, _day),
    ]);
    await TrackCore.instance.configure(
      apiKey: testPublishableKey,
      baseUrl: 'http://127.0.0.1:1',
      httpAdapter: adapter,
      retryPolicy: TrackCoreRetryPolicy.none(),
    );
    await TrackCore.instance.initialize('user_42');
    expect(TrackCore.instance.isInitialized, isTrue);

    final mint = adapter.sent.first;
    expect(mint.uri.path, '/v1/auth/session');
    expect(mint.headers['authorization'], 'Bearer $testPublishableKey');
    final body = jsonDecode(utf8.decode(mint.body!)) as Map<String, Object?>;
    expect(body['external_id'], 'user_42');
    expect(body['ttl_seconds'], 86400);

    final day = await TrackCore.instance.diary.day('2026-11-12');
    expect(day.localDate, '2026-11-12');
    expect(adapter.sent.map((r) => r.uri.path).toList(),
        ['/v1/auth/session', '/v1/diary/day', '/v1/auth/session', '/v1/diary/day']);
    expect(adapter.sent.last.headers['x-trackcore-session'], 'tc_st_2');
    expect(adapter.sent.last.headers.containsKey('x-external-id'), isFalse);

    await TrackCore.instance.signOut();
    expect(TrackCore.instance.isInitialized, isFalse);
    expect(() => TrackCore.instance.diary, throwsA(isA<TrackCoreConfigurationException>()));
  });
}
