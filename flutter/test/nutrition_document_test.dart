/// DM-N9 / DM-N10 — the bug this SDK exists to make impossible.
///
/// `grounds` lost **12 of 19 nutrients** when it changed a portion, because it
/// scaled a hand-written subset of fields. The guards against that are
/// structural rather than procedural, so these tests check the structure:
///
/// 1. a nutrition document moves **whole** or not at all — every nutrient
///    present before an operation is present after it, with the same value;
/// 2. there is **no** way to transform one field at a time, because the public
///    surface offers no arithmetic and no per-field write.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  final food = Food.fromJson(Fixtures.object(Fixtures.foodDetail));

  group('a nutrition document moves whole', () {
    test('every nutrient present before is present after (DM-N9/N10)', () {
      for (final serving in food.servings) {
        final before = serving.nutrition;
        expect(before.length, greaterThan(0));

        // The only transformation the SDK performs on a nutrition document:
        // serialise it and read it back. If a nutrient can be lost anywhere, it
        // is lost here.
        final after = NutritionDocument.fromJson(
          TcJson.decodeObject(before.toJsonString()),
        );

        expect(after.codes.toList(), before.codes.toList(),
            reason: 'the nutrient set changed on ${serving.servingId}');
        expect(after.length, before.length);

        for (final code in before.codes) {
          expect(after.contains(code), isTrue,
              reason: '$code was dropped from ${serving.servingId}');
          final b = before[code];
          final a = after[code];
          if (b == null) {
            expect(a, isNull, reason: '$code turned from null into a value');
            continue;
          }
          expect(a, isNotNull, reason: '$code turned from a value into null');
          expect(a!.value.hasSameLiteral(b.value), isTrue,
              reason: '$code changed from ${b.value} to ${a.value}');
          expect(a.unit, b.unit);
          expect(a.basis, b.basis);
        }
      }
    });

    test('the captured food really does carry 17 nutrients per serving', () {
      // A guard on the guard: if the fixture ever shrinks to three nutrients,
      // the test above would still pass and would prove nothing.
      for (final serving in food.servings) {
        expect(serving.nutrition.length, 17,
            reason: 'nutrient count changed on ${serving.servingId}');
      }
      expect(food.servings.length, 5);
    });

    test('catalogue order is preserved, which is what the ETag depends on', () {
      final serving = food.servings.first;
      final raw = TcJson.decodeObject(Fixtures.text(Fixtures.foodDetail));
      final rawServings = raw['servings']! as List<Object?>;
      final rawNutrition =
          (rawServings.first! as Map<String, Object?>)['nutrition']!
              as Map<String, Object?>;

      expect(serving.nutrition.codes.toList(), rawNutrition.keys.toList());
    });

    test('three states stay distinct: absent, null, zero', () {
      final serving = food.servingById('fs:35718:32915')!;

      // In the spec's catalogue, absent from this food's document (DM-N8).
      expect(serving.nutrition.contains('magnesium'), isFalse);
      expect(serving.nutrition['magnesium'], isNull);

      // Modelled, provider gave nothing (DM-N2).
      expect(serving.nutrition.contains('vitamin_d'), isTrue);
      expect(serving.nutrition['vitamin_d'], isNull);

      // Modelled, provider said zero.
      expect(serving.nutrition.contains('cholesterol'), isTrue);
      expect(serving.nutrition['cholesterol']!.value.isZero, isTrue);

      expect(serving.nutrition.presentCodes, isNot(contains('vitamin_d')));
      expect(serving.nutrition.presentCodes, contains('cholesterol'));
    });
  });

  group('there is no way to scale anything', () {
    test('the public surface declares no arithmetic and no scaling', () {
      // A source-level assertion, because this is a property of the API shape
      // and not of any one call. If somebody adds `operator *` to TcDecimal or
      // a `scale` method to the foods API, this fails and they have to come
      // and read DM-N9/N10 before they can make it pass.
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.trimLeft().startsWith('//') ||
              line.trimLeft().startsWith('///')) {
            continue;
          }
          final declaresOperator = RegExp(
            r'\boperator\s*(\+|-|\*|/|~/|%)\s*\(',
          ).hasMatch(line);
          final declaresScaling = RegExp(
            r'\b(TcDecimal|NutritionDocument|Serving|Food)\s+'
            r'(scale|scaled|multiply|times|per100g|divide)\w*\s*\(',
          ).hasMatch(line);
          if (declaresOperator || declaresScaling) {
            offenders.add('${entity.path}:${i + 1}: ${line.trim()}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'Client-side nutrition arithmetic is forbidden by SDK-C2, '
            'DM-N9 and DM-N10. `grounds` lost 12 of 19 nutrients doing '
            'exactly this. Change the portion by selecting another '
            'Serving, or add a server endpoint.',
      );
    });

    test('changing the portion means choosing another serving', () {
      final hundredGrams = food.servings.firstWhere((s) => s.isMetricDefault);
      final medium = food.servingById('fs:35718:32915')!;

      // Different portions, each with its own complete, server-computed
      // nutrition. Nothing was multiplied on the way here.
      expect(hundredGrams.metricAmount.toString(), '100.000');
      expect(medium.metricAmount.toString(), '138.000');
      expect(hundredGrams.nutrition['energy']!.value.toString(), '52');
      expect(medium.nutrition['energy']!.value.toString(), '72');
      expect(hundredGrams.nutrition.length, medium.nutrition.length);
    });

    test('a serving is found by id, never by matching its description (DM-S3)',
        () {
      expect(food.servingById('fs:35718:32915'), isNotNull);
      expect(food.servingById('1 medium (2-3/4" dia)'), isNull);
      expect(food.defaultServing!.servingId, food.defaultServingId);
    });
  });

  group('food metadata', () {
    test('reads the shape the service actually returns', () {
      expect(food.foodId, Fixtures.appleFoodId);
      expect(food.name, 'Apples');
      expect(food.brand, isNull, reason: 'null, never an empty string');
      expect(food.foodType, FoodType.searchFood);
      expect(food.dataQuality, FoodDataQuality.ok);
      expect(food.isLoggable, isTrue);
      expect(food.provenance.source, ProvenanceSource.fatsecret);
      expect(food.provenance.upstreamId, '35718');
      expect(food.provenance.confidence, isNull,
          reason: 'DM-P4: absent on a deterministic read, never 0');
      expect(food.etag, startsWith('W/"'));
      expect(food.toleranceVersion, 'v1');
    });

    test('energy reconciliation keeps its decimals exact', () {
      final reconciliation = food.energyReconciliation!;
      expect(reconciliation.providerValue.toString(), '52');
      expect(reconciliation.computedValue.toString(), '57.81');
      expect(reconciliation.variancePct.toString(), '11.17');
      expect(reconciliation.flagged, isFalse);
      expect(reconciliation.energySource, EnergySource.provider);
      expect(reconciliation.reason, ReconciliationReason.compared);
      expect(reconciliation.basis, ReconciliationBasis.per100g);
      expect(reconciliation.basisServingId, 'fs:35718:58449');
    });

    test('an unusable food is returned but not loggable (DM-S10 / P-031)', () {
      const unusable = Food(
        foodId: 'tc_food_X',
        foodType: FoodType.searchFood,
        name: 'Mystery',
        servings: [],
        dataQuality: FoodDataQuality.unusable,
        provenance: Provenance(
          source: ProvenanceSource.unknown,
          upstreamId: '1',
          snapshotAt: '',
        ),
        updatedAt: '',
      );
      expect(unusable.isLoggable, isFalse);
      expect(unusable.defaultServing, isNull);
    });
  });
}
