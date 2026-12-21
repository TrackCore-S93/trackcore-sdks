// ╔══════════════════════════════════════════════════════════════════════════╗
// ║  PLACEHOLDER — T-107 REPLACES THIS FILE                                  ║
// ║  Hand-written against captured responses, reconciled against             ║
// ║  contracts/openapi.yaml on 2026-10-27. Type names are the spec's schema  ║
// ║  names, matching the JS SDK (SDK-C9).                                    ║
// ╚══════════════════════════════════════════════════════════════════════════╝

/// The shapes the foods endpoints return, plus barcode lookup, capabilities and health.
library;

import '../json/tc_decimal.dart';
import 'enums.dart';
import 'food.dart';

/// One row of a typeahead list.
final class FoodSuggestion {
  /// Creates a suggestion.
  const FoodSuggestion({required this.id, required this.name, this.brand});

  /// Reads one suggestion.
  factory FoodSuggestion.fromJson(Map<String, Object?> json) => FoodSuggestion(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        brand: json['brand'] as String?,
      );

  /// The food's TrackCore id. Pass it to `foods.get` to open the food.
  final String id;

  /// The food's name.
  final String name;

  /// The brand, or `null` for a generic food.
  final String? brand;
}

/// `GET /v1/foods/autocomplete`.
final class AutocompleteResults {
  /// Creates a list of suggestions.
  const AutocompleteResults({required this.query, required this.suggestions});

  /// Reads a `/v1/foods/autocomplete` body.
  factory AutocompleteResults.fromJson(Map<String, Object?> json) => AutocompleteResults(
        query: json['query'] as String? ?? '',
        suggestions: switch (json['suggestions']) {
          final List<Object?> list => List.unmodifiable(
              list.whereType<Map<String, Object?>>().map(FoodSuggestion.fromJson),
            ),
          _ => const <FoodSuggestion>[],
        },
      );

  /// The query as the server read it.
  final String query;

  /// The suggestions, in the catalogue's order. Empty when nothing matches.
  final List<FoodSuggestion> suggestions;
}

/// `GET /v1/foods/search`.
final class SearchResults {
  /// Creates a page of results.
  const SearchResults({
    required this.query,
    required this.searchType,
    required this.page,
    required this.pageSize,
    required this.pageSizeClamped,
    required this.hasMore,
    required this.results,
    this.totalResults,
  });

  /// Reads a `/v1/foods/search` body.
  factory SearchResults.fromJson(Map<String, Object?> json) => SearchResults(
        query: json['query'] as String? ?? '',
        searchType: json['search_type'] as String? ?? '',
        page: _int(json['page']) ?? 0,
        pageSize: _int(json['page_size']) ?? 0,
        pageSizeClamped: json['page_size_clamped'] as bool? ?? false,
        hasMore: json['has_more'] as bool? ?? false,
        totalResults: _int(json['total_results']),
        results: switch (json['results']) {
          final List<Object?> list => List.unmodifiable(
              list.map((f) => Food.fromJson(f! as Map<String, Object?>)),
            ),
          _ => const <Food>[],
        },
      );

  /// The query the server actually ran, trimmed.
  final String query;

  /// What kind of search ran. Always `keyword`, reported every time.
  ///
  /// A `const` in the spec, kept as a `String` here because its value carries
  /// no branch. D-002 / P-007: keyword matching, not meaning matching — the
  /// other word appears on no customer-facing surface, enforced by a CI check.
  final String searchType;

  /// The zero-based page number.
  final int page;

  /// The page size that was **actually applied**, after clamping.
  ///
  /// Reported rather than silently ignored (edge case 5).
  final int pageSize;

  /// Whether the server reduced the requested page size.
  ///
  /// Asking for nothing and getting the default is **not** a clamp.
  final bool pageSizeClamped;

  /// Whether another page exists.
  final bool hasMore;

  /// How many results exist in total, or `null` where the provider gave none.
  ///
  /// **A missing total is not zero.**
  final int? totalResults;

  /// The foods on this page, each with its full serving list (DM-S1).
  final List<Food> results;

  /// Whether this page has no results.
  ///
  /// A query that matched nothing is a `200` with an empty list, **never** the
  /// answer to an outage (US-10).
  bool get isEmpty => results.isEmpty;

  /// Whether this page has results.
  bool get isNotEmpty => results.isNotEmpty;

  @override
  String toString() =>
      'SearchResults("$query", page $page, ${results.length} result(s))';
}

/// `GET /v1/foods?ids=a,b,c`.
final class BatchReadResult {
  /// Creates a batch result.
  const BatchReadResult({required this.found, required this.missing});

  /// Reads a `/v1/foods?ids=…` body.
  factory BatchReadResult.fromJson(Map<String, Object?> json) =>
      BatchReadResult(
        found: switch (json['found']) {
          final List<Object?> list => List.unmodifiable(
              list.map((f) => Food.fromJson(f! as Map<String, Object?>)),
            ),
          _ => const <Food>[],
        },
        missing: switch (json['missing']) {
          final List<Object?> list =>
            List.unmodifiable(list.whereType<String>()),
          _ => const <String>[],
        },
      );

  /// The foods that resolved.
  final List<Food> found;

  /// The ids that did not resolve, in request order.
  ///
  /// **Every unresolvable id is listed; none is silently omitted** (US-5). An
  /// id is here because it is genuinely unresolvable — malformed, or another
  /// tenant's custom food — and **never** because a lookup failed transiently:
  /// that is a `502` for the whole request. That split is deliberate on the
  /// server, and it is what makes it safe to act on this list (dropping a
  /// favourite, pruning a cache), which you could not do if an outage could put
  /// an id in it.
  final List<String> missing;

  /// The food with [foodId], or `null` if it was in [missing].
  Food? operator [](String foodId) {
    for (final food in found) {
      if (food.foodId == foodId) return food;
    }
    return null;
  }

  @override
  String toString() =>
      'BatchReadResult(${found.length} found, ${missing.length} missing)';
}

/// One row of the capability catalogue (PF-A2).
final class Capability {
  /// Creates a capability row.
  const Capability({
    required this.code,
    required this.name,
    required this.description,
    required this.availability,
    required this.selectable,
    required this.billable,
    required this.requiresEntitlement,
    required this.requiresDpa,
    required this.costClass,
    this.billedAs,
  });

  /// Reads one `capabilities[]` entry.
  factory Capability.fromJson(Map<String, Object?> json) => Capability(
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
        availability: CapabilityAvailability.fromWireName(
            json['availability'] as String?),
        selectable: json['selectable'] as bool? ?? false,
        billable: json['billable'] as bool? ?? false,
        requiresEntitlement: json['requires_entitlement'] as bool? ?? false,
        requiresDpa: json['requires_dpa'] as bool? ?? false,
        costClass:
            CapabilityCostClass.fromWireName(json['cost_class'] as String?),
        billedAs: json['billed_as'] as String?,
      );

  /// The scope name used in an `entitlement_required` body, for example
  /// `nutrition.database`.
  final String code;

  /// Its display name.
  final String name;

  /// What it does.
  final String description;

  /// Whether it can be bought today.
  ///
  /// A [CapabilityAvailability.comingSoon] row is listed and is neither
  /// [selectable] nor [billable] — PF-A2 requires it *visible* and *not
  /// selectable*, and omitting it would satisfy neither half.
  final CapabilityAvailability availability;

  /// Whether a customer can select it today.
  final bool selectable;

  /// Whether using it costs anything.
  final bool billable;

  /// Whether a plan entitlement is required.
  final bool requiresEntitlement;

  /// Whether a data processing agreement must be signed first.
  final bool requiresDpa;

  /// Its cost band.
  final CapabilityCostClass costClass;

  /// Which capability's meter this one's calls land on, where not its own
  /// (PF-E5).
  final String? billedAs;

  @override
  String toString() => 'Capability($code, ${availability.wireName})';
}

/// `GET /v1/capabilities` (PF-A2).
final class CapabilityCatalogue {
  /// Creates a catalogue.
  const CapabilityCatalogue({
    required this.environment,
    required this.capabilities,
  });

  /// Reads a `/v1/capabilities` body.
  factory CapabilityCatalogue.fromJson(Map<String, Object?> json) =>
      CapabilityCatalogue(
        environment:
            CatalogueEnvironment.fromWireName(json['environment'] as String?),
        capabilities: switch (json['capabilities']) {
          final List<Object?> list => List.unmodifiable(
              list.map((c) => Capability.fromJson(c! as Map<String, Object?>)),
            ),
          _ => const <Capability>[],
        },
      );

  /// Which environment the credential belongs to.
  ///
  /// PF-K5: a test credential is served by the same code path and marked here.
  final CatalogueEnvironment environment;

  /// Every capability, "coming soon" ones included.
  final List<Capability> capabilities;

  /// The row with [code], or `null`.
  Capability? operator [](String code) {
    for (final capability in capabilities) {
      if (capability.code == code) return capability;
    }
    return null;
  }
}

/// One feature, as the calling app has it.
final class Feature {
  /// Creates a feature.
  const Feature({
    required this.code,
    required this.name,
    required this.enabled,
    this.reason,
    this.reasonName,
  });

  /// Reads one row of a `/v1/features` body.
  ///
  /// A row is on only when the server says so and gives no reason, so a
  /// feature this build cannot read is off, never on.
  factory Feature.fromJson(Map<String, Object?> json) {
    final reasonName = json['reason'] as String?;
    final enabled = json['enabled'] == true && reasonName == null;
    return Feature(
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      enabled: enabled,
      reason: enabled ? null : FeatureOffReason.fromWireName(reasonName),
      reasonName: reasonName,
    );
  }

  /// The capability code, such as `nutrition.search` or `ai.label`.
  final String code;

  /// The feature's name.
  final String name;

  /// True when a call to the feature is let through for this app.
  final bool enabled;

  /// Null when [enabled], otherwise why the feature is off.
  final FeatureOffReason? reason;

  /// The reason as the server spelt it, for one this build does not know.
  final String? reasonName;

  @override
  String toString() =>
      'Feature($code, ${enabled ? 'on' : 'off: ${reasonName ?? 'unknown'}'})';
}

/// `GET /v1/features`: every feature TrackCore sells, on or off for the app
/// the key belongs to.
///
/// Read it at start to hide what is off, in place of calling a feature and
/// catching `entitlement_required`.
final class FeatureList {
  /// Creates a list.
  const FeatureList({required this.environment, required this.features});

  /// Reads a `/v1/features` body.
  factory FeatureList.fromJson(Map<String, Object?> json) => FeatureList(
        environment:
            CatalogueEnvironment.fromWireName(json['environment'] as String?),
        features: switch (json['features']) {
          final List<Object?> list => List.unmodifiable(
              list
                  .whereType<Map<String, Object?>>()
                  .map(Feature.fromJson),
            ),
          _ => const <Feature>[],
        },
      );

  /// Which environment the credential belongs to.
  final CatalogueEnvironment environment;

  /// Every feature, in catalogue order.
  final List<Feature> features;

  /// The feature with [code], or null when the list does not carry it.
  Feature? operator [](String code) {
    for (final feature in features) {
      if (feature.code == code) return feature;
    }
    return null;
  }

  /// Whether the feature with [code] is on. One the list does not carry is
  /// off.
  bool isOn(String code) => this[code]?.enabled ?? false;
}

/// `GET /healthz` and `GET /readyz`.
///
/// Liveness only: it touches nothing and proves nothing else. A healthy answer
/// here does not promise a successful food read — the probe deliberately does
/// not call the upstream provider, because a readiness check that depends on a
/// third party takes the service out of rotation during someone else's blip.
final class ProbeOk {
  /// Creates a probe result.
  const ProbeOk({required this.status, required this.version});

  /// Reads a `/healthz` body.
  factory ProbeOk.fromJson(Map<String, Object?> json) => ProbeOk(
        status: json['status'] as String? ?? '',
        version: json['version'] as String? ?? '',
      );

  /// `ok` when the service is up.
  final String status;

  /// The deployed service version.
  final String version;

  /// Whether the service reported itself healthy.
  bool get isOk => status == 'ok';

  @override
  String toString() => 'ProbeOk($status, $version)';
}

/// `GET /v1/foods/barcode/{code}`.
///
/// A miss is this object with [BarcodeStatus.notFound] and a null [food]. It
/// is not an exception. The `invalid_barcode` error row is the exception,
/// and it means the digits never reached a provider.
final class BarcodeLookup {
  /// Creates a lookup result.
  const BarcodeLookup({
    required this.barcode,
    required this.barcodeFormat,
    required this.status,
    required this.food,
    required this.resolvedBy,
    this.suggestionUrl,
  });

  /// Reads a `/v1/foods/barcode/{code}` body.
  factory BarcodeLookup.fromJson(Map<String, Object?> json) {
    final food = json['food'];
    return BarcodeLookup(
      barcode: json['barcode'] as String? ?? '',
      barcodeFormat: BarcodeFormat.fromWireName(json['barcode_format'] as String?),
      status: BarcodeStatus.fromWireName(json['status'] as String?),
      food: food is Map<String, Object?> ? Food.fromJson(food) : null,
      resolvedBy: json['resolved_by'] as String?,
      suggestionUrl: json['suggestion_url'] as String?,
    );
  }

  /// The digits the caller sent. A UPC-E is echoed as submitted.
  final String barcode;

  /// The symbology those digits were accepted as.
  final BarcodeFormat barcodeFormat;

  /// Whether a food was resolved.
  final BarcodeStatus status;

  /// The resolved food, `food_type: scan_food`. Null on a miss.
  final Food? food;

  /// `fatsecret` or `open_food_facts`. Null on a miss.
  final String? resolvedBy;

  /// Present on a miss: where a customer can submit the unresolved code.
  final String? suggestionUrl;

  /// Whether the lookup resolved a food.
  bool get isFound => status == BarcodeStatus.found;
}

int? _int(Object? value) => switch (value) {
      final TcDecimal d => d.toBigIntExact()?.toInt(),
      final int i => i,
      _ => null,
    };
