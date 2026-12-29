// ╔══════════════════════════════════════════════════════════════════════════╗
// ║  PLACEHOLDER — T-107 REPLACES THIS FILE                                  ║
// ║                                                                          ║
// ║  Hand-written on 2026-10-26 against responses captured from the running  ║
// ║  service, then reconciled on 2026-10-27 against contracts/openapi.yaml.  ║
// ║  `test/spec_conformance_test.dart` holds the two together until T-107    ║
// ║  generates these from the spec (SDK-C8).                                 ║
// ║                                                                          ║
// ║  Type and field names match the spec's schema names and the JS SDK's     ║
// ║  (SDK-C9), so generated models drop straight in.                         ║
// ╚══════════════════════════════════════════════════════════════════════════╝

/// Foods, servings and the metadata that travels with them.
library;

import '../errors/exceptions.dart';
import '../json/tc_decimal.dart';
import 'enums.dart';
import 'nutrition.dart';

/// Where a food came from and when (DM-P*).
final class Provenance {
  /// Creates a provenance record.
  const Provenance({
    required this.source,
    required this.upstreamId,
    required this.snapshotAt,
    this.upstreamVersion,
    this.confidence,
    this.fields = const {},
  });

  /// Reads a `provenance` object.
  factory Provenance.fromJson(Map<String, Object?> json) => Provenance(
        source: ProvenanceSource.fromWireName(json['source'] as String?),
        upstreamId: json['upstream_id'] as String? ?? '',
        snapshotAt: json['snapshot_at'] as String? ?? '',
        upstreamVersion: json['upstream_version'] as String?,
        confidence: json['confidence'] as TcDecimal?,
        fields: _readFields(json['fields']),
      );

  /// Which provider this food came from.
  final ProvenanceSource source;

  /// The provider's own id for this food.
  ///
  /// **A `String`, deliberately, even when it looks like a number** (`"35718"`).
  /// The spec names this the one documented exception to "numeric-looking
  /// values are JSON numbers": it is an identifier, and rendering it as a
  /// number would drop the leading zero from a GTIN and change which product it
  /// names. It is published on purpose, so a caller can correlate without
  /// decoding the TrackCore id.
  final String upstreamId;

  /// When TrackCore read this snapshot. RFC 3339, UTC, whole seconds, `Z`.
  ///
  /// This and the ETag are the staleness signal SDK-O4 is about. Until the food
  /// cache (T-025) lands it is the time of *this read*, so it moves every
  /// request.
  final String snapshotAt;

  /// The provider's version of the record.
  ///
  /// DM-P1 requires one; **it is `null` on every food today** because nothing
  /// in the current pipeline supplies one. A known gap.
  final String? upstreamVersion;

  /// How confident TrackCore is, for an AI-derived food.
  ///
  /// **`null` here means the field was absent, not present-and-null** (DM-P4).
  /// The spec declares it optional rather than nullable: on a deterministic
  /// read it is simply not there. A `null` on the wire would say "we have a
  /// confidence and it is unknown", and a `0` would say "we are certain it is
  /// wrong". Nothing the API serves today is AI-derived, so this is always
  /// `null`.
  ///
  /// Dart cannot distinguish an absent key from a null one on a non-nullable
  /// field, so absence is modelled as `null` and the invariant above is what
  /// makes that safe.
  final TcDecimal? confidence;

  /// Per-field provenance, where a field's origin differs from the food's
  /// (DM-P2 / DM-P3). `{}` where nothing was computed.
  final Map<String, Map<String, String>> fields;

  static Map<String, Map<String, String>> _readFields(Object? raw) {
    if (raw is! Map<String, Object?>) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.value case final Map<String, Object?> inner)
          entry.key: {
            for (final field in inner.entries) field.key: '${field.value}',
          },
    };
  }
}

/// A food's energy checked against the energy its macronutrients give
/// (DM-N5 / P-016).
///
/// **The provider's value always wins.** The figure worked out from the
/// macros is returned beside it, never instead of it, so the tolerance can
/// change how often a food is *flagged* and can never change an energy the
/// provider gave. A food the provider gave no energy for carries the
/// worked-out figure.
///
/// That figure is TrackCore's (Atwater: 4, 4 and 9 kcal a gram) unless the
/// app's creator wrote their own energy formula in the TrackCore dashboard;
/// [toleranceVersion] says which.
final class EnergyReconciliation {
  /// Creates a reconciliation record.
  const EnergyReconciliation({
    required this.flagged,
    required this.toleranceVersion,
    required this.reason,
    required this.basis,
    this.providerValue,
    this.computedValue,
    this.variancePct,
    this.energySource,
    this.basisServingId,
  });

  /// Reads an `energy_reconciliation` object.
  factory EnergyReconciliation.fromJson(Map<String, Object?> json) =>
      EnergyReconciliation(
        providerValue: json['provider_value'] as TcDecimal?,
        computedValue: json['computed_value'] as TcDecimal?,
        variancePct: json['variance_pct'] as TcDecimal?,
        flagged: json['flagged'] as bool? ?? false,
        toleranceVersion: json['tolerance_version'] as String? ?? '',
        reason: ReconciliationReason.fromWireName(json['reason'] as String?),
        energySource:
            EnergySource.fromWireName(json['energy_source'] as String?),
        basis: ReconciliationBasis.fromWireName(json['basis'] as String?),
        basisServingId: json['basis_serving_id'] as String?,
      );

  /// The energy the provider stated.
  final TcDecimal? providerValue;

  /// The energy worked out from the same macronutrients: with the Atwater
  /// factors, or with the app's own formula.
  final TcDecimal? computedValue;

  /// How far apart the two are, as a percentage.
  final TcDecimal? variancePct;

  /// Whether the variance crossed the tolerance.
  final bool flagged;

  /// Which check produced [flagged].
  ///
  /// `v1` is TrackCore's, ±5 % or ±10 kcal. `custom_r<n>` is the app's own
  /// formula and tolerance, at the revision its creator last saved.
  final String toleranceVersion;

  /// Why the comparison came out as it did.
  final ReconciliationReason reason;

  /// Which figure TrackCore published.
  ///
  /// `null` where there was no energy at all — distinct from either value.
  final EnergySource? energySource;

  /// What the comparison was done per.
  final ReconciliationBasis basis;

  /// Which serving the comparison was taken from.
  ///
  /// `null` only on a food with no servings.
  final String? basisServingId;
}

/// One portion option, carrying the **absolute nutrition for
/// [baseQuantity] of it**.
///
/// Every food read returns every serving (DM-S1); the one exception is a food
/// whose [Food.dataQuality] is [FoodDataQuality.unusable], which returns an
/// empty list.
final class Serving {
  /// Creates a serving.
  const Serving({
    required this.servingId,
    required this.servingIdVersion,
    required this.description,
    required this.baseQuantity,
    required this.nutrition,
    required this.isMetricDefault,
    required this.isSynthesised,
    this.householdUnit,
    this.metricAmount,
    this.metricUnit,
    this.gramWeightPerHouseholdUnit,
  });

  /// Reads one `servings[]` entry.
  ///
  /// Throws [TrackCoreProtocolException] if `base_quantity` is missing: the
  /// spec types it `Decimal`, not `DecimalOrNull`, and defaulting it would
  /// invent a portion size.
  factory Serving.fromJson(Map<String, Object?> json) {
    final baseQuantity = json['base_quantity'];
    if (baseQuantity is! TcDecimal) {
      throw const TrackCoreProtocolException(
        'a serving arrived without base_quantity, which the contract requires',
        httpStatus: 200,
      );
    }
    return Serving(
      servingId: json['serving_id'] as String? ?? '',
      servingIdVersion: switch (json['serving_id_version']) {
        final TcDecimal v => v.toBigIntExact()?.toInt() ?? 1,
        final int v => v,
        _ => 1,
      },
      description: json['description'] as String? ?? '',
      baseQuantity: baseQuantity,
      nutrition: switch (json['nutrition']) {
        final Map<String, Object?> n => NutritionDocument.fromJson(n),
        _ => NutritionDocument.empty,
      },
      isMetricDefault: json['is_metric_default'] as bool? ?? false,
      isSynthesised: json['is_synthesised'] as bool? ?? false,
      householdUnit: json['household_unit'] as String?,
      metricAmount: json['metric_amount'] as TcDecimal?,
      metricUnit: MetricUnit.fromWireName(json['metric_unit'] as String?),
      gramWeightPerHouseholdUnit:
          json['gram_weight_per_household_unit'] as TcDecimal?,
    );
  }

  /// The published, non-opaque serving id: `fs:35718:32915` — provider slug,
  /// provider food id, provider serving id (data-model.md §2).
  ///
  /// Two other forms exist: a portion-hash id where the provider gave none
  /// (`fs:3391:pa1b2c3d4e5f6`), and a synthesised id carrying the portion
  /// (`fs:35718:synth:100g`). An id is **never reused for a different portion**
  /// (DM-S2), and no endpoint resolves one by matching a description string
  /// (DM-S3).
  final String servingId;

  /// Which issue of this serving id this is.
  ///
  /// **Always `1` today**: re-issue detection needs the food cache (T-025).
  final int servingIdVersion;

  /// The provider's words for one of this serving: `medium (2-3/4" dia)`.
  ///
  /// A leading number is cleaned off where it only repeats [baseQuantity]
  /// (`1/2 cup` beside 0.5 is `cup`) and kept where it is the only place the
  /// amount is written: `1/3 bar (30 g)`, `3 cookies`, `8 fl oz`, each with a
  /// [baseQuantity] of 1.
  final String description;

  /// **How many of this serving the serving's own [nutrition] describes.**
  ///
  /// Never `null`: the spec types this `Decimal`, not `DecimalOrNull`. A
  /// different field in a different object from the diary's
  /// `consumed_quantity`, and the two may never be merged (DM-S6).
  final TcDecimal baseQuantity;

  /// The nutrition **for this portion**, already computed by the server.
  ///
  /// Not per 100 g unless this serving is the 100 g one. Nothing needs
  /// multiplying — and nothing in this SDK can.
  final NutritionDocument nutrition;

  /// The household unit: `medium`, `cup`, `slice`.
  ///
  /// `null` on a metric serving, and `null` when one unit's weight is unknown.
  final String? householdUnit;

  /// The metric amount, in [metricUnit].
  final TcDecimal? metricAmount;

  /// `g` or `ml`, or `null`.
  ///
  /// A unit TrackCore cannot name reads as [MetricUnit.unknown] rather than
  /// being assumed to be grams.
  final MetricUnit? metricUnit;

  /// The weight of **one** household unit (DM-S4).
  ///
  /// A `2 cookies` serving weighing 60 g reports 30 here.
  final TcDecimal? gramWeightPerHouseholdUnit;

  /// Whether this is the metric baseline serving (100 g / 100 ml).
  final bool isMetricDefault;

  /// Whether TrackCore created this serving rather than receiving it.
  ///
  /// The common path, not an edge case. [Provenance.fields] carries the rule
  /// and the donor serving.
  final bool isSynthesised;

  @override
  String toString() => 'Serving($servingId, "$description")';
}

/// One unit an end user can pick for a food, sized to **one of it**: a gram, a
/// millilitre, an ounce, a slice, a cup.
///
/// [Food.measurements] is the serving list as an app shows it: one entry per
/// unit, a short [label], whole portions, in display order. [Food.servings]
/// stays the provider's complete list.
///
/// ## Logging one
///
/// ```dart
/// final picked = food.measurements.firstWhere((m) => m.isDefault);
/// await client.diary.log(
///   foodId: food.foodId,
///   selectedServingId: picked.servingId,
///   consumedQuantity: picked.consumedQuantityFor(TcDecimal.parse('150')),
///   timezone: timezone,
/// );
/// ```
///
/// Always go through [consumedQuantityFor]. The quantity is the amount times
/// [consumedQuantityPerUnit], and that factor is 1 on most entries and not on
/// all: a `100 g` serving the provider counts as one logs a gram as 0.01.
final class Measurement {
  /// Creates a measurement.
  const Measurement({
    required this.label,
    required this.kind,
    required this.servingId,
    required this.consumedQuantityPerUnit,
    required this.defaultAmount,
    required this.isDefault,
    required this.nutrition,
    this.detail,
    this.weightG,
    this.volumeMl,
  });

  /// Reads one `measurements[]` entry.
  ///
  /// Throws [TrackCoreProtocolException] if `consumed_quantity_per_unit` is
  /// missing: the contract requires it, and defaulting it to 1 would log a
  /// hundred times too much on the foods where it is 0.01.
  factory Measurement.fromJson(Map<String, Object?> json) {
    final perUnit = json['consumed_quantity_per_unit'];
    if (perUnit is! TcDecimal) {
      throw const TrackCoreProtocolException(
        'a measurement arrived without consumed_quantity_per_unit, '
        'which the contract requires',
        httpStatus: 200,
      );
    }
    return Measurement(
      label: json['label'] as String? ?? '',
      detail: json['detail'] as String?,
      kind: MeasurementKind.fromWireName(json['kind'] as String?),
      servingId: json['serving_id'] as String? ?? '',
      consumedQuantityPerUnit: perUnit,
      defaultAmount: switch (json['default_amount']) {
        final TcDecimal amount => amount,
        _ => TcDecimal.fromInt(1),
      },
      weightG: json['weight_g'] as TcDecimal?,
      volumeMl: json['volume_ml'] as TcDecimal?,
      isDefault: json['is_default'] as bool? ?? false,
      nutrition: switch (json['nutrition']) {
        final Map<String, Object?> n => NutritionDocument.fromJson(n),
        _ => NutritionDocument.empty,
      },
    );
  }

  /// The scale of the diary's `consumed_quantity`.
  static const int _quantityPlaces = 4;

  /// The short name for a chip: `g`, `ml`, `oz`, or the head of the
  /// provider's wording (`small`, `cup cooked`). A portion sold as an amount
  /// keeps the amount, written as the provider wrote it: `6 oz container`,
  /// `3 cookies`, `1/3 bar`.
  final String label;

  /// The rest of the provider's wording, or `null` when [label] is all there
  /// was: `yield after cooking, bone removed`.
  final String? detail;

  /// Whether this is a weight, a volume or a counted portion.
  final MeasurementKind kind;

  /// The serving to log against. Several measurements may share one: `g` and
  /// `oz` are the same serving.
  final String servingId;

  /// The diary's `consumed_quantity` for one of this unit.
  ///
  /// Use [consumedQuantityFor] rather than multiplying by hand.
  final TcDecimal consumedQuantityPerUnit;

  /// The amount to start from when this entry is picked: 100 for `g` and `ml`
  /// as a rule, 1 for a portion.
  final TcDecimal defaultAmount;

  /// What one of the unit weighs in grams, or `null` where the provider
  /// states no weight.
  final TcDecimal? weightG;

  /// What one of the unit holds in millilitres, or `null` where the provider
  /// states no volume.
  final TcDecimal? volumeMl;

  /// `true` on exactly one entry of a food, the first.
  final bool isDefault;

  /// The nutrition for **one** of the unit, unrounded: a gram of chicken
  /// breast is 1.95 kcal.
  final NutritionDocument nutrition;

  /// The `consumedQuantity` that logs [amount] of this measurement.
  ///
  /// [amount] is what the end user typed in this unit: 150 for 150 g, 2 for
  /// two slices. The result is [amount] times [consumedQuantityPerUnit],
  /// rounded half up to the four decimals the diary stores, in exact decimal
  /// arithmetic.
  ///
  /// This is a quantity, not a nutrient. No nutrient is multiplied on the
  /// client; what the entry is worth is worked out by the server.
  ///
  /// Throws [ArgumentError] when [amount] is not positive, or is so small
  /// that it rounds to nothing at four decimals.
  TcDecimal consumedQuantityFor(TcDecimal amount) {
    if (amount.isNegative || amount.isZero) {
      throw ArgumentError.value(amount, 'amount', 'must be positive');
    }
    var unscaled = amount.unscaled * consumedQuantityPerUnit.unscaled;
    var scale = amount.scale + consumedQuantityPerUnit.scale;
    if (scale > _quantityPlaces) {
      final divisor = BigInt.from(10).pow(scale - _quantityPlaces);
      final remainder = unscaled.remainder(divisor);
      unscaled = unscaled ~/ divisor;
      if (remainder * BigInt.two >= divisor) unscaled += BigInt.one;
      scale = _quantityPlaces;
    }
    if (unscaled <= BigInt.zero) {
      throw ArgumentError.value(
        amount,
        'amount',
        'is too small to log: less than 0.0001 of the serving',
      );
    }
    final ten = BigInt.from(10);
    while (scale > 0 && unscaled.remainder(ten) == BigInt.zero) {
      unscaled = unscaled ~/ ten;
      scale--;
    }
    return TcDecimal.fromUnscaled(unscaled, scale);
  }

  @override
  String toString() => 'Measurement($label, $servingId)';
}

/// One ingredient of a recipe, as a read returns it: what was asked for when
/// the recipe was made, and the ingredient's name.
final class RecipeIngredientLine {
  /// Creates an ingredient line.
  const RecipeIngredientLine({
    required this.foodId,
    required this.servingId,
    required this.quantity,
    this.note,
    this.name,
  });

  /// Reads one `ingredients[]` entry.
  factory RecipeIngredientLine.fromJson(Map<String, Object?> json) =>
      RecipeIngredientLine(
        foodId: json['food_id'] as String? ?? '',
        servingId: json['serving_id'] as String? ?? '',
        quantity: switch (json['quantity']) {
          final TcDecimal value => value,
          _ => TcDecimal.fromInt(0),
        },
        note: json['note'] as String?,
        name: json['name'] as String?,
      );

  /// The food, as it was named when the recipe was made.
  final String foodId;

  /// Which of that food's servings.
  final String servingId;

  /// How many of that serving went into the recipe, as it was sent.
  final TcDecimal quantity;

  /// The note sent with the ingredient, or `null`.
  final String? note;

  /// The ingredient's name. For one of the end user's own foods it is the
  /// food's name now, so a food they rename is shown renamed. For any other
  /// food it is the name when the recipe was made. `null` only where it
  /// could not be learned.
  final String? name;
}

/// A food, with every serving the provider publishes.
///
/// DM-F6: all four [FoodType] values return the **same JSON shape**, and every
/// key is present on every food. A client that has to check which keys exist is
/// a client writing the defensive parsing TrackCore exists to delete.
///
/// ## Changing the portion
///
/// Pick a different [Serving]. Do not multiply [Serving.nutrition] — there is
/// no method on this SDK that does, deliberately. A quantity the provider does
/// not publish is a server call; it is not arithmetic you do here.
final class Food {
  /// Creates a food.
  const Food({
    required this.foodId,
    required this.foodType,
    required this.name,
    required this.servings,
    required this.dataQuality,
    required this.provenance,
    required this.updatedAt,
    this.measurements = const <Measurement>[],
    this.brand,
    this.imageUrl,
    this.imageSmallUrl,
    this.defaultServingId,
    this.packageQuantity,
    this.packageUnit,
    this.servingsPerContainer,
    this.ingredients,
    this.directions,
    this.recipeServings,
    this.energyReconciliation,
    this.toleranceVersion,
    this.etag,
  });

  /// Reads one food object, from any of the three endpoints that return one.
  factory Food.fromJson(Map<String, Object?> json) => Food(
        foodId: json['food_id'] as String? ?? '',
        foodType: FoodType.fromWireName(json['food_type'] as String?),
        name: json['name'] as String? ?? '',
        servings: switch (json['servings']) {
          final List<Object?> list => List.unmodifiable(
              list.map((s) => Serving.fromJson(s! as Map<String, Object?>)),
            ),
          _ => const <Serving>[],
        },
        measurements: switch (json['measurements']) {
          final List<Object?> list => List.unmodifiable(
              list.map((m) => Measurement.fromJson(m! as Map<String, Object?>)),
            ),
          _ => const <Measurement>[],
        },
        dataQuality:
            FoodDataQuality.fromWireName(json['data_quality'] as String?),
        provenance: switch (json['provenance']) {
          final Map<String, Object?> p => Provenance.fromJson(p),
          _ => const Provenance(
              source: ProvenanceSource.unknown,
              upstreamId: '',
              snapshotAt: '',
            ),
        },
        updatedAt: json['updated_at'] as String? ?? '',
        brand: json['brand'] as String?,
        imageUrl: json['image_url'] as String?,
        imageSmallUrl: json['image_small_url'] as String?,
        defaultServingId: json['default_serving_id'] as String?,
        packageQuantity: json['package_quantity'] as TcDecimal?,
        packageUnit: json['package_unit'] as String?,
        servingsPerContainer: json['servings_per_container'] as TcDecimal?,
        ingredients: switch (json['ingredients']) {
          final List<Object?> list => List.unmodifiable(
              list
                  .whereType<Map<String, Object?>>()
                  .map(RecipeIngredientLine.fromJson),
            ),
          _ => null,
        },
        directions: switch (json['directions']) {
          final List<Object?> list =>
            List.unmodifiable(list.whereType<String>()),
          _ => null,
        },
        recipeServings: json['recipe_servings'] as TcDecimal?,
        energyReconciliation: switch (json['energy_reconciliation']) {
          final Map<String, Object?> r => EnergyReconciliation.fromJson(r),
          _ => null,
        },
        toleranceVersion: json['tolerance_version'] as String?,
        etag: json['etag'] as String?,
      );

  /// TrackCore's public food id: `tc_food_` plus 26 Crockford base-32
  /// characters.
  ///
  /// Opaque to you, and **stable across restarts and replicas** — it is derived
  /// from the provider and the provider's id rather than drawn at random, so a
  /// cached id still resolves after a deploy.
  final String foodId;

  /// What kind of food this is. `searchFood` for everything served today.
  final FoodType foodType;

  /// The food's name.
  final String name;

  /// The brand, or `null` for an unbranded food.
  ///
  /// Never `''`: upstream sends an empty string and that is absence.
  final String? brand;

  /// An `https` link to a picture of the food, or `null`.
  ///
  /// A catalogue food carries the picture the catalogue chose for that kind
  /// of food: a small JPEG at a public address that does not change. A food
  /// the end user made carries the photo uploaded for it (a JPEG TrackCore
  /// stores, long side at most 1024 px) or the link you gave as `imageUrl`.
  /// Keep a placeholder for `null`.
  final String? imageUrl;

  /// The small copy of a photo TrackCore stores for a food the end user
  /// made: a JPEG, long side at most 512 px. Show it first, or in a list, and
  /// [imageUrl] on the food's own screen. The same address as [imageUrl] when
  /// the photo was no bigger than that.
  ///
  /// `null` when the food has no photo, when its photo is a link you host,
  /// and on every catalogue food.
  final String? imageSmallUrl;

  /// **Every** portion the provider publishes (DM-S1).
  ///
  /// Empty only on a food whose [dataQuality] is [FoodDataQuality.unusable].
  final List<Serving> servings;

  /// A hint for which serving to preselect. **Never a restriction** (DM-S1).
  final String? defaultServingId;

  /// The serving list as an app shows it, in display order: take the first
  /// few. One entry per unit, short names, whole portions.
  ///
  /// Empty only where [servings] is, and on a food snapshot stored before the
  /// field existed.
  final List<Measurement> measurements;

  /// The net contents of the **whole package**, in [packageUnit]: 400 for a
  /// 400 g jar, 1980 for six 33 cl cans.
  ///
  /// It is what the source prints on the pack, read strictly. `null` wherever
  /// it is not known for certain: the source printed none (no FatSecret food
  /// has one), or the text can be read two ways. Always `null` on a food the
  /// end user made, and on a food snapshot stored before the field existed.
  ///
  /// To log the whole package, take the measurement whose label is
  /// [packageUnit] and pass this as the amount:
  ///
  /// ```dart
  /// final unit = food.measurements.firstWhere((m) => m.label == food.packageUnit);
  /// consumedQuantity: unit.consumedQuantityFor(food.packageQuantity!),
  /// ```
  final TcDecimal? packageQuantity;

  /// The unit of [packageQuantity]: `g` or `ml`. `null` exactly where that
  /// is. Weight and volume are never converted into each other.
  final String? packageUnit;

  /// How many of the **default serving** the package holds, to four
  /// decimals: 8 for a 240 g box whose default serving is 30 g.
  ///
  /// `null` where [packageQuantity] is, and where the package and the default
  /// serving are in different units: millilitres are never divided by grams.
  final TcDecimal? servingsPerContainer;

  /// How usable this food's data is.
  final FoodDataQuality dataQuality;

  /// A recipe's ingredients, in the order they were given when it was made,
  /// or `null` when this food is not a recipe. A recipe always carries a
  /// list. Every read of a recipe returns them, and so does creating it.
  final List<RecipeIngredientLine>? ingredients;

  /// Recipe directions, or `null` when this food is not a recipe.
  final List<String>? directions;

  /// How many servings the recipe makes.
  final TcDecimal? recipeServings;

  /// The energy cross-check for this food.
  ///
  /// `null` only for a food with no servings at all.
  final EnergyReconciliation? energyReconciliation;

  /// Which check [energyReconciliation] was judged against: `v1` for
  /// TrackCore's, `custom_r<n>` for the app's own.
  final String? toleranceVersion;

  /// Where this food came from and when.
  final Provenance provenance;

  /// When TrackCore last updated this record. RFC 3339, UTC.
  ///
  /// Until T-025 lands this is the snapshot time of *this read*, so it moves on
  /// every request — do not use it as a change signal; use [etag].
  final String updatedAt;

  /// The weak content-derived validator, `W/"…"`.
  ///
  /// The SDK revalidates for you; this is here because it is in the body.
  final String? etag;

  /// Whether this food may be written to a diary (DM-S10 / P-031).
  ///
  /// A food with [FoodDataQuality.unusable] is still returned so it can be
  /// displayed and reported — it simply cannot be logged.
  bool get isLoggable => dataQuality != FoodDataQuality.unusable;

  /// The serving [defaultServingId] names, or the first one, or `null`.
  Serving? get defaultServing {
    if (servings.isEmpty) return null;
    final id = defaultServingId;
    if (id == null) return servings.first;
    return servingById(id) ?? servings.first;
  }

  /// The serving with [servingId], or `null`.
  ///
  /// This is how a portion changes: select another serving. Never match on the
  /// description string (DM-S3).
  Serving? servingById(String servingId) {
    for (final serving in servings) {
      if (serving.servingId == servingId) return serving;
    }
    return null;
  }

  @override
  String toString() =>
      'Food($foodId, "$name"${brand == null ? '' : ' by $brand'}, '
      '${servings.length} serving(s))';
}
