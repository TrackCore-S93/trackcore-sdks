// ╔══════════════════════════════════════════════════════════════════════════╗
// ║  PLACEHOLDER — T-107 REPLACES THIS FILE                                  ║
// ║                                                                          ║
// ║  Every enum here is a closed set declared in contracts/openapi.yaml.     ║
// ║  Each carries an `unknown` member that is NOT in the spec: an SDK older  ║
// ║  than the API it is talking to is an ordinary fact of mobile releases,   ║
// ║  and a value added to a server-side enum must widen a client's switch,   ║
// ║  never crash it mid-parse.                                               ║
// ║                                                                          ║
// ║  Names match the JS SDK's (SDK-C9: the same capability is spelled the    ║
// ║  same way in every SDK).                                                 ║
// ╚══════════════════════════════════════════════════════════════════════════╝

/// The closed string sets the API returns.
library;

/// Implemented by every enum in this file, so one lookup serves them all.
abstract interface class WireEnum {
  /// The string as it appears on the wire.
  String get wireName;
}

/// What kind of food this is.
///
/// DM-F6: all four values return the **same JSON shape**. One parser serves
/// search, barcode, NLP, image recognition and label scan. `searchFood` is a
/// search or detail read. `scanFood` is a barcode hit.
enum FoodType implements WireEnum {
  /// A food read from a provider through search or a detail read.
  searchFood('search_food'),

  /// A food the customer's own end user created.
  customFood('custom_food'),

  /// A recipe.
  recipe('recipe'),

  /// A barcode hit. Also the type an AI capture capability will return.
  scanFood('scan_food'),

  /// A value this build of the SDK does not know.
  unknown('');

  const FoodType(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static FoodType fromWireName(String? value) =>
      _lookup(FoodType.values, value, FoodType.unknown);
}

/// How usable a food's data is (DM-S10 / P-031).
enum FoodDataQuality implements WireEnum {
  /// Complete enough to log.
  ok('ok'),

  /// Returned and loggable, but something was missing or synthesised.
  ///
  /// A third state that occurs in live data and that no PRD names — DM-S5
  /// describes only `unusable` as an exception.
  partial('partial'),

  /// Returned so a caller can show it, but **not loggable**.
  unusable('unusable'),

  /// A value this build of the SDK does not know.
  unknown('');

  const FoodDataQuality(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static FoodDataQuality fromWireName(String? value) =>
      _lookup(FoodDataQuality.values, value, FoodDataQuality.unknown);
}

/// Which basis a carbohydrate figure is on (DM-N4 / P-017).
enum CarbohydrateBasis implements WireEnum {
  /// TrackCore's default, and the only basis any provider it has met supplies.
  total('total'),

  /// A net figure the provider stated outright.
  ///
  /// **TrackCore never derives this** by subtracting fibre or polyols: fibre is
  /// frequently null, and subtracting a null manufactures a number.
  net('net'),

  /// A value this build of the SDK does not know.
  unknown('');

  const CarbohydrateBasis(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static CarbohydrateBasis fromWireName(String? value) =>
      _lookup(CarbohydrateBasis.values, value, CarbohydrateBasis.unknown);
}

/// The unit a nutrient is expressed in (DM-N3 / P-022).
///
/// The unit is a property of the **nutrient**, not of the value: a food never
/// carries protein in grams on one serving and milligrams on another.
enum NutrientUnit implements WireEnum {
  /// Grams.
  gram('g'),

  /// Milligrams.
  milligram('mg'),

  /// Micrograms.
  microgram('mcg'),

  /// Kilocalories.
  kilocalorie('kcal'),

  /// A unit this build of the SDK does not know.
  ///
  /// Reachable: the spec reserves `NutrientValueKilojoule` for DM-N3's kJ
  /// sibling, and OQ-8 is open.
  unknown('');

  const NutrientUnit(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static NutrientUnit fromWireName(String? value) =>
      _lookup(NutrientUnit.values, value, NutrientUnit.unknown);
}

/// The metric unit a serving's amount is expressed in.
///
/// `g` or `ml` and nothing else. **A unit TrackCore cannot name is not assumed
/// to be grams** — it is [unknown], and a caller should show the household
/// description instead of inventing a conversion.
enum MetricUnit implements WireEnum {
  /// Grams.
  gram('g'),

  /// Millilitres.
  millilitre('ml'),

  /// A unit this build of the SDK does not know.
  unknown('');

  const MetricUnit(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, or `null` where the wire carried `null`.
  static MetricUnit? fromWireName(String? value) =>
      value == null ? null : _lookup(MetricUnit.values, value, MetricUnit.unknown);
}

/// What sort of unit a `Measurement` is.
///
/// [weight] and [volume] take any amount, so an app asks for a number.
/// A [portion] is one of the food's own units, counted.
enum MeasurementKind implements WireEnum {
  /// Grams or ounces.
  weight('weight'),

  /// Millilitres.
  volume('volume'),

  /// One of the food's own units: a slice, a cup, a medium one.
  portion('portion'),

  /// A kind this build of the SDK does not know.
  unknown('');

  const MeasurementKind(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value.
  static MeasurementKind fromWireName(String? value) =>
      _lookup(MeasurementKind.values, value, MeasurementKind.unknown);
}

/// Which provider a food came from.
enum ProvenanceSource implements WireEnum {
  /// FatSecret, via `food-api`.
  fatsecret('fatsecret'),

  /// Open Food Facts.
  openFoodFacts('open_food_facts'),

  /// USDA FoodData Central, via the v2 catalog.
  usda('usda'),

  /// Health Canada's Canadian Nutrient File, via the v2 catalog.
  cnf('cnf'),

  /// A provider this build of the SDK does not know.
  unknown('');

  const ProvenanceSource(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static ProvenanceSource fromWireName(String? value) =>
      _lookup(ProvenanceSource.values, value, ProvenanceSource.unknown);
}

/// Why the energy cross-check came out as it did (DM-N5).
enum ReconciliationReason implements WireEnum {
  /// The provider's energy and the figure worked out from the macros were
  /// compared.
  compared('compared'),

  /// Too few macronutrients to work a figure out.
  insufficientMacros('insufficient_macros'),

  /// The provider gave no energy, so TrackCore computed one.
  energyComputed('energy_computed'),

  /// The provider reported zero energy alongside non-zero macros.
  providerEnergyZeroWithMacros('provider_energy_zero_with_macros'),

  /// Neither a provider figure nor enough macros to compute one.
  noEnergyAvailable('no_energy_available'),

  /// A reason this build of the SDK does not know.
  unknown('');

  const ReconciliationReason(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static ReconciliationReason fromWireName(String? value) =>
      _lookup(ReconciliationReason.values, value, ReconciliationReason.unknown);
}

/// What the energy cross-check was performed per.
enum ReconciliationBasis implements WireEnum {
  /// Per 100 grams.
  per100g('per_100g'),

  /// Per 100 millilitres.
  per100ml('per_100ml'),

  /// On the serving as the provider gave it.
  asProvided('as_provided'),

  /// A basis this build of the SDK does not know.
  unknown('');

  const ReconciliationBasis(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static ReconciliationBasis fromWireName(String? value) =>
      _lookup(ReconciliationBasis.values, value, ReconciliationBasis.unknown);
}

/// Which energy figure TrackCore published.
///
/// **The provider's value always wins** (P-016). The figure worked out from
/// the macros is returned beside it, never instead of it, so a tolerance
/// change can alter how often a food is *flagged* and can never alter an
/// energy the provider gave.
enum EnergySource implements WireEnum {
  /// The provider's own figure.
  provider('provider'),

  /// Worked out from the macros, where the provider gave none: with the
  /// Atwater factors, or with the app's own energy formula.
  computed('computed'),

  /// A value this build of the SDK does not know.
  unknown('');

  const EnergySource(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, or `null` where the field was absent.
  ///
  /// Absent means there was no energy at all — distinct from either value.
  static EnergySource? fromWireName(String? value) => value == null
      ? null
      : _lookup(EnergySource.values, value, EnergySource.unknown);
}

/// Whether a capability can be bought today (PF-A2).
enum CapabilityAvailability implements WireEnum {
  /// Generally available.
  v1('v1'),

  /// Listed, visible, and **not selectable**. Both halves matter.
  comingSoon('coming_soon'),

  /// Withdrawn.
  retired('retired'),

  /// A value this build of the SDK does not know.
  unknown('');

  const CapabilityAvailability(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static CapabilityAvailability fromWireName(String? value) => _lookup(
      CapabilityAvailability.values, value, CapabilityAvailability.unknown);
}

/// Which cost band a capability falls in.
enum CapabilityCostClass implements WireEnum {
  /// An ordinary API call.
  standard('standard'),

  /// An AI call: a model runs.
  ai('ai'),

  /// A health-data capability.
  health('health'),

  /// A value this build of the SDK does not know.
  unknown('');

  const CapabilityCostClass(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static CapabilityCostClass fromWireName(String? value) =>
      _lookup(CapabilityCostClass.values, value, CapabilityCostClass.unknown);
}

/// Which environment a credential belongs to (PF-K5).
enum CatalogueEnvironment implements WireEnum {
  /// A test credential. The same code path, metered apart, marked in responses.
  test('test'),

  /// Production.
  live('live'),

  /// A value this build of the SDK does not know.
  unknown('');

  const CatalogueEnvironment(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static CatalogueEnvironment fromWireName(String? value) =>
      _lookup(CatalogueEnvironment.values, value, CatalogueEnvironment.unknown);
}

/// Why a feature is off for the app. See `FeatureList`.
enum FeatureOffReason implements WireEnum {
  /// The customer does not hold the feature.
  notInPlan('not_in_plan'),

  /// The app's creator switched it off in the TrackCore dashboard.
  featureOffForApp('feature_off_for_app'),

  /// It needs a Data Processing Agreement and none is on file.
  dpaRequired('dpa_required'),

  /// A reason this build of the SDK does not know. The feature is still off.
  unknown('');

  const FeatureOffReason(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static FeatureOffReason fromWireName(String? value) =>
      _lookup(FeatureOffReason.values, value, FeatureOffReason.unknown);
}

/// The symbology a barcode was accepted as.
enum BarcodeFormat implements WireEnum {
  /// 12 digits.
  upcA('UPC_A'),

  /// 8 digits, number system 0 or 1, expanded to UPC-A before lookup.
  upcE('UPC_E'),

  /// 8 digits that are not a UPC-E.
  ean8('EAN_8'),

  /// 13 digits.
  ean13('EAN_13'),

  /// A value this build of the SDK does not know.
  unknown('');

  const BarcodeFormat(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static BarcodeFormat fromWireName(String? value) =>
      _lookup(BarcodeFormat.values, value, BarcodeFormat.unknown);
}

/// Whether a barcode lookup resolved a food.
///
/// `notFound` is a successful response. It is not an error.
enum BarcodeStatus implements WireEnum {
  /// A food was resolved.
  found('found'),

  /// Nothing was resolved. The body still carries the barcode.
  notFound('not_found'),

  /// A value this build of the SDK does not know.
  unknown('');

  const BarcodeStatus(this.wireName);

  @override
  final String wireName;

  /// Reads a wire value, falling back to [unknown].
  static BarcodeStatus fromWireName(String? value) =>
      _lookup(BarcodeStatus.values, value, BarcodeStatus.unknown);
}

T _lookup<T extends WireEnum>(List<T> values, String? wire, T fallback) {
  if (wire == null || wire.isEmpty) return fallback;
  for (final value in values) {
    if (value.wireName == wire) return value;
  }
  return fallback;
}
