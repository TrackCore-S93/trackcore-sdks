/// The decimal decision, proved against a real response.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:trackcore/trackcore.dart';

import 'support/fixtures.dart';

void main() {
  group('TcDecimal parsing', () {
    test('keeps the literal the server sent, trailing zeros included', () {
      expect(TcDecimal.parse('138.000').toString(), '138.000');
      expect(TcDecimal.parse('0.039').toString(), '0.039');
      expect(TcDecimal.parse('19.06').toString(), '19.06');
      expect(TcDecimal.parse('138.0000000000000000').toString(),
          '138.0000000000000000');
      expect(TcDecimal.parse('72').toString(), '72');
      expect(TcDecimal.parse('0').toString(), '0');
      expect(TcDecimal.parse('-0.5').toString(), '-0.5');
    });

    test('is exact where double is not', () {
      // 0.1 + 0.2 != 0.3 in IEEE-754; these are the same digits as integers.
      final a = TcDecimal.parse('0.1');
      final b = TcDecimal.parse('0.2');
      expect(a.unscaled, BigInt.one);
      expect(a.scale, 1);
      expect(b.unscaled, BigInt.two);

      final saturatedFat = TcDecimal.parse('0.039');
      expect(saturatedFat.unscaled, BigInt.from(39));
      expect(saturatedFat.scale, 3);
      // The double is NOT 0.039.
      expect(saturatedFat.toDoubleLossy().toString(), '0.039');
      expect(saturatedFat.toDoubleLossy() == 0.039, isTrue);
      expect((saturatedFat.toDoubleLossy() * 3).toString(),
          isNot('0.117')); // 0.11699999999999999
    });

    test('equality is by value, hasSameLiteral is by digits', () {
      final padded = TcDecimal.parse('138.000');
      final bare = TcDecimal.parse('138');
      expect(padded, bare);
      expect(padded.hashCode, bare.hashCode);
      expect(padded.hasSameLiteral(bare), isFalse);
      expect(padded.toPlainString(), '138');
      expect(padded.toString(), '138.000');
    });

    test('orders without going through a double', () {
      final values = [
        TcDecimal.parse('0.039'),
        TcDecimal.parse('19.06'),
        TcDecimal.parse('0.0390'),
        TcDecimal.parse('-1'),
        TcDecimal.parse('138.000'),
      ]..sort();
      expect(values.map((v) => v.toString()).toList(),
          ['-1', '0.039', '0.0390', '19.06', '138.000']);
    });

    test('handles exponents', () {
      expect(TcDecimal.parse('1e3').toPlainString(), '1000');
      expect(TcDecimal.parse('1.5e2').toPlainString(), '150');
      expect(TcDecimal.parse('1.5E-2').toPlainString(), '0.015');
      expect(TcDecimal.parse('1e3'), TcDecimal.fromInt(1000));
    });

    test('refuses what is not a JSON number', () {
      for (final bad in [
        '',
        '  ',
        '01', // JSON forbids a leading zero
        '1.', // JSON requires a digit after the point
        '.5',
        '+1',
        'NaN',
        'Infinity',
        '1e', // truncated exponent
        '1,5',
        '0x10',
        '1 2',
      ]) {
        expect(TcDecimal.tryParse(bad), isNull, reason: 'accepted "$bad"');
        expect(() => TcDecimal.parse(bad), throwsA(isA<TcJsonException>()));
      }
    });

    test('refuses an absurd scale rather than rendering it', () {
      // `1e2000000000` is a valid JSON number whose plain form is 2 GB of text.
      expect(TcDecimal.tryParse('1e2000000000'), isNull);
      expect(TcDecimal.tryParse('1e-2000000000'), isNull);
    });

    test('toBigIntExact refuses to round', () {
      expect(TcDecimal.parse('138.000').toBigIntExact(), BigInt.from(138));
      expect(TcDecimal.parse('19.06').toBigIntExact(), isNull);
      expect(TcDecimal.parse('138.000').isInteger, isTrue);
      expect(TcDecimal.parse('19.06').isInteger, isFalse);
    });

    test('fromUnscaled renders the scale it was given', () {
      expect(
        TcDecimal.fromUnscaled(BigInt.from(138000), 3).toString(),
        '138.000',
      );
      expect(TcDecimal.fromUnscaled(BigInt.from(39), 3).toString(), '0.039');
      expect(TcDecimal.fromUnscaled(BigInt.from(-39), 3).toString(), '-0.039');
    });
  });

  group('the real response', () {
    test('every decimal token in food_detail.json survives a round trip', () {
      final raw = Fixtures.text(Fixtures.foodDetail);
      final decoded = TcJson.decode(raw);
      final reencoded = TcJson.encode(decoded);

      // Byte for byte. The server emits compact JSON with no spaces, which is
      // what TcJson.encode writes, so this is a true identity check.
      expect(reencoded, raw.trim());
    });

    test('the specific tokens the brief names are intact', () {
      final food = Food.fromJson(Fixtures.object(Fixtures.foodDetail));
      final medium = food.servingById('fs:35718:32915')!;

      expect(medium.metricAmount.toString(), '138.000');
      expect(medium.gramWeightPerHouseholdUnit.toString(),
          '138.0000000000000000');
      expect(medium.nutrition['saturated_fat']!.value.toString(), '0.039');
      expect(medium.nutrition['carbohydrate']!.value.toString(), '19.06');
      expect(medium.nutrition['energy']!.value.toString(), '72');
    });

    test('dart:convert loses exactly those tokens — this is the control', () {
      final loose = jsonDecode(Fixtures.text(Fixtures.foodDetail))
          as Map<String, Object?>;
      final servings = loose['servings']! as List<Object?>;
      final medium = servings.first! as Map<String, Object?>;

      // jsonDecode produced doubles. The scale is gone.
      expect(medium['metric_amount'], isA<double>());
      expect(medium['metric_amount'].toString(), '138.0'); // was "138.000"
      expect(medium['gram_weight_per_household_unit'].toString(), '138.0');

      final nutrition = medium['nutrition']! as Map<String, Object?>;
      final saturated = nutrition['saturated_fat']! as Map<String, Object?>;
      expect(saturated['value'], isA<double>());

      // And it is not the number the server sent: the nearest double to 0.039
      // is 0.039000000000000000832667268468867405317723751068115234375.
      final asDouble = saturated['value']! as double;
      expect(asDouble.toStringAsPrecision(20),
          isNot(startsWith('0.03900000000000000000')));

      // Re-encoding through dart:convert does not give the original bytes back.
      expect(jsonEncode(loose), isNot(Fixtures.text(Fixtures.foodDetail).trim()));
    });

    test('a null nutrient stays null and never becomes zero (DM-N2)', () {
      final food = Food.fromJson(Fixtures.object(Fixtures.foodDetail));
      final medium = food.servingById('fs:35718:32915')!;

      expect(medium.nutrition.contains('vitamin_d'), isTrue,
          reason: 'vitamin_d is modelled on this food');
      expect(medium.nutrition['vitamin_d'], isNull,
          reason: 'the provider gave no value for it');
      expect(medium.nutrition['cholesterol']!.value.isZero, isTrue,
          reason: 'cholesterol IS zero, which is a different fact');
      expect(medium.nutrition['cholesterol']!.value.toString(), '0');
    });
  });

  group('TcJson', () {
    test('refuses a double on the way out', () {
      expect(
        () => TcJson.encode(<String, Object?>{'calories': 72.0}),
        throwsA(isA<TcJsonException>()),
      );
    });

    test('reads strings, escapes and nesting the way jsonDecode does', () {
      const source = r'{"a":"x\"y\\z\né","b":[1,{"c":null}],"d":true}';
      final mine = TcJson.decode(source);
      final theirs = jsonDecode(source);
      expect(TcJson.encode(mine), jsonEncode(theirs));
    });

    test('preserves object key order', () {
      final decoded =
          TcJson.decodeObject('{"z":1,"a":2,"m":3}');
      expect(decoded.keys.toList(), ['z', 'a', 'm']);
    });

    test('rejects malformed documents', () {
      for (final bad in [
        '{',
        '{"a":}',
        '[1,]',
        '{"a":1}trailing',
        '"unterminated',
        '{"a" 1}',
        "{'a':1}",
      ]) {
        expect(() => TcJson.decode(bad), throwsA(isA<TcJsonException>()),
            reason: 'accepted "$bad"');
      }
    });

    test('bounds nesting rather than overflowing the stack', () {
      final deep = '${'[' * 2000}1${']' * 2000}';
      expect(() => TcJson.decode(deep), throwsA(isA<TcJsonException>()));
    });
  });

  group('why the parser is the mechanism, not the number type', () {
    test('jsonDecode destroys the lexeme before any decimal type can see it',
        () {
      // This is the reason TcJson exists rather than a wrapper over
      // dart:convert. `jsonDecode` returns `num`; by the time a reviver, a
      // model or a decimal library is handed the value, the original text is
      // gone and no amount of wrapping afterwards can recover it. The same
      // property sank the JS SDK's first approach with `JSON.parse`.
      const source = '{"v":138.000}';

      final viaDartConvert = jsonDecode(source) as Map<String, Object?>;
      expect(viaDartConvert['v'], isA<double>());
      // Wrapping the double now is already too late: the scale is unrecoverable.
      expect(TcDecimal.parse(viaDartConvert['v'].toString()).toString(), '138.0');

      // The SDK reads the token out of the source text instead.
      final viaTcJson = TcJson.decodeObject(source);
      expect(viaTcJson['v'], isA<TcDecimal>());
      expect(viaTcJson['v'].toString(), '138.000');
    });

    test('nothing in lib/ decodes a response with dart:convert', () {
      // A structural guard, not a style note. One `jsonDecode` on the decode
      // path would silently undo the whole numeric contract, and no assertion
      // on a model would catch it unless that assertion compared raw text.
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          final trimmed = line.trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          if (RegExp(r'\b(jsonDecode|json\.decode)\s*\(').hasMatch(line)) {
            offenders.add('${entity.path}:${i + 1}: ${line.trim()}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'dart:convert maps every JSON number onto a double. '
            'Decode responses with TcJson (DM-N1).',
      );
    });

    test('two clients totalling a day in different orders would disagree', () {
      // Real carbohydrate figures from the five servings of the captured food.
      // Nothing here is contrived: this is one food, read once.
      final food = Food.fromJson(Fixtures.object(Fixtures.foodDetail));
      final carbs = [
        for (final serving in food.servings)
          serving.nutrition['carbohydrate']!.value,
      ];
      expect(carbs.map((c) => c.toString()).toList(),
          ['19.06', '13.81', '14.64', '29.28', '3.92']);

      var forwards = 0.0;
      for (final value in carbs) {
        forwards += value.toDoubleLossy();
      }
      var backwards = 0.0;
      for (final value in carbs.reversed) {
        backwards += value.toDoubleLossy();
      }

      // Addition is not associative in IEEE-754. Two clients that sum the same
      // five numbers in different orders get different totals, and neither can
      // say which is right.
      expect(forwards == backwards, isFalse);
      expect(forwards.toStringAsFixed(18), '80.709999999999993747');
      expect(backwards.toStringAsFixed(18), '80.710000000000007958');

      // The exact sum, done on the integers the decimals carry. This SDK does
      // not offer it as an API — SDK-C2 puts totals on the server — but it is
      // what the data supports, and it is one number rather than two.
      var exact = BigInt.zero;
      for (final value in carbs) {
        expect(value.scale, 2, reason: 'all five are at the same scale here');
        exact += value.unscaled;
      }
      expect(TcDecimal.fromUnscaled(exact, 2).toString(), '80.71');
    });
  });
}
