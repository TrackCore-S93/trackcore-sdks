/// The three foods endpoints, against the captured responses.
library;

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  (TrackCoreClient, FakeAdapter) client(List<Object> replies) {
    final adapter = FakeAdapter(replies);
    final c = TrackCoreClient.publishable(
      publishableKey: testPublishableKey,
      baseUrl: Uri.parse('https://api.trackcore.dev'),
      httpAdapter: adapter,
      retryPolicy: TrackCoreRetryPolicy.none(),
    );
    addTearDown(c.close);
    return (c, adapter);
  }

  group('autocomplete', () {
    const body = '{"query":"appl","suggestions":['
        '{"id":"tc_food_01HZX","name":"Apples","brand":null},'
        '{"id":"0f8fad5b-d9cb-469f-a165-70867728950e","name":"Apple Juice","brand":"Tree Top"}]}';

    test('asks for suggestions and reads ids that open the food', () async {
      final (c, adapter) = client([FakeReply.json(200, body)]);
      final found = await c.foods.autocomplete('  appl ', limit: 5);

      expect(adapter.sent.single.method, 'GET');
      expect(adapter.sent.single.uri.path, '/v1/foods/autocomplete');
      expect(adapter.sent.single.uri.queryParameters, {'q': 'appl', 'limit': '5'});
      expect(found.query, 'appl');
      expect(found.suggestions, hasLength(2));
      expect(found.suggestions.first.id, 'tc_food_01HZX');
      expect(found.suggestions.first.name, 'Apples');
      expect(found.suggestions.first.brand, isNull);
      expect(found.suggestions.last.brand, 'Tree Top');
    });

    test('sends no limit when none is given, and nothing matching is an empty list', () async {
      final (c, adapter) = client([FakeReply.json(200, '{"query":"zz","suggestions":[]}')]);
      final found = await c.foods.autocomplete('zz');
      expect(adapter.sent.single.uri.queryParameters, {'q': 'zz'});
      expect(found.suggestions, isEmpty);
    });

    test('refuses a short query and a limit out of range without a call', () async {
      final (c, adapter) = client(const []);
      await expectLater(c.foods.autocomplete('a'), throwsA(isA<TrackCoreValidationException>()));
      await expectLater(c.foods.autocomplete('apple', limit: 0), throwsA(isA<TrackCoreValidationException>()));
      await expectLater(c.foods.autocomplete('apple', limit: 21), throwsA(isA<TrackCoreValidationException>()));
      expect(adapter.sent, isEmpty);
    });
  });

  group('search', () {
    test('reads the captured page', () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.searchApple),
      ]);
      final page = await c.foods.search('apple', pageSize: 2);

      expect(page.query, 'apple');
      expect(page.searchType, 'keyword');
      expect(page.page, 0);
      expect(page.pageSize, 2);
      expect(page.pageSizeClamped, isFalse);
      expect(page.hasMore, isTrue);
      expect(page.totalResults, 2003);
      expect(page.results, hasLength(2));
      expect(page.isEmpty, isFalse);
      expect(page.results.first.name, 'Apples');
      // DM-S1: every read returns every serving, search included.
      expect(page.results.first.servings, isNotEmpty);
      expect(page.results.first.servings.first.nutrition.length, 17);

      final request = adapter.sent.single;
      expect(request.uri.path, '/v1/foods/search');
      expect(request.uri.queryParameters, {'q': 'apple', 'page_size': '2'});
    });

    test('trims the query and passes the optional parameters through',
        () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.searchApple),
      ]);
      await c.foods.search('  apple  ',
          page: 3, pageSize: 25, region: 'GB', language: 'en');
      expect(adapter.sent.single.uri.queryParameters, {
        'q': 'apple',
        'page': '3',
        'page_size': '25',
        'region': 'GB',
        'language': 'en',
      });
    });

    test('refuses a short or long query locally, with the server\'s own code',
        () async {
      final (c, adapter) = client([]);

      await expectLater(
        c.foods.search(' a '),
        throwsA(isA<TrackCoreValidationException>()
            .having((e) => e.code, 'code', TrackCoreErrorCode.queryTooShort)
            .having((e) => e.requestId, 'requestId', isNull)),
      );
      await expectLater(
        c.foods.search('x' * 201),
        throwsA(isA<TrackCoreValidationException>()
            .having((e) => e.code, 'code', TrackCoreErrorCode.queryTooLong)),
      );
      expect(adapter.sent, isEmpty, reason: 'no request should have been made');
    });

    test('measures the query in runes, so two CJK characters are two', () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.searchApple),
      ]);
      await c.foods.search('林檎');
      expect(adapter.sent.single.uri.queryParameters['q'], '林檎');

      // An emoji is one rune and four UTF-8 bytes; it must read as one.
      await expectLater(
          c.foods.search('🍎'), throwsA(isA<TrackCoreValidationException>()));
    });

    test('a zero-result search is an empty page, not an error', () async {
      final (c, _) = client([
        FakeReply.json(
          200,
          '{"query":"qqzzxx","search_type":"keyword","page":0,"page_size":20,'
          '"page_size_clamped":false,"total_results":null,"has_more":false,'
          '"results":[]}',
        ),
      ]);
      final page = await c.foods.search('qqzzxx');
      expect(page.isEmpty, isTrue);
      expect(page.totalResults, isNull,
          reason: 'not reported is different from zero');
    });

    test('an outage is an error, never an empty page (US-10)', () async {
      final (c, _) = client([
        FakeReply.fixture(502, Fixtures.errorUpstreamUnavailable),
      ]);
      await expectLater(
        c.foods.search('apple'),
        throwsA(isA<TrackCoreApiException>().having(
          (e) => e.code,
          'code',
          TrackCoreErrorCode.upstreamUnavailable,
        )),
      );
    });
  });

  group('get', () {
    test('reads one food and revalidates the next read', () async {
      const etag = 'W/"1d0ff0a209171ea4827de46a0acd2d67"';
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.foodDetail, headers: {'etag': etag}),
      ]);
      final food = await c.foods.get(Fixtures.appleFoodId);

      expect(food.foodId, Fixtures.appleFoodId);
      expect(food.etag, etag);
      expect(adapter.sent.single.uri.path,
          '/v1/foods/${Fixtures.appleFoodId}');
      expect(c.cache.length, 1);
    });

    test('410 food_gone is the code that justifies pruning a cached id',
        () async {
      final (c, _) = client([
        FakeReply.fixture(410, Fixtures.errorFoodGone),
      ]);
      await expectLater(
        c.foods.get(Fixtures.appleFoodId),
        throwsA(isA<TrackCoreApiException>()
            .having((e) => e.code, 'code', TrackCoreErrorCode.foodGone)
            .having((e) => e.httpStatus, 'httpStatus', 410)),
      );
    });

    test('404 resource_not_found is a string that was never an id', () async {
      final (c, _) = client([
        FakeReply.fixture(404, Fixtures.errorResourceNotFound),
      ]);
      await expectLater(
        c.foods.get('not_a_food_id'),
        throwsA(isA<TrackCoreApiException>().having(
          (e) => e.code,
          'code',
          TrackCoreErrorCode.resourceNotFound,
        )),
      );
    });

    test('an empty id is refused locally', () async {
      final (c, adapter) = client([]);
      await expectLater(
          c.foods.get('   '), throwsA(isA<TrackCoreValidationException>()));
      expect(adapter.sent, isEmpty);
    });

    test('the id is percent-encoded into the path, not concatenated',
        () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.foodDetail),
      ]);
      await c.foods.get('tc_food_../../../admin');
      final uri = adapter.sent.single.uri;
      // The separators are escaped, so the id cannot climb out of the route.
      expect(uri.toString(),
          'https://api.trackcore.dev/v1/foods/tc_food_..%2F..%2F..%2Fadmin');
      expect(uri.pathSegments, ['v1', 'foods', 'tc_food_../../../admin']);
      expect(uri.pathSegments, hasLength(3));
    });
  });

  group('getMany', () {
    test('reads the captured batch, with one id in missing[]', () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.foodsBatch),
      ]);
      final batch = await c.foods.batch(
        [Fixtures.appleFoodId, 'not_a_food_id'],
      );

      expect(batch.found, hasLength(1));
      expect(batch.missing, ['not_a_food_id']);
      expect(batch[Fixtures.appleFoodId], isNotNull);
      expect(batch['not_a_food_id'], isNull);
      expect(batch.found.single.servings.first.nutrition.length, 17);

      expect(adapter.sent.single.uri.queryParameters['ids'],
          '${Fixtures.appleFoodId},not_a_food_id');
    });

    test('de-duplicates before applying the limit', () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.foodsBatch),
      ]);
      // 101 copies of one id is one food, not an error.
      await c.foods.batch(List.filled(101, Fixtures.appleFoodId));
      expect(adapter.sent.single.uri.queryParameters['ids'],
          Fixtures.appleFoodId);
    });

    test('refuses more than 100 distinct ids locally (P-021)', () async {
      final (c, adapter) = client([]);
      await expectLater(
        c.foods.batch(List.generate(101, (i) => 'tc_food_$i')),
        throwsA(isA<TrackCoreValidationException>()
            .having((e) => e.code, 'code', TrackCoreErrorCode.tooManyIds)
            .having((e) => e.field, 'field', 'ids')),
      );
      expect(adapter.sent, isEmpty);

      // 100 is fine.
      final (c2, adapter2) = client([
        FakeReply.fixture(200, Fixtures.foodsBatch),
      ]);
      await c2.foods.batch(List.generate(100, (i) => 'tc_food_$i'));
      expect(adapter2.sent, hasLength(1));
    });

    test('refuses an empty list locally', () async {
      final (c, adapter) = client([]);
      await expectLater(c.foods.batch(const []),
          throwsA(isA<TrackCoreValidationException>()));
      await expectLater(c.foods.batch(const ['', '  ']),
          throwsA(isA<TrackCoreValidationException>()));
      expect(adapter.sent, isEmpty);
    });

    test('a batch is not cached: it is a different representation each time',
        () async {
      final (c, adapter) = client([
        FakeReply.fixture(200, Fixtures.foodsBatch, headers: {'etag': 'W/"x"'}),
        FakeReply.fixture(200, Fixtures.foodsBatch),
      ]);
      await c.foods.batch([Fixtures.appleFoodId]);
      await c.foods.batch([Fixtures.appleFoodId]);
      expect(adapter.sent, hasLength(2));
      expect(c.cache.length, 0);
    });
  });

  group('capabilities and health', () {
    test('health reads the probe', () async {
      final (c, adapter) = client([FakeReply.fixture(200, Fixtures.healthz)]);
      final health = await c.health();
      expect(health.isOk, isTrue);
      expect(health.version, '0.1.0');
      expect(adapter.sent.single.uri.path, '/healthz');
    });

    test('capabilities reads the catalogue, coming-soon rows included',
        () async {
      // No live capture: /v1/capabilities is served by the gateway, which needs
      // a database. The body here is built from the spec's Capability schema.
      final (c, adapter) = client([
        FakeReply.json(200, '''
{"environment":"test","capabilities":[
 {"code":"nutrition.database","name":"Nutrition Database",
  "description":"Food search and reads.","availability":"v1",
  "selectable":true,"billable":true,"requires_entitlement":true,
  "billed_as":null,"requires_dpa":false,"cost_class":"standard"},
 {"code":"ai.label","name":"Label AI","description":"Read a nutrition label.",
  "availability":"coming_soon","selectable":false,"billable":false,
  "requires_entitlement":true,"billed_as":"ai.vision","requires_dpa":true,
  "cost_class":"ai"}]}'''),
      ]);

      final catalogue = await c.capabilities.list();
      expect(catalogue.environment, CatalogueEnvironment.test);
      expect(catalogue.capabilities, hasLength(2));

      final comingSoon = catalogue.capabilities.last;
      expect(comingSoon.availability, CapabilityAvailability.comingSoon);
      expect(comingSoon.costClass, CapabilityCostClass.ai);
      expect(catalogue['nutrition.database']?.availability,
          CapabilityAvailability.v1);
      // PF-A2 wants both halves: visible AND not selectable.
      expect(comingSoon.selectable, isFalse);
      expect(comingSoon.billable, isFalse);
      expect(comingSoon.billedAs, 'ai.vision');
      expect(comingSoon.requiresDpa, isTrue);
      expect(adapter.sent.single.uri.path, '/v1/capabilities');
    });
  });

  group('barcode lookup', () {
    test('reads a hit, including the decimal lexeme', () async {
      final food = Fixtures.text(Fixtures.foodDetail)
          .replaceFirst('"food_type":"search_food"', '"food_type":"scan_food"');
      final (c, adapter) = client([
        FakeReply.json(
          200,
          '{"barcode":"3017624010701","barcode_format":"EAN_13","status":"found",'
          '"food":$food,"resolved_by":"open_food_facts"}',
        ),
      ]);
      final result = await c.barcode.lookup('3017624010701');
      expect(result.status, BarcodeStatus.found);
      expect(result.barcodeFormat, BarcodeFormat.ean13);
      expect(result.food?.foodType, FoodType.scanFood);
      expect(result.food?.servings.first.metricAmount.toString(), '138.000');
      expect(result.resolvedBy, 'open_food_facts');
      expect(result.suggestionUrl, isNull);
      expect(adapter.sent.single.uri.path, '/v1/foods/barcode/3017624010701');
    });

    test('a miss is a result', () async {
      final (c, _) = client([
        FakeReply.json(
          200,
          '{"barcode":"96385074","barcode_format":"EAN_8","status":"not_found",'
          '"food":null,"resolved_by":null,"suggestion_url":"/v1/foods/suggestions"}',
        ),
      ]);
      final result = await c.barcode.lookup('96385074');
      expect(result.isFound, isFalse);
      expect(result.food, isNull);
      expect(result.suggestionUrl, '/v1/foods/suggestions');
    });

    test('invalid_barcode is the server error', () async {
      final (c, _) = client([
        FakeReply.json(
          400,
          '{"error":{"code":"invalid_barcode","message":"The supplied barcode is not valid.",'
          '"request_id":"req_test","docs_url":"https://docs.trackcore.dev/errors/invalid_barcode",'
          '"retry_after_seconds":null}}',
        ),
      ]);
      await expectLater(
        c.barcode.lookup('abc'),
        throwsA(isA<TrackCoreApiException>().having(
          (e) => e.code,
          'code',
          TrackCoreErrorCode.invalidBarcode,
        )),
      );
    });
  });

  group('lifecycle', () {
    test('close() releases the adapter and is idempotent', () {
      final adapter = FakeAdapter(const []);
      final c = TrackCoreClient.publishable(
        publishableKey: testPublishableKey,
        httpAdapter: adapter,
      );
      expect(adapter.closed, isFalse);
      c
        ..close()
        ..close();
      expect(adapter.closed, isTrue);
      expect(c.cache.length, 0);
    });
  });
}
