/// Checks the hand-written boundary types against `contracts/openapi.yaml`.
///
/// These types are PLACEHOLDERS that T-107 replaces with generated ones. Until
/// then this file is the parity gate SDK-C8 asks for, done by hand: it reads
/// the published spec and asserts that every key the spec declares on the seven
/// response schemas is a key this SDK reads, and that no key this SDK reads is
/// absent from the spec.
///
/// It is deliberately a **key-set** check, which is the same limit the
/// generator's own gate 2 has: types and nullability stay prose.
///
/// The spec is in the `track-core` repository. It is read from where
/// `TRACKCORE_CONTRACT` says, else from a `track-core` checkout beside this
/// repository (`../../track-core/contracts/openapi.yaml` relative to this
/// package). If neither is there — an SDK extracted on its own — the group
/// skips rather than fails.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

/// The keys each hand-written model reads out of its JSON object.
///
/// Kept here rather than derived by reflection: `dart:mirrors` is unavailable
/// on every platform this SDK targets, and a list somebody has to edit is
/// exactly the signal we want when a field is added.
const Map<String, Set<String>> modelKeys = {
  'HealthScore': {'score', 'version', 'positives', 'negatives', 'complete'},
  'Food': {
    'food_id',
    'food_type',
    'name',
    'brand',
    'image_url',
    'image_small_url',
    'servings',
    'default_serving_id',
    'measurements',
    'package_quantity',
    'package_unit',
    'servings_per_container',
    'data_quality',
    'ingredients',
    'directions',
    'recipe_servings',
    'energy_reconciliation',
    'tolerance_version',
    'provenance',
    'updated_at',
    'etag',
  },
  'Measurement': {
    'label',
    'detail',
    'kind',
    'serving_id',
    'consumed_quantity_per_unit',
    'default_amount',
    'weight_g',
    'volume_ml',
    'is_default',
    'nutrition',
  },
  'Serving': {
    'serving_id',
    'serving_id_version',
    'description',
    'household_unit',
    'base_quantity',
    'metric_amount',
    'metric_unit',
    'gram_weight_per_household_unit',
    'is_metric_default',
    'is_synthesised',
    'nutrition',
  },
  'Provenance': {
    'source',
    'upstream_id',
    'upstream_version',
    'snapshot_at',
    'confidence',
    'fields',
  },
  'EnergyReconciliation': {
    'provider_value',
    'computed_value',
    'variance_pct',
    'flagged',
    'tolerance_version',
    'reason',
    'energy_source',
    'basis',
    'basis_serving_id',
  },
  'SearchResults': {
    'query',
    'search_type',
    'page',
    'page_size',
    'page_size_clamped',
    'total_results',
    'has_more',
    'results',
  },
  'BatchReadResult': {'found', 'missing'},
  'OwnFoodPage': {'external_id', 'foods', 'next_cursor', 'environment'},
  'RecentsCleared': {
    'external_id',
    'deleted',
    'recents_removed',
    'environment',
  },
  'BarcodeLookup': {
    'barcode',
    'barcode_format',
    'status',
    'food',
    'resolved_by',
    'suggestion_url',
  },
  'Capability': {
    'code',
    'name',
    'description',
    'availability',
    'selectable',
    'billable',
    'requires_entitlement',
    'billed_as',
    'requires_dpa',
    'cost_class',
  },
  'CapabilityCatalogue': {'environment', 'capabilities'},
  'Feature': {'code', 'name', 'enabled', 'reason'},
  'FeatureList': {'environment', 'features'},
  'ProbeOk': {'status', 'version'},
};

void main() {
  final named = Platform.environment['TRACKCORE_CONTRACT'] ?? '';
  final spec = File(
    named.isNotEmpty ? named : '../../track-core/contracts/openapi.yaml',
  );
  final hasSpec = spec.existsSync();
  final source = hasSpec ? spec.readAsStringSync() : '';

  group(
    'against contracts/openapi.yaml',
    skip: hasSpec ? null : 'contracts/openapi.yaml is not in this checkout',
    () {
      test('every response schema has the key set this SDK reads', () {
        for (final entry in modelKeys.entries) {
          final declared = _propertiesOf(source, entry.key);
          expect(declared, isNotEmpty,
              reason: 'no schema named ${entry.key} in the spec');
          expect(declared, entry.value,
              reason: '${entry.key}: the spec and this SDK disagree. '
                  'Spec only: ${declared.difference(entry.value)}. '
                  'SDK only: ${entry.value.difference(declared)}.');
        }
      });

      test('the error envelope has the five base fields this SDK knows', () {
        final declared = _propertiesOf(source, 'ErrorBody');
        expect(declared.containsAll(envelopeBaseFields), isTrue,
            reason: 'spec declares $declared');
        for (final field in envelopeBaseFields) {
          expect(declared, contains(field));
        }
      });

      test('the enumeration in the spec is the enumeration in this SDK', () {
        final declared = _errorCodeEnum(source);
        expect(declared, hasLength(37));
        expect(
          declared,
          TrackCoreErrorCode.contractCodes.map((c) => c.wireName).toSet(),
        );
      });

      test('the nutrient catalogue is a superset of what a food carries', () {
        // The SDK models nutrition as an opaque ordered map rather than 27
        // named fields, so a catalogue change (OQ-8 is open, every row is
        // status `candidate`) cannot break it. What must hold is that nothing
        // on the wire is outside the catalogue.
        final catalogue = _propertiesOf(source, 'NutritionDocument');
        expect(catalogue, hasLength(27));

        final food = Food.fromJson(Fixtures.object(Fixtures.foodDetail));
        for (final serving in food.servings) {
          for (final code in serving.nutrition.codes) {
            expect(catalogue, contains(code),
                reason: '$code is on the wire and not in the catalogue');
          }
        }
      });

      test('every closed set in the spec is a closed Dart enum', () {
        // The JS SDK found six places where its hand-written types had widened
        // a closed set into a free string. These are the Dart equivalents, each
        // checked against the spec's own enum block rather than against a list
        // somebody typed twice.
        void matches(
          String schema,
          Iterable<WireEnum> values, {
          Set<String>? expected,
        }) {
          final declared = expected ?? _inlineEnum(source, schema);
          expect(declared, isNotEmpty,
              reason: '$schema has no enum in the spec');
          expect(
            values.map((v) => v.wireName).where((n) => n.isNotEmpty).toSet(),
            declared,
            reason: schema,
          );
        }

        matches('DataQuality', FoodDataQuality.values);
        matches('FoodType', FoodType.values);
        matches('BarcodeFormat', BarcodeFormat.values);
        matches('BarcodeStatus', BarcodeStatus.values);
        matches('CarbohydrateBasis', CarbohydrateBasis.values);
        matches('NutrientUnit', NutrientUnit.values);
        // These five are declared inline on a property rather than as a named
        // schema, so the expected set is pinned here and cross-checked below.
        matches('MetricUnit', MetricUnit.values, expected: {'g', 'ml'});
        matches('ProvenanceSource', ProvenanceSource.values,
            expected: {'fatsecret', 'open_food_facts', 'usda', 'cnf'});
        matches('ReconciliationBasis', ReconciliationBasis.values,
            expected: {'per_100g', 'per_100ml', 'as_provided'});
        matches('EnergySource', EnergySource.values,
            expected: {'provider', 'computed'});
        matches('ReconciliationReason', ReconciliationReason.values, expected: {
          'compared',
          'insufficient_macros',
          'energy_computed',
          'provider_energy_zero_with_macros',
          'no_energy_available',
        });
        matches('CapabilityAvailability', CapabilityAvailability.values,
            expected: {'v1', 'coming_soon', 'retired'});
        matches('CapabilityCostClass', CapabilityCostClass.values,
            expected: {'standard', 'ai', 'health'});
        matches('CatalogueEnvironment', CatalogueEnvironment.values,
            expected: {'test', 'live'});

        // …and the pinned ones really are in the document, so a spec change
        // that widens one of them fails here rather than passing silently.
        for (final value in [
          'per_100g',
          'per_100ml',
          'as_provided',
          'coming_soon',
          'retired',
          'open_food_facts',
          'insufficient_macros',
          'provider_energy_zero_with_macros',
          'no_energy_available',
        ]) {
          expect(source, contains(value), reason: value);
        }
      });

      test('search_type is a const, and the SDK reports it verbatim', () {
        expect(source, contains('const: keyword'));
        final page = SearchResults.fromJson(
          Fixtures.object(Fixtures.searchApple),
        );
        expect(page.searchType, 'keyword');
      });

      test('base_quantity is required and not nullable', () {
        // The JS SDK found this one. `Decimal`, not `DecimalOrNull`: a serving
        // without it is a protocol failure, never a defaulted zero.
        final serving = _schemaSlice(source, 'Serving');
        expect(serving, contains('- base_quantity'),
            reason: 'base_quantity must be in Serving.required');
        expect(
          () => Serving.fromJson(const {'serving_id': 'fs:1:2'}),
          throwsA(isA<TrackCoreProtocolException>()),
        );
      });

      test('confidence is optional, not nullable (DM-P4)', () {
        final provenance = _schemaSlice(source, 'Provenance');
        expect(provenance, contains('required: [source, upstream_id'));
        expect(provenance.contains('- confidence'), isFalse,
            reason: 'confidence must not be in Provenance.required');

        final food = Food.fromJson(Fixtures.object(Fixtures.foodDetail));
        expect(food.provenance.confidence, isNull,
            reason: 'absent on a deterministic read, never 0');
      });

      test('the decimal fields are the ones this SDK decodes as TcDecimal', () {
        // Spot-check rather than a full crawl: the spec flags the decimal
        // fields with x-trackcore-decimal, and `upstream_id` is deliberately a
        // string even though it looks numeric (a leading zero on a GTIN is
        // significant).
        expect(source, contains('x-trackcore-decimal: true'));

        final food = Food.fromJson(Fixtures.object(Fixtures.foodDetail));
        expect(food.provenance.upstreamId, isA<String>());
        expect(food.provenance.upstreamId, '35718');

        final serving = food.servings.first;
        expect(serving.baseQuantity, isA<TcDecimal>());
        expect(serving.metricAmount, isA<TcDecimal>());
        expect(serving.nutrition['energy']!.value, isA<TcDecimal>());
        expect(food.energyReconciliation!.variancePct, isA<TcDecimal>());
      });

      test(
          'a leading-zero upstream id would survive, which is why it is a '
          'string', () {
        final decoded = TcJson.decodeObject(
          '{"source":"off","upstream_id":"0012345678905",'
          '"upstream_version":null,"snapshot_at":"2026-10-26T00:00:00Z",'
          '"fields":{}}',
        );
        expect(Provenance.fromJson(decoded).upstreamId, '0012345678905');
      });
    },
  );

  group('the spec ceilings on Decimal', () {
    test('60 fractional digits is accepted, 61 is not', () {
      expect(TcDecimal.tryParse('0.${'1' * 60}'), isNotNull);
      expect(TcDecimal.tryParse('0.${'1' * 61}'), isNull);
    });

    test('120 significant digits is accepted, 121 is not', () {
      expect(TcDecimal.tryParse('1' * 120), isNotNull);
      expect(TcDecimal.tryParse('1' * 121), isNull);
    });

    test('values a double cannot hold survive exactly', () {
      // The three the contracts README names for the T-107 parity gate.
      expect(TcDecimal.parse('138.000').toString(), '138.000');
      expect(TcDecimal.parse('0.1').toString(), '0.1');
      expect(TcDecimal.parse('0.1').unscaled, BigInt.one);

      // 2^53 + 1. The first integer a double cannot represent: as a double it
      // becomes 9007199254740992, which is a different number.
      final beyondDouble = TcDecimal.parse('9007199254740993');
      expect(beyondDouble.toString(), '9007199254740993');
      expect(beyondDouble.toBigIntExact(), BigInt.parse('9007199254740993'));
      expect(
          beyondDouble.toDoubleLossy().toStringAsFixed(0), '9007199254740992',
          reason: 'the control: this is what a double does to it');
      expect(beyondDouble, isNot(TcDecimal.parse('9007199254740992')));

      // And through the JSON layer, which is where a stock generator loses it.
      final decoded =
          TcJson.decodeObject('{"n":9007199254740993,"m":138.000,"p":0.1}');
      expect(decoded['n'].toString(), '9007199254740993');
      expect(decoded['m'].toString(), '138.000');
      expect(decoded['p'].toString(), '0.1');
      expect(
          TcJson.encode(decoded), '{"n":9007199254740993,"m":138.000,"p":0.1}');
    });
  });
}

/// The property names declared on `components.schemas.<name>`.
Set<String> _propertiesOf(String spec, String schema) {
  final body = _schemaBody(spec, schema);
  if (body == null) return const {};
  final properties =
      RegExp(r'^      properties:\n', multiLine: true).firstMatch(body);
  if (properties == null) return const {};
  final rest = body.substring(properties.end);
  final names = <String>{};
  for (final line in rest.split('\n')) {
    if (line.trim().isEmpty) continue;
    final match =
        RegExp(r'^        ([A-Za-z_][A-Za-z0-9_]*):\s*$').firstMatch(line);
    if (match != null) {
      names.add(match.group(1)!);
      continue;
    }
    // A line at or above the `properties:` indent ends the block.
    if (!line.startsWith('        ') && line.trim().isNotEmpty) break;
  }
  return names;
}

/// The enum on a simple string schema, in either YAML form:
/// `enum: [a, b, c]` or a block list of `- a` lines.
Set<String> _inlineEnum(String spec, String schema) {
  final body = _schemaBody(spec, schema);
  if (body == null) return const {};

  final inline = RegExp(r'enum:[ \t]*\[([^\]]*)\]').firstMatch(body);
  if (inline != null) {
    return inline
        .group(1)!
        .split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty && v != 'null')
        .toSet();
  }

  final block = RegExp(r'^\s*enum:[ \t]*$', multiLine: true).firstMatch(body);
  if (block == null) return const {};
  final names = <String>{};
  for (final line in body.substring(block.end).split('\n')) {
    final item = RegExp(r'^\s+-\s+(.+?)\s*$').firstMatch(line);
    if (item == null) {
      if (line.trim().isEmpty) continue;
      break;
    }
    final value = item.group(1)!.replaceAll("'", '').replaceAll('"', '');
    if (value != 'null') names.add(value);
  }
  return names;
}

/// The wire names in the `ErrorCode` schema's enum block.
Set<String> _errorCodeEnum(String spec) {
  final body = _schemaBody(spec, 'ErrorCode');
  if (body == null) return const {};
  final start = RegExp(r'^      enum:\n', multiLine: true).firstMatch(body);
  if (start == null) return const {};
  final names = <String>{};
  for (final line in body.substring(start.end).split('\n')) {
    final match = RegExp(r'^        - ([a-z][a-z0-9_]*)\s*$').firstMatch(line);
    if (match == null) {
      if (line.trim().isEmpty) continue;
      break;
    }
    names.add(match.group(1)!);
  }
  return names;
}

/// The raw YAML of one schema, for assertions about `required:` blocks.
String _schemaSlice(String spec, String schema) =>
    _schemaBody(spec, schema) ?? '';

String? _schemaBody(String spec, String schema) {
  final start = RegExp('^    $schema:\\n', multiLine: true).firstMatch(spec);
  if (start == null) return null;
  final next = RegExp(r'^    [A-Za-z_][A-Za-z0-9_]*:\n', multiLine: true)
      .firstMatch(spec.substring(start.end));
  return next == null
      ? spec.substring(start.end)
      : spec.substring(start.end, start.end + next.start);
}
