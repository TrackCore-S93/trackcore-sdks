/// The TrackCore Flutter/Dart SDK — core.
///
/// ```dart
/// final client = TrackCoreClient.publishable(publishableKey: 'tc_pk_live_…');
/// try {
///   final page = await client.foods.search('apple', pageSize: 10);
///   final food = await client.foods.get(page.results.first.foodId);
///   final serving = food.defaultServing!;
///   print(serving.nutrition['energy']?.value); // 72, exactly
/// } on TrackCoreApiException catch (error) {
///   print('${error.code.name}: ${error.message} (${error.requestId})');
/// } finally {
///   client.close();
/// }
/// ```
///
/// ## Three things this SDK will not do, on purpose
///
/// * **It will not hand you a `double` for a nutrient.** Every value is a
///   `TcDecimal` carrying the digits the server sent. See the README section
///   "The decimal decision".
/// * **It will not scale a portion.** There is no arithmetic on
///   `NutritionDocument` and none on `TcDecimal`. Change the portion by picking
///   a different `Serving` (DM-S1, DM-N9/N10, SDK-C2).
/// * **It will not work offline.** There is no queue and no mutation log
///   (decided 2026-10-23). `ETag`/`304` revalidation is the only caching here.
library;

export 'src/api/auth_api.dart' show TrackCoreAuthApi;
export 'src/api/barcode_api.dart' show TrackCoreBarcodeApi;
export 'src/api/capabilities_api.dart' show TrackCoreCapabilitiesApi;
export 'src/api/diary_api.dart' show TrackCoreDiaryApi;
export 'src/api/features_api.dart' show TrackCoreFeaturesApi;
export 'src/api/foods_api.dart' show TrackCoreFoodsApi;
export 'src/api/health_api.dart' show HealthRecordInput, TrackCoreHealthApi;
export 'src/api/image_api.dart' show PhotoScan, PhotosRecognition, TrackCoreImageApi;
export 'src/api/label_api.dart' show TrackCoreLabelApi;
export 'src/api/nlp_api.dart' show TrackCoreNlpApi;
export 'src/api/nutrition_api.dart' show TrackCoreNutritionApi;
export 'src/api/ownfood_api.dart'
    show CustomServing, RecipeIngredient, TrackCoreOwnFoodApi;
export 'src/api/profile_api.dart' show TrackCoreProfileApi, keepProfileValue;
export 'src/api/trackcore_client.dart'
    show TrackCoreClient, defaultTrackCoreBaseUrl, trackCoreSdkVersion;
export 'src/api/users_api.dart' show TrackCoreUsersApi;
export 'src/auth/api_key.dart'
    show
        SecretKeyGuardDecision,
        TrackCoreApiKey,
        TrackCoreEnvironment,
        TrackCoreKeyKind,
        guardSecretKey;
export 'src/auth/external_id.dart' show TrackCoreExternalId;
export 'src/auth/runtime_surface.dart'
    show TrackCoreRuntimeSurface, currentRuntimeSurface;
export 'src/errors/error_code.dart'
    show RetryAfterPolicy, TrackCoreErrorCategory, TrackCoreErrorCode;
export 'src/errors/error_envelope.dart' show envelopeBaseFields;
export 'src/errors/exceptions.dart'
    show
        TrackCoreApiException,
        TrackCoreConfigurationException,
        TrackCoreException,
        TrackCoreProtocolException,
        TrackCoreTransportException,
        TrackCoreTransportFailure,
        TrackCoreValidationException;
export 'src/http/etag_cache.dart'
    show TrackCoreCacheEntry, TrackCoreCacheOptions, TrackCoreEtagCache;
export 'src/http/http_adapter.dart'
    show
        TrackCoreAdapterException,
        TrackCoreAdapterFailureKind,
        TrackCoreHttpAdapter,
        TrackCoreRawRequest,
        TrackCoreRawResponse;
export 'src/http/retry_policy.dart' show TrackCoreRetryPolicy;
export 'src/http/transport.dart' show TrackCoreResponseMeta;
export 'src/json/tc_decimal.dart' show TcDecimal;
export 'src/json/tc_json.dart' show TcJson;
export 'src/json/tc_json_exception.dart' show TcJsonException;
export 'src/models/diary.dart'
    show
        DailyNutrition,
        DeletionReceipt,
        RecentsCleared,
        ErasureReceipt,
        DiaryCard,
        DiaryCards,
        DiaryEntry,
        DiaryGoal,
        DiaryMeal,
        DiaryMeals,
        DiaryRange,
        DiaryRangeDay,
        HealthScore,
        LoggedFood,
        MealFlags,
        OwnFoodPage,
        OwnFoodSearchResult,
        OwnFoodSearchResults,
        SessionToken;
export 'src/models/enums.dart'
    show
        CapabilityAvailability,
        CapabilityCostClass,
        CarbohydrateBasis,
        CatalogueEnvironment,
        FeatureOffReason,
        EnergySource,
        BarcodeFormat,
        BarcodeStatus,
        FoodDataQuality,
        FoodType,
        MeasurementKind,
        MetricUnit,
        NutrientUnit,
        ProvenanceSource,
        ReconciliationBasis,
        ReconciliationReason,
        WireEnum;
export 'src/models/food.dart'
    show
        EnergyReconciliation,
        Food,
        Measurement,
        Provenance,
        RecipeIngredientLine,
        Serving;
export 'src/models/health.dart'
    show
        DayCounter,
        DayWeight,
        HealthDaily,
        HealthDailyDay,
        HealthDailyValue,
        HealthDeleteResult,
        HealthRecord,
        HealthRecords,
        HealthRejection,
        HealthSleep,
        HealthSleepStage,
        HealthSource,
        HealthUploadResult,
        HealthWorkout;
export 'src/models/nutrition.dart' show NutrientValue, NutritionDocument;
export 'src/models/plan.dart' show MacroSplit, NutritionPlan;
export 'src/models/profile.dart' show Profile, ProfileOnboarding;
export 'src/models/results.dart'
    show
        AutocompleteResults,
        BarcodeLookup,
        BatchReadResult,
        Capability,
        CapabilityCatalogue,
        Feature,
        FeatureList,
        FoodSuggestion,
        ProbeOk,
        SearchResults;
export 'src/trackcore_instance.dart' show TrackCore;
