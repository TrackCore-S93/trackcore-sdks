/// `Food.measurements`, and the one number an app works out to log from it.
library;

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

Measurement per(String factor) => Measurement(
      label: 'g',
      kind: MeasurementKind.weight,
      servingId: 'fs:1:50321',
      consumedQuantityPerUnit: TcDecimal.parse(factor),
      defaultAmount: TcDecimal.fromInt(100),
      isDefault: true,
      nutrition: NutritionDocument.empty,
    );

String log(String factor, String amount) =>
    per(factor).consumedQuantityFor(TcDecimal.parse(amount)).toString();

void main() {
  group('consumedQuantityFor', () {
    test('is the amount itself where the serving counts in the same unit', () {
      expect(log('1', '150'), '150');
      expect(log('1', '2.5'), '2.5');
      expect(log('1', '2.50'), '2.5');
    });

    test('scales where the serving counts in something else', () {
      // A `100 g` serving with base_quantity 1: a gram is a hundredth of it.
      expect(log('0.01', '150'), '1.5');
      // An `8 fl oz` bottle: one fluid ounce is an eighth of it.
      expect(log('0.125', '12'), '1.5');
      // Ounces, logged against the gram serving.
      expect(log('28.3495', '3'), '85.0485');
    });

    test('is exact where a double is not', () {
      // 0.07 * 100 is 7.000000000000001 as a double.
      expect(log('100', '0.07'), '7');
      expect(log('0.1', '0.3'), '0.03');
    });

    test('rounds half up to the four decimals the diary stores', () {
      // A bowl of 300 g, logged by the gram: 0.00333333 a gram.
      expect(log('0.00333333', '300'), '1');
      expect(log('0.00333333', '150'), '0.5');
      expect(log('0.283495', '1'), '0.2835');
      expect(log('1', '1.00005'), '1.0001');
      expect(log('1', '1.00004'), '1');
    });

    test('refuses an amount the diary would refuse', () {
      for (final bad in ['0', '-1', '0.000']) {
        expect(
          () => per('1').consumedQuantityFor(TcDecimal.parse(bad)),
          throwsArgumentError,
          reason: bad,
        );
      }
      // Less than a ten-thousandth of the serving rounds to nothing.
      expect(
        () => per('0.01').consumedQuantityFor(TcDecimal.parse('0.001')),
        throwsArgumentError,
      );
    });
  });

  group('Food.measurements', () {
    Map<String, Object?> food(Object? measurements) => {
          'food_id': '01a163d2-b574-7abd-8f84-42fc499ffac3',
          'food_type': 'search_food',
          'name': 'Chicken Breast',
          'servings': const <Object?>[],
          'data_quality': 'ok',
          'updated_at': '2026-11-23T00:00:00Z',
          if (measurements != null) 'measurements': measurements,
        };

    test('reads each entry, numbers as written', () {
      final read = Food.fromJson(food([
        {
          'label': 'g',
          'detail': null,
          'kind': 'weight',
          'serving_id': 'fs:1:50321',
          'consumed_quantity_per_unit': TcDecimal.parse('1'),
          'default_amount': TcDecimal.parse('100'),
          'weight_g': TcDecimal.parse('1'),
          'volume_ml': null,
          'is_default': true,
          'nutrition': {
            'energy': {'value': TcDecimal.parse('1.95'), 'unit': 'kcal'},
          },
        },
        {
          'label': 'small',
          'detail': 'yield after cooking, bone removed',
          'kind': 'portion',
          'serving_id': 'fs:1:5034',
          'consumed_quantity_per_unit': TcDecimal.parse('1'),
          'default_amount': TcDecimal.parse('1'),
          'weight_g': TcDecimal.parse('168'),
          'volume_ml': null,
          'is_default': false,
          'nutrition': const <String, Object?>{},
        },
      ]));

      expect(read.measurements, hasLength(2));
      final grams = read.measurements.first;
      expect(grams.label, 'g');
      expect(grams.kind, MeasurementKind.weight);
      expect(grams.isDefault, isTrue);
      expect(grams.detail, isNull);
      expect(grams.volumeMl, isNull);
      expect(grams.weightG.toString(), '1');
      expect(grams.defaultAmount.toString(), '100');
      expect(grams.nutrition['energy']?.value.toString(), '1.95');

      final small = read.measurements.last;
      expect(small.kind, MeasurementKind.portion);
      expect(small.detail, 'yield after cooking, bone removed');
      expect(small.weightG.toString(), '168');
    });

    test('is empty on a food snapshot stored before the field existed', () {
      expect(Food.fromJson(food(null)).measurements, isEmpty);
    });

    test('a kind this build does not know reads as unknown', () {
      final read = Food.fromJson(food([
        {
          'label': 'handful',
          'kind': 'gesture',
          'serving_id': 'fs:1:9',
          'consumed_quantity_per_unit': TcDecimal.parse('1'),
        },
      ]));
      expect(read.measurements.single.kind, MeasurementKind.unknown);
      expect(read.measurements.single.defaultAmount.toString(), '1');
    });

    test('refuses an entry with no quantity factor rather than assuming 1', () {
      expect(
        () => Food.fromJson(food([
          {'label': 'g', 'kind': 'weight', 'serving_id': 'fs:1:1'},
        ])),
        throwsA(isA<TrackCoreProtocolException>()),
      );
    });
  });
  group('Food package size', () {
    Map<String, Object?> food(Map<String, Object?> extra) => {
          'food_id': '01a163d2-b574-7abd-8f84-42fc499ffac3',
          'food_type': 'scan_food',
          'name': 'Instant Noodles',
          'servings': const <Object?>[],
          'data_quality': 'ok',
          'updated_at': '2026-11-25T00:00:00Z',
          'measurements': [
            {
              'label': 'g',
              'detail': null,
              'kind': 'weight',
              'serving_id': 'off:1',
              'consumed_quantity_per_unit': TcDecimal.parse('0.01923077'),
              'default_amount': TcDecimal.parse('100'),
              'weight_g': TcDecimal.parse('1'),
              'volume_ml': null,
              'is_default': true,
              'nutrition': const <String, Object?>{},
            },
          ],
          ...extra,
        };

    test('reads the package size, numbers as written', () {
      final read = Food.fromJson(food({
        'package_quantity': TcDecimal.parse('155'),
        'package_unit': 'g',
        'servings_per_container': TcDecimal.parse('2.9808'),
      }));
      expect(read.packageQuantity.toString(), '155');
      expect(read.packageUnit, 'g');
      expect(read.servingsPerContainer.toString(), '2.9808');
    });

    test('the whole package is logged with the unit it is stated in', () {
      final read = Food.fromJson(food({
        'package_quantity': TcDecimal.parse('155'),
        'package_unit': 'g',
        'servings_per_container': TcDecimal.parse('2.9808'),
      }));
      final unit =
          read.measurements.firstWhere((m) => m.label == read.packageUnit);
      expect(unit.consumedQuantityFor(read.packageQuantity!).toString(),
          '2.9808');
    });

    test('a food whose source prints no size has none', () {
      final stated = Food.fromJson(food({
        'package_quantity': null,
        'package_unit': null,
        'servings_per_container': null,
      }));
      expect(stated.packageQuantity, isNull);
      expect(stated.packageUnit, isNull);
      expect(stated.servingsPerContainer, isNull);
    });

    test('a snapshot stored before the fields existed has none', () {
      final old = Food.fromJson(food(const {}));
      expect(old.packageQuantity, isNull);
      expect(old.packageUnit, isNull);
      expect(old.servingsPerContainer, isNull);
    });
  });
}
