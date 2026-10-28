// ╔══════════════════════════════════════════════════════════════════════════╗
// ║  PLACEHOLDER — T-107 REPLACES THIS FILE                                  ║
// ║                                                                          ║
// ║  Hand-written against captured live responses on 2026-10-26, because the ║
// ║  OpenAPI 3.1 spec in contracts/ was being written at the same time.      ║
// ║  T-107 generates the real models from that spec with a CI parity gate    ║
// ║  (SDK-C8). Replace the TYPES; keep the two design rules below, which are ║
// ║  acceptance criteria and not conveniences.                               ║
// ╚══════════════════════════════════════════════════════════════════════════╝

/// The canonical nutrition document, and the rule that it moves whole.
library;

import '../json/tc_decimal.dart';
import '../json/tc_json.dart';
import 'enums.dart';

/// One nutrient's value, with the unit it is expressed in.
///
/// The unit is a property of the nutrient, not of the value (DM-N3 / P-022): a
/// food never carries protein in grams in one serving and milligrams in
/// another. It is repeated on every value because the wire format repeats it.
final class NutrientValue {
  /// Creates a nutrient value.
  const NutrientValue({
    required this.value,
    required this.unit,
    required this.rawUnit,
    this.basis,
  });

  /// Reads one `{"value": …, "unit": …}` object.
  factory NutrientValue.fromJson(Map<String, Object?> json) {
    final raw = json['value'];
    if (raw is! TcDecimal) {
      throw ArgumentError.value(
        raw.runtimeType,
        'value',
        'a nutrient value must be a JSON number decoded as TcDecimal (DM-N1)',
      );
    }
    return NutrientValue(
      value: raw,
      unit: NutrientUnit.fromWireName(json['unit'] as String?),
      rawUnit: json['unit'] as String? ?? '',
      basis: json['basis'] == null
          ? null
          : CarbohydrateBasis.fromWireName(json['basis'] as String?),
    );
  }

  /// The amount, exactly as the server sent it. Never a `double`.
  final TcDecimal value;

  /// The unit this nutrient is expressed in (DM-N3 / P-022).
  ///
  /// [NutrientUnit.unknown] where the API named a unit this build does not
  /// know — the spec reserves a kilojoule sibling and OQ-8 is open. Read
  /// [rawUnit] to display it anyway.
  final NutrientUnit unit;

  /// The unit exactly as the wire spelled it.
  ///
  /// Always safe to display, including when [unit] is [NutrientUnit.unknown].
  final String rawUnit;

  /// For `carbohydrate` only: `total` or `net` (DM-N4 / P-017).
  ///
  /// `null` on every other nutrient. TrackCore never derives one basis from the
  /// other, because fibre is frequently null and subtracting a null
  /// manufactures a number.
  final CarbohydrateBasis? basis;

  @override
  String toString() {
    final suffix = basis == null ? '' : ' (${basis!.wireName})';
    return '$value $rawUnit$suffix';
  }
}

/// A whole nutrition document, carried as one value.
///
/// ## The reason this is a map and not a class with 19 named fields
///
/// The customer's `grounds` app lost **12 of 19 nutrients** when it scaled a
/// portion, because the scaling code enumerated the fields it knew about and
/// the data had more. A model with named fields reproduces that failure the
/// first time a nutrient is added to the catalogue: the new one silently is not
/// in anybody's copy loop.
///
/// Here the document is opaque and ordered. There is no per-field getter to
/// forget, no constructor to update, and **no way to build a modified copy** —
/// so there is no field-by-field anything. OQ-8 is still open on what the
/// canonical nutrient set is (T-128); adding a nutrient to it changes no line
/// of this file and no line of a customer's.
///
/// ## Three states, all distinct
///
/// ```
/// !contains('vitamin_d')              not modelled at all        DM-N8
/// contains('vitamin_d') && null       modelled; provider gave    DM-N2
///                                     us nothing
/// contains('vitamin_d') && value      the provider reported it
/// ```
///
/// Use [contains] to tell the first apart from the second. A null nutrient is
/// never `0` (SDK-C1): a food with no recorded vitamin D is not a food with no
/// vitamin D.
final class NutritionDocument {
  const NutritionDocument._(this._byCode);

  /// Reads a `nutrition` object, preserving the server's catalogue order.
  factory NutritionDocument.fromJson(Map<String, Object?> json) {
    final values = <String, NutrientValue?>{};
    for (final entry in json.entries) {
      final raw = entry.value;
      values[entry.key] = raw == null
          ? null
          : NutrientValue.fromJson(raw as Map<String, Object?>);
    }
    return NutritionDocument._(Map.unmodifiable(values));
  }

  /// An empty document. Not the same as a document of nulls.
  static const NutritionDocument empty =
      NutritionDocument._(<String, NutrientValue?>{});

  final Map<String, NutrientValue?> _byCode;

  /// Every nutrient code this document models, in the server's order.
  ///
  /// Order is catalogue order and is deterministic — it is what makes the
  /// content-derived ETag reliable, so preserve it if you re-serialise.
  Iterable<String> get codes => _byCode.keys;

  /// How many nutrients are modelled, nulls included.
  int get length => _byCode.length;

  /// Whether [code] is modelled at all (DM-N8).
  ///
  /// This is the discriminator between "we do not model it" and "we model it
  /// and the provider gave us nothing" — [operator []] returns `null` for both.
  bool contains(String code) => _byCode.containsKey(code);

  /// The value for [code], or `null` if it is unmodelled or absent.
  NutrientValue? operator [](String code) => _byCode[code];

  /// Every modelled nutrient, in order, nulls included.
  Iterable<MapEntry<String, NutrientValue?>> get entries => _byCode.entries;

  /// The codes whose values the provider did supply.
  Iterable<String> get presentCodes =>
      _byCode.entries.where((e) => e.value != null).map((e) => e.key);

  /// Re-serialises this document exactly as it arrived.
  ///
  /// Round-trips byte for byte: the order is preserved, nulls stay null, and
  /// every number is written as the literal the server sent (`138.000` stays
  /// `138.000`). `test/nutrition_document_test.dart` asserts it over a real
  /// captured response.
  Map<String, Object?> toJson() => <String, Object?>{
        for (final entry in _byCode.entries)
          entry.key: entry.value == null
              ? null
              : <String, Object?>{
                  'value': entry.value!.value,
                  'unit': entry.value!.rawUnit,
                  if (entry.value!.basis != null)
                    'basis': entry.value!.basis!.wireName,
                },
      };

  /// This document as a JSON string, numbers unquoted and exact.
  String toJsonString() => TcJson.encode(toJson());

  @override
  String toString() => 'NutritionDocument($length nutrients)';
}
