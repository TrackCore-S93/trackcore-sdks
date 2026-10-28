/// End-to-end against a running service, over a real socket.
///
/// Skipped unless `TRACKCORE_BASE_URL` is set, so `dart test` stays hermetic.
/// To run it:
///
/// ```sh
/// # terminal 1 — the nutrition service, against the live provider or a stub
/// FOOD_API_BASE_URL=… NUTRITION_LISTEN_ADDR=127.0.0.1:9912 \
///     go run ./services/nutrition/cmd/nutritiond
///
/// # terminal 2
/// TRACKCORE_BASE_URL=http://127.0.0.1:9912 dart test test/live_integration_test.dart
/// ```
///
/// This is the test that catches what a fixture cannot: that the real
/// `dart:io` adapter, a real socket, a real chunked response and a real
/// `If-None-Match` round trip all preserve what the fixtures say they do. The
/// decimal guarantee in particular is only worth as much as its weakest hop.
///
/// `TRACKCORE_PUBLISHABLE_KEY` is optional: `/v1/foods*` is served on loopback
/// with no auth today (T-064 puts it behind the gateway and is not built), so a
/// well-formed placeholder is enough to exercise the client.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

void main() {
  final baseUrl = Platform.environment['TRACKCORE_BASE_URL'];
  final key = Platform.environment['TRACKCORE_PUBLISHABLE_KEY'] ??
      'tc_pk_test_${'a' * 40}';

  group(
    'live',
    skip: baseUrl == null ? 'set TRACKCORE_BASE_URL to run these' : null,
    () {
      late TrackCoreClient client;
      final seen = <TrackCoreResponseMeta>[];

      setUp(() {
        seen.clear();
        client = TrackCoreClient.publishable(
          publishableKey: key,
          baseUrl: Uri.parse(baseUrl!),
          // Force a revalidation on every repeat read rather than a straight
          // cache hit, so the 304 path is the one under test.
          cacheOptions: const TrackCoreCacheOptions(ttl: Duration.zero),
          onResponse: seen.add,
        );
      });
      tearDown(() => client.close());

      test('the service is up', () async {
        final health = await client.health();
        expect(health.isOk, isTrue);
        expect(health.version, isNotEmpty);
      });

      test('search returns foods with complete serving lists', () async {
        final page = await client.foods.search('apple', pageSize: 2);
        expect(page.searchType, 'keyword');
        expect(page.results, isNotEmpty);
        expect(page.pageSize, 2);
        for (final food in page.results) {
          expect(food.foodId, startsWith('tc_food_'));
          expect(food.servings, isNotEmpty, reason: 'DM-S1');
          for (final serving in food.servings) {
            expect(serving.nutrition.length, greaterThan(0));
          }
        }
      });

      test('a decimal survives a real socket, not just a fixture', () async {
        final page = await client.foods.search('apple', pageSize: 2);
        final food = await client.foods.get(page.results.first.foodId);

        // Every number that crossed the wire is an exact decimal, and nothing
        // on the way through was a double. If any hop — chunked transfer,
        // UTF-8 decode, the parser — had gone through `num`, a token with
        // trailing zeros would have lost them.
        var checked = 0;
        for (final serving in food.servings) {
          for (final code in serving.nutrition.codes) {
            final value = serving.nutrition[code];
            if (value == null) continue;
            expect(value.value, isA<TcDecimal>());
            // A plain decimal literal: no exponent, no NaN, no quoted numeral.
            expect(value.value.toString(), matches(RegExp(r'^-?\d+(\.\d+)?$')));
            checked++;
          }
          if (serving.metricAmount != null) {
            expect(serving.metricAmount.toString(),
                matches(RegExp(r'^-?\d+(\.\d+)?$')));
          }
        }
        expect(checked, greaterThan(10));

        // The specific token the brief names, off a real socket.
        final metric =
            food.servings.firstWhere((s) => s.isMetricDefault).metricAmount!;
        expect(metric.toPlainString(), '100');
        expect(metric.toString(), contains('100'));
      });

      test('a repeat read revalidates and comes back 304', () async {
        final page = await client.foods.search('apple', pageSize: 1);
        final id = page.results.first.foodId;

        final first = await client.foods.get(id);
        final second = await client.foods.get(id);

        expect(seen.map((m) => m.statusCode), contains(304),
            reason: 'the second read should have revalidated');
        expect(second.etag, first.etag);
        expect(second.servings.length, first.servings.length);
        expect(
          second.servings.first.nutrition.codes.toList(),
          first.servings.first.nutrition.codes.toList(),
        );
      });

      test('a batch read lists an unresolvable id in missing[]', () async {
        final page = await client.foods.search('apple', pageSize: 1);
        final batch = await client.foods
            .batch([page.results.first.foodId, 'not_a_food_id']);
        expect(batch.found, hasLength(1));
        expect(batch.missing, ['not_a_food_id']);
      });

      test('a bad id is a typed error with a request id', () async {
        await expectLater(
          client.foods.get('tc_food_ZZZZZZZZZZZZZZZZZZZZZZZZZZ'),
          throwsA(isA<TrackCoreApiException>()
              .having((e) => e.requestId, 'requestId', isNotNull)
              .having(
                (e) => e.code,
                'code',
                anyOf(TrackCoreErrorCode.resourceNotFound,
                    TrackCoreErrorCode.foodGone),
              )),
        );
      });

      test('a method mismatch is 404, not 405 — the documented gap', () async {
        // contracts/README.md, "Two gaps": the enumeration has no slot for 405,
        // so both services answer a wrong method with resource_not_found. An
        // SDK that expected 405 would mis-handle it; this pins the behaviour.
        final adapter = IoHttpAdapterProbe(Uri.parse(baseUrl!));
        final response = await adapter.post('/v1/foods/search');
        expect(response.statusCode, 404);
        expect(response.body, contains('resource_not_found'));
      });
    },
  );
}

/// A direct HTTP probe for behaviour the SDK has no method for.
///
/// The SDK sends only GETs, so a method mismatch cannot be produced through it.
class IoHttpAdapterProbe {
  /// Probes [baseUrl].
  IoHttpAdapterProbe(this.baseUrl);

  /// The service root.
  final Uri baseUrl;

  /// Sends a bare POST and returns the status and body.
  Future<({int statusCode, String body})> post(String path) async {
    final http = HttpClient();
    try {
      final request = await http.postUrl(baseUrl.replace(path: path));
      final response = await request.close();
      final body = await response.transform(const SystemEncoding().decoder).join();
      return (statusCode: response.statusCode, body: body);
    } finally {
      http.close(force: true);
    }
  }
}
