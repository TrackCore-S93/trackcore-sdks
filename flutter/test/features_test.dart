/// `features.list`: which features are on and off for the app, and why.
library;

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

const _list = '{"environment":"live","features":['
    '{"code":"nutrition.search","name":"Food Search","enabled":true,"reason":null},'
    '{"code":"ai.label","name":"Label AI","enabled":false,"reason":"feature_off_for_app"},'
    '{"code":"ai.fridge","name":"FridgeAI","enabled":false,"reason":"not_in_plan"},'
    '{"code":"health.sync","name":"Health sync","enabled":false,"reason":"dpa_required"},'
    '{"code":"diary","name":"Diary","enabled":false,"reason":"a_reason_added_later"}]}';

void main() {
  (TrackCoreClient, FakeAdapter) client(FakeReply reply) {
    final adapter = FakeAdapter([reply]);
    final client = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      httpAdapter: adapter,
      retryPolicy: TrackCoreRetryPolicy.none(),
    );
    addTearDown(client.close);
    client.setSession('tc_st_test');
    return (client, adapter);
  }

  test('reads every feature with on or off and the reason', () async {
    final (c, adapter) = client(FakeReply.json(200, _list));
    final features = await c.features.list();
    expect(adapter.sent.single.uri.path, '/v1/features');
    expect(features.environment, CatalogueEnvironment.live);
    expect(features.features, hasLength(5));

    final search = features['nutrition.search']!;
    expect(search.name, 'Food Search');
    expect(search.enabled, isTrue);
    expect(search.reason, isNull);

    expect(features['ai.label']!.reason, FeatureOffReason.featureOffForApp);
    expect(features['ai.fridge']!.reason, FeatureOffReason.notInPlan);
    expect(features['health.sync']!.reason, FeatureOffReason.dpaRequired);
  });

  test('isOn answers for one code, and off for what it does not know',
      () async {
    final (c, _) = client(FakeReply.json(200, _list));
    final features = await c.features.list();
    expect(features.isOn('nutrition.search'), isTrue);
    expect(features.isOn('ai.label'), isFalse);
    expect(features.isOn('ai.fridge'), isFalse);
    expect(features.isOn('health.sync'), isFalse);
    // A reason this build has not heard of is still off, and still readable.
    expect(features.isOn('diary'), isFalse);
    expect(features['diary']!.reason, FeatureOffReason.unknown);
    expect(features['diary']!.reasonName, 'a_reason_added_later');
    // So is a feature the list does not carry.
    expect(features.isOn('ai.coach'), isFalse);
    expect(features['ai.coach'], isNull);
  });

  test('a row the server marks on and gives a reason for is off', () {
    final odd = FeatureList.fromJson(const <String, Object?>{
      'environment': 'test',
      'features': <Object?>[
        <String, Object?>{'code': 'diary', 'name': 'Diary', 'enabled': true, 'reason': 'not_in_plan'},
        <String, Object?>{'code': 'ai.nlp', 'name': 'Voice'},
        'not a row',
      ],
    });
    expect(odd.features, hasLength(2));
    expect(odd.isOn('diary'), isFalse);
    expect(odd.isOn('ai.nlp'), isFalse);
  });

  test('a call to a feature the app switched off says so', () async {
    final (c, _) = client(FakeReply.json(403,
        '{"error":{"code":"entitlement_required","message":"The ai.label feature is switched off for this app. Its owner can switch it on in the dashboard.",'
        '"request_id":"req_1","docs_url":"https://docs.trackcore.dev/errors/entitlement_required","retry_after_seconds":null,'
        '"domain":"label","reason":"feature_off_for_app","capability":"ai.label"}}'));
    await expectLater(
      c.features.list(),
      throwsA(isA<TrackCoreApiException>()
          .having((e) => e.code, 'code', TrackCoreErrorCode.entitlementRequired)
          .having((e) => e.reason, 'reason', 'feature_off_for_app')
          .having((e) => e.fields['capability'], 'capability', 'ai.label')),
    );
  });
}
