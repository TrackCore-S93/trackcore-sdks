/// `GET /v1/foods*` — search, read one, read up to 100.
library;

import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import '../http/transport.dart';
import '../models/food.dart';
import '../models/results.dart';

/// The foods surface.
///
/// Reached through `TrackCoreClient.foods`; not constructed directly.
///
/// ## There is no `scale` here, and that is deliberate
///
/// `SDK-C2` forbids client-side portion scaling, `DM-N10` forbids it again, and
/// the customer's `grounds` app demonstrated why: it scaled a hand-written
/// subset of nutrient fields and silently lost 12 of 19. The server endpoint
/// that would do it properly (`POST /v1/foods/scale`) is not built yet, so this
/// SDK offers no scaling at all rather than a client-side approximation.
///
/// For the portions a provider publishes — which is almost all of them —
/// nothing needs scaling: every read returns every serving (DM-S1), so
/// `Food.servingById` is the portion change.
final class TrackCoreFoodsApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreFoodsApi(this._transport);

  final TrackCoreTransport _transport;

  /// The shortest query the server accepts.
  static const int minQueryLength = 2;

  /// The longest query the server accepts.
  static const int maxQueryLength = 200;

  /// The most ids one batch read may carry (P-021).
  static const int maxBatchIds = 100;

  /// Searches foods by name.
  ///
  /// A query that matches nothing is **not** an error: it is a page with an
  /// empty [SearchResults.results]. An outage is a
  /// [TrackCoreApiException] with [TrackCoreErrorCode.upstreamUnavailable].
  /// Keeping the two apart is US-10 and is the whole point of the split.
  ///
  /// [query] is trimmed and must be 2–200 characters measured in runes, so a
  /// two-character CJK query is a valid two-character query. A query outside
  /// that range is refused here, without a network call, as a
  /// [TrackCoreValidationException] carrying
  /// [TrackCoreErrorCode.queryTooShort] or [TrackCoreErrorCode.queryTooLong].
  ///
  /// [pageSize] above the server's maximum is clamped rather than refused, and
  /// the page reports it: check [SearchResults.pageSizeClamped].
  Future<SearchResults> search(
    String query, {
    int? page,
    int? pageSize,
    String? region,
    String? language,
  }) async {
    final trimmed = query.trim();
    final length = trimmed.runes.length;
    if (length < minQueryLength) {
      throw const TrackCoreValidationException(
        'The search query is shorter than $minQueryLength characters.',
        code: TrackCoreErrorCode.queryTooShort,
        field: 'q',
      );
    }
    if (length > maxQueryLength) {
      throw const TrackCoreValidationException(
        'The search query is longer than $maxQueryLength characters.',
        code: TrackCoreErrorCode.queryTooLong,
        field: 'q',
      );
    }
    if (page != null && page < 0) {
      throw const TrackCoreValidationException(
        'page must not be negative.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'page',
      );
    }
    if (pageSize != null && pageSize < 1) {
      throw const TrackCoreValidationException(
        'page_size must be at least 1.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'page_size',
      );
    }

    final result = await _transport.get(
      '/v1/foods/search',
      query: <String, String>{
        'q': trimmed,
        if (page != null) 'page': '$page',
        if (pageSize != null) 'page_size': '$pageSize',
        if (region != null) 'region': region,
        if (language != null) 'language': language,
      },
    );
    return SearchResults.fromJson(result.body);
  }

  /// The most suggestions [autocomplete] may ask for.
  static const int maxAutocompleteLimit = 20;

  /// The list a search box shows while the user types.
  ///
  /// Each [FoodSuggestion] is a name, a brand and an id. The id is the food's
  /// TrackCore id: pass it to [get] to open the food the user tapped. A
  /// suggestion carries no servings and no nutrition, which is what keeps it
  /// quick enough to call on every keystroke.
  ///
  /// Nothing matching is an empty [AutocompleteResults.suggestions], never an
  /// error. Metered as `nutrition.search`, the same as [search].
  ///
  /// [query] is trimmed and must be 2–200 characters, as it is for [search].
  /// [limit] is 1 to 20; the server uses 8 when it is left out.
  Future<AutocompleteResults> autocomplete(String query, {int? limit}) async {
    final trimmed = query.trim();
    final length = trimmed.runes.length;
    if (length < minQueryLength) {
      throw const TrackCoreValidationException(
        'The search query is shorter than $minQueryLength characters.',
        code: TrackCoreErrorCode.queryTooShort,
        field: 'q',
      );
    }
    if (length > maxQueryLength) {
      throw const TrackCoreValidationException(
        'The search query is longer than $maxQueryLength characters.',
        code: TrackCoreErrorCode.queryTooLong,
        field: 'q',
      );
    }
    if (limit != null && (limit < 1 || limit > maxAutocompleteLimit)) {
      throw const TrackCoreValidationException(
        'limit must be between 1 and $maxAutocompleteLimit.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'limit',
      );
    }
    final result = await _transport.get(
      '/v1/foods/autocomplete',
      query: <String, String>{
        'q': trimmed,
        if (limit != null) 'limit': '$limit',
      },
    );
    return AutocompleteResults.fromJson(result.body);
  }

  /// Reads one food by its TrackCore id.
  ///
  /// Revalidated with `If-None-Match` (SDK-O4): a repeat read inside the cache
  /// TTL makes no network call at all, and after it makes one that usually
  /// comes back `304` with no body.
  ///
  /// Throws [TrackCoreApiException] with:
  ///
  /// * [TrackCoreErrorCode.foodGone] — the food existed and its provider no
  ///   longer resolves it. This is the one code that justifies pruning the id
  ///   from a cache or a favourites list.
  /// * [TrackCoreErrorCode.resourceNotFound] — the string was never a
  ///   TrackCore food id. Nothing went anywhere.
  Future<Food> get(String foodId) async {
    if (foodId.trim().isEmpty) {
      throw const TrackCoreValidationException(
        'food_id must not be empty.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'food_id',
      );
    }
    final result = await _transport.get(
      '/v1/foods/${Uri.encodeComponent(foodId.trim())}',
      cacheable: true,
    );
    return Food.fromJson(result.body);
  }

  /// Reads up to 100 foods in one call.
  ///
  /// One request in, one response out: the fan-out underneath is the server's
  /// problem. `grounds`' migration needed roughly 204 sequential calls per user
  /// and hand-rolled chunk-of-10 throttling; this is the endpoint that exists
  /// so nobody writes that again.
  ///
  /// Ids are de-duplicated before the limit is applied, so 101 copies of one id
  /// is one food and not an error. More than 100 **distinct** ids is refused
  /// here, without a network call, as a [TrackCoreValidationException] carrying
  /// [TrackCoreErrorCode.tooManyIds].
  ///
  /// Check [BatchReadResult.missing]. An id in it is genuinely unresolvable, so
  /// acting on it is safe; a transient failure fails the whole call instead,
  /// precisely so that an outage can never read as an absence.
  Future<BatchReadResult> batch(Iterable<String> foodIds) async {
    final unique = <String>[];
    final seen = <String>{};
    for (final id in foodIds) {
      final trimmed = id.trim();
      if (trimmed.isEmpty || !seen.add(trimmed)) continue;
      unique.add(trimmed);
    }

    if (unique.isEmpty) {
      throw const TrackCoreValidationException(
        'ids must contain at least one food id.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'ids',
      );
    }
    if (unique.length > maxBatchIds) {
      throw const TrackCoreValidationException(
        'A batch read takes at most $maxBatchIds ids.',
        code: TrackCoreErrorCode.tooManyIds,
        field: 'ids',
      );
    }

    final result = await _transport.get(
      '/v1/foods',
      query: <String, String>{'ids': unique.join(',')},
    );
    return BatchReadResult.fromJson(result.body);
  }
}
