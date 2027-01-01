import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

TrackCoreClient _client(FakeAdapter adapter) {
  final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey, httpAdapter: adapter);
  addTearDown(client.close);
  return client;
}

void main() {
  group('clearing the recents list', () {
    test('sends DELETE /v1/diary/recents with no query and returns the count',
        () async {
      final adapter = FakeAdapter([
        FakeReply.json(200,
            '{"external_id":"user_1","deleted":true,"recents_removed":7,"environment":"test"}'),
      ]);

      final cleared = await _client(adapter).diary.clearRecents();

      final sent = adapter.sent.single;
      expect(sent.method, 'DELETE');
      expect(sent.uri.path, '/v1/diary/recents');
      expect(sent.uri.query, isEmpty);
      expect(sent.body == null || sent.body!.isEmpty, isTrue);
      expect(cleared.externalId, 'user_1');
      expect(cleared.deleted, isTrue);
      expect(cleared.recentsRemoved, 7);
      expect(cleared.environment, 'test');
    });

    test('an already empty list is an answer, not an error', () async {
      final adapter = FakeAdapter([
        FakeReply.json(200,
            '{"external_id":"user_1","deleted":true,"recents_removed":0,"environment":"live"}'),
      ]);

      final cleared = await _client(adapter).diary.clearRecents();

      expect(cleared.recentsRemoved, 0);
      expect(cleared.deleted, isTrue);
    });

    test('a refusal from the server is thrown as a TrackCore exception',
        () async {
      final adapter = FakeAdapter([
        FakeReply.json(400,
            '{"error":{"code":"invalid_request","message":"No end user was named.","request_id":"req_test","docs_url":"https://docs.trackcore.dev/errors/invalid_request","retry_after_seconds":null}}'),
      ]);

      await expectLater(_client(adapter).diary.clearRecents(),
          throwsA(isA<TrackCoreException>()));
    });
  });
}
