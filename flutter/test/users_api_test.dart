/// `DELETE /v1/users/{external_id}` through the client (PF-T5).
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

const _receipt = '''
{"external_id":"user_42","status":"completed",
 "requested_at":"2026-11-06T10:00:00Z","completed_at":"2026-11-06T10:00:00Z",
 "deleted":{"app_user":1,"app_user_session":2,"diary_entry":1842,"meal":611,"health_record":0},
 "replayed":false,"request_id":"req_01","environment":"live"}''';

void main() {
  (TrackCoreClient, FakeAdapter) server(List<Object> replies) {
    final adapter = FakeAdapter(replies);
    final c = TrackCoreClient.serverSideSecret(
      secretKey: testSecretKey,
      iUnderstandThisKeyMustNeverShipInAnAppBinary: true,
      httpAdapter: adapter,
      retryPolicy: TrackCoreRetryPolicy.none(),
    );
    addTearDown(c.close);
    return (c, adapter);
  }

  group('users.delete', () {
    test('sends a DELETE to /v1/users/{external_id} and reads the receipt',
        () async {
      final (c, adapter) = server([FakeReply.json(200, _receipt)]);
      final receipt = await c.users.delete('user_42');

      final request = adapter.sent.single;
      expect(request.method, 'DELETE');
      expect(request.uri.path, '/v1/users/user_42');
      // The id travels in the path, never in the header: the header would
      // provision the end user on the way to deleting them.
      expect(request.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('x-external-id')));

      expect(receipt.externalId, 'user_42');
      expect(receipt.status, 'completed');
      expect(receipt.replayed, isFalse);
      expect(receipt.deleted['diary_entry'], 1842);
      // A zero count is a count, not an absence.
      expect(receipt.deleted['health_record'], 0);
      expect(receipt.requestId, 'req_01');
      expect(receipt.environment, 'live');
    });

    test('percent-encodes an id that needs it', () async {
      final (c, adapter) = server([FakeReply.json(200, _receipt)]);
      await c.users.delete('alice@example.com');
      expect(adapter.sent.single.uri.path, '/v1/users/alice%40example.com');
    });

    test('refuses a padded id before anything is sent, with the shared reason',
        () async {
      final (c, adapter) = server([FakeReply.json(200, _receipt)]);
      await expectLater(
        c.users.delete(' user_42'),
        throwsA(isA<TrackCoreValidationException>()
            .having((e) => e.reason, 'reason', TrackCoreExternalId.reasonUntrimmed)),
      );
      expect(adapter.sent, isEmpty);
    });

    test('surfaces user_not_found as the API exception', () async {
      final (c, _) = server([
        FakeReply.json(
          404,
          jsonEncode({
            'error': {
              'code': 'user_not_found',
              'message': 'No such end-user.',
              'request_id': 'req_01',
            },
          }),
        ),
      ]);
      await expectLater(
        c.users.delete('never_seen'),
        throwsA(isA<TrackCoreApiException>()
            .having((e) => e.code, 'code', TrackCoreErrorCode.userNotFound)),
      );
    });

    test('reads a replayed receipt as such', () async {
      final (c, _) = server([
        FakeReply.json(200, _receipt.replaceFirst('"replayed":false', '"replayed":true')),
      ]);
      final receipt = await c.users.delete('user_42');
      expect(receipt.replayed, isTrue);
    });
  });
}
