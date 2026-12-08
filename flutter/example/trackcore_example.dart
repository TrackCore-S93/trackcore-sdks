// A runnable walk through the whole core SDK (T-117, the Flutter half).
//
//   dart run example/trackcore_example.dart
//
// With no arguments it runs against a built-in replay of the captured
// responses in `test/fixtures/`, so it works with no server, no key and no
// network. To run it against a real service:
//
//   TRACKCORE_BASE_URL=http://127.0.0.1:9912 \
//   TRACKCORE_PUBLISHABLE_KEY=tc_pk_test_… \
//   dart run example/trackcore_example.dart
//
// It covers: create a client, search, read one food, handle a `missing[]`
// entry, and switch on a typed error.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:trackcore/trackcore.dart';

Future<void> main() async {
  final baseUrl = Platform.environment['TRACKCORE_BASE_URL'];
  final key = Platform.environment['TRACKCORE_PUBLISHABLE_KEY'];
  final live = baseUrl != null && key != null;

  if (!live) {
    stdout.writeln(
      'No TRACKCORE_BASE_URL / TRACKCORE_PUBLISHABLE_KEY in the environment.\n'
      'Replaying the captured responses from test/fixtures/ instead.\n',
    );
  }

  // --- 1. Create a client ---------------------------------------------------
  //
  // `publishable` is the constructor for anything you ship. Passing a
  // `tc_sk_…` key here throws, and on iOS, Android or web there is no
  // constructor that accepts one at all.
  final client = TrackCoreClient.publishable(
    publishableKey: live ? key : 'tc_pk_test_${'a' * 40}',
    baseUrl: Uri.parse(baseUrl ?? 'https://api.trackcore.app'),
    httpAdapter: live ? null : _ReplayAdapter(),
    onResponse: (meta) => stdout.writeln(
      '  → ${meta.method} ${meta.path} '
      '${meta.statusCode} in ${meta.elapsed.inMilliseconds}ms, '
      '${meta.attempts} attempt(s)'
      '${meta.servedFromCache ? meta.revalidated ? ", revalidated" : ", from cache" : ""}',
    ),
  );

  try {
    // --- 2. Search ----------------------------------------------------------
    stdout.writeln('Searching for "apple"…');
    final page = await client.foods.search('apple', pageSize: 2);
    stdout.writeln(
      '  ${page.results.length} of ${page.totalResults ?? "an unreported number of"} '
      'results, ${page.searchType} search, page ${page.page}'
      '${page.hasMore ? ", more available" : ""}',
    );
    for (final result in page.results) {
      stdout.writeln('  • ${result.name}'
          '${result.brand == null ? "" : " — ${result.brand}"} '
          '(${result.servings.length} servings) ${result.foodId}');
    }

    // --- 3. Read one food ---------------------------------------------------
    final first = page.results.first;
    stdout.writeln('\nReading ${first.foodId}…');
    final food = await client.foods.get(first.foodId);

    stdout.writeln('  ${food.name} — data quality ${food.dataQuality.name}, '
        'loggable: ${food.isLoggable}');
    stdout.writeln('  from ${food.provenance.source.wireName} '
        '#${food.provenance.upstreamId}, '
        'snapshot ${food.provenance.snapshotAt}');

    // Changing the portion means choosing a different serving. Every read
    // returns every serving (DM-S1), so this needs no arithmetic and no second
    // call — which is the whole point: `grounds` lost 12 of 19 nutrients
    // scaling by hand.
    stdout.writeln('\n  Portions:');
    for (final serving in food.servings) {
      final energy = serving.nutrition['energy'];
      stdout.writeln('   • ${serving.description.padRight(44)} '
          '${energy == null ? "—" : "${energy.value} ${energy.rawUnit}"}');
    }

    final serving = food.defaultServing!;
    stdout.writeln('\n  Nutrition for "${serving.description}" '
        '(${serving.nutrition.length} nutrients):');
    for (final code in serving.nutrition.codes) {
      final value = serving.nutrition[code];
      // Three states, kept apart: a value, a null the provider never gave, and
      // a zero the provider reported. `null` is never `0` (DM-N2).
      stdout.writeln('   ${code.padRight(22)} '
          '${value == null ? "— (not supplied)" : "${value.value} ${value.rawUnit}"}');
    }

    // The values are exact decimals, not doubles. `138.000` is still `138.000`.
    stdout.writeln('\n  metric_amount is exactly '
        '"${serving.metricAmount}" (${serving.metricAmount.runtimeType})');

    // --- 4. The cache -------------------------------------------------------
    stdout.writeln('\nReading it again (expect no network call)…');
    await client.foods.get(first.foodId);

    // --- 5. A batch read, with a missing[] entry ----------------------------
    stdout.writeln('\nBatch-reading two ids, one of which is not a food id…');
    final batch = await client.foods.batch([first.foodId, 'not_a_food_id']);
    stdout.writeln('  found: ${batch.found.map((f) => f.name).join(", ")}');
    for (final id in batch.missing) {
      // `missing[]` means genuinely unresolvable — malformed, or another
      // tenant's custom food. A transient failure fails the whole call
      // instead, so it is safe to act on this: drop the favourite, prune the
      // cache row.
      stdout.writeln('  missing: $id — safe to drop from a local list');
    }

    // --- 6. A typed error ---------------------------------------------------
    stdout.writeln('\nAsking for a food that is not there…');
    try {
      await client.foods.get('tc_food_ZZZZZZZZZZZZZZZZZZZZZZZZZZ');
      stdout.writeln('  (unexpectedly succeeded)');
    } on TrackCoreApiException catch (error) {
      // Switch on `code`, never on `message`.
      switch (error.code) {
        case TrackCoreErrorCode.foodGone:
          stdout.writeln('  food_gone — the provider dropped it; '
              'prune it from any cache');
        case TrackCoreErrorCode.resourceNotFound:
          stdout.writeln('  resource_not_found — that was never a food id');
        case TrackCoreErrorCode.capabilityMaintenance:
          stdout.writeln('  maintenance — show a banner, come back in '
              '${error.retryAfter?.inMinutes} minutes');
        default:
          stdout.writeln('  ${error.code.name}: ${error.message}');
      }
      stdout.writeln('  request_id ${error.requestId} — quote it in support');
      stdout.writeln('  ${error.docsUrl}');
    }

    // A request the SDK refuses without calling the server at all.
    try {
      await client.foods.search('a');
    } on TrackCoreValidationException catch (error) {
      stdout.writeln('\nRefused locally: ${error.code.name} '
          '(no request was made, so there is no request_id)');
    }
  } on TrackCoreTransportException catch (error) {
    stdout.writeln('\nCould not reach TrackCore: ${error.message} '
        '(${error.attempts} attempt(s), ${error.kind.name})');
    exitCode = 1;
  } finally {
    // Always. On a Flutter screen this belongs in dispose().
    client.close();
  }
}

/// Replays the captured fixtures so the example runs with no server.
///
/// Not part of the SDK — an example app would never write one of these. It is
/// here so that `dart run example/trackcore_example.dart` works on a laptop
/// with no network, which is what makes it a *runnable* example.
class _ReplayAdapter implements TrackCoreHttpAdapter {
  @override
  Future<TrackCoreRawResponse> send(TrackCoreRawRequest request) async {
    final path = request.uri.path;
    final (status, fixture) = switch (path) {
      '/v1/foods/search' => (200, 'search_apple_page_size_2.json'),
      '/v1/foods' => (200, 'foods_batch.json'),
      '/healthz' => (200, 'healthz.json'),
      '/v1/foods/tc_food_ZZZZZZZZZZZZZZZZZZZZZZZZZZ' => (
          410,
          'error_food_gone.json'
        ),
      _ when path.startsWith('/v1/foods/') => (200, 'food_detail.json'),
      _ => (404, 'error_resource_not_found.json'),
    };

    final body = File('test/fixtures/$fixture').readAsStringSync();
    final etag = status == 200 && fixture == 'food_detail.json'
        ? (jsonDecode(body) as Map<String, Object?>)['etag']! as String
        : null;

    if (etag != null && request.headers['if-none-match'] == etag) {
      return TrackCoreRawResponse(
        statusCode: 304,
        headers: {'etag': etag, 'x-request-id': 'req_replay'},
        bodyBytes: Uint8List(0),
      );
    }

    return TrackCoreRawResponse(
      statusCode: status,
      headers: {
        'content-type': 'application/json',
        'x-request-id': 'req_replay',
        if (etag != null) 'etag': etag,
      },
      bodyBytes: Uint8List.fromList(utf8.encode(body)),
    );
  }

  @override
  void close() {}
}
