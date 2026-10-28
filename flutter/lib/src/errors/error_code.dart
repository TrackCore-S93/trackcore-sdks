/// TrackCore's closed error-code enumeration, as a Dart enum you can switch on.
///
/// Mirrors `libs/contract/codes.go` exactly — all 37 rows, with the HTTP status,
/// category and `retry_after_seconds` policy each one carries. The Go package is
/// the authority; this file is generated against it and verified by
/// `test/error_code_test.dart`, which asserts the count and the statuses.
library;

/// The kind of failure a code describes, independent of its HTTP status.
enum TrackCoreErrorCategory {
  /// The request itself was wrong: a parameter, a body, an image.
  request,

  /// The credential was missing, malformed, revoked, unknown or expired.
  authentication,

  /// The credential was valid but does not permit this.
  authorization,

  /// A rate limit or a quota.
  rate,

  /// A resource that does not exist, is gone, or cannot be used.
  resource,

  /// TrackCore itself failed.
  server,

  /// Something TrackCore depends on failed.
  dependency,

  /// A capability is deliberately out of service.
  maintenance,

  /// A category this build of the SDK does not know.
  ///
  /// Only ever reached by [TrackCoreErrorCode.unknown]; see its documentation.
  unknown,
}

/// Whether a code's envelope may, must or must not carry
/// `retry_after_seconds`.
enum RetryAfterPolicy {
  /// The field is always `null` for this code.
  forbidden,

  /// The field may carry a value.
  optional,

  /// The field always carries a value.
  required,
}

/// One row of TrackCore's closed error enumeration (PF-X2).
///
/// ```dart
/// try {
///   await client.foods.get(foodId);
/// } on TrackCoreApiException catch (error) {
///   switch (error.code) {
///     case TrackCoreErrorCode.foodGone:
///       await removeFromFavourites(foodId);
///     case TrackCoreErrorCode.capabilityMaintenance:
///       showMaintenanceBanner(error.retryAfter);
///     default:
///       showGenericFailure(error.message);
///   }
/// }
/// ```
enum TrackCoreErrorCode {
  // -- 400 -------------------------------------------------------------------
  /// Both a secret key and a session token were presented. Never silently
  /// prefer one.
  ambiguousCredentials('ambiguous_credentials', 400,
      TrackCoreErrorCategory.request, RetryAfterPolicy.forbidden),

  /// An image URL could not be fetched.
  imageFetchFailed('image_fetch_failed', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// The barcode was not a valid EAN/UPC/GTIN.
  invalidBarcode('invalid_barcode', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// A quantity was zero, negative or otherwise unusable.
  invalidQuantity('invalid_quantity', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// The generic validation row: a parameter was not acceptable.
  invalidRequest('invalid_request', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// A serving count was not acceptable.
  invalidServings('invalid_servings', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// The search query was longer than 200 characters.
  queryTooLong('query_too_long', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// The search query was shorter than 2 characters.
  queryTooShort('query_too_short', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// Text was required and none was supplied.
  textRequired('text_required', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// The supplied text exceeded its limit.
  textTooLong('text_too_long', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// A timezone was required and none was supplied.
  timezoneRequired('timezone_required', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  /// More than 100 ids were given to a batch read (P-021).
  tooManyIds('too_many_ids', 400, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  // -- 401 -------------------------------------------------------------------
  /// The device clock is too far from the server's for a session token.
  clockSkew('clock_skew', 401, TrackCoreErrorCategory.authentication,
      RetryAfterPolicy.forbidden),

  /// The credential was present but not the right shape.
  credentialMalformed('credential_malformed', 401,
      TrackCoreErrorCategory.authentication, RetryAfterPolicy.forbidden),

  /// No credential was presented.
  credentialMissing('credential_missing', 401,
      TrackCoreErrorCategory.authentication, RetryAfterPolicy.forbidden),

  /// The credential was revoked.
  credentialRevoked('credential_revoked', 401,
      TrackCoreErrorCategory.authentication, RetryAfterPolicy.forbidden),

  /// The credential is not one TrackCore issued.
  credentialUnknown('credential_unknown', 401,
      TrackCoreErrorCategory.authentication, RetryAfterPolicy.forbidden),

  /// The API key behind a session was revoked.
  ///
  /// **Nothing emits this.** PF-K3 names it for the end of a rotation overlap
  /// window; P-033 settles credential rejection at four `401` cases and names
  /// [credentialRevoked]. The gateway emits `credential_revoked` for both and
  /// emits this from nowhere. It is in the enumeration because the enumeration
  /// is the contract — **branch on [credentialRevoked]**. Collapsing the two is
  /// Product's call (`contracts/README.md`, "Two gaps").
  keyRevoked('key_revoked', 401, TrackCoreErrorCategory.authentication,
      RetryAfterPolicy.forbidden),

  /// The end-user session token expired.
  sessionExpired('session_expired', 401, TrackCoreErrorCategory.authentication,
      RetryAfterPolicy.forbidden),

  // -- 402 -------------------------------------------------------------------
  /// The customer's plan quota is exhausted.
  quotaExceeded('quota_exceeded', 402, TrackCoreErrorCategory.rate,
      RetryAfterPolicy.optional),

  // -- 403 -------------------------------------------------------------------
  /// A data processing agreement must be signed first.
  dpaRequired('dpa_required', 403, TrackCoreErrorCategory.authorization,
      RetryAfterPolicy.forbidden),

  /// The plan does not include this capability.
  entitlementRequired('entitlement_required', 403,
      TrackCoreErrorCategory.authorization, RetryAfterPolicy.forbidden),

  /// The credential may not act for this end user.
  userScopeViolation('user_scope_violation', 403,
      TrackCoreErrorCategory.authorization, RetryAfterPolicy.forbidden),

  // -- 404 -------------------------------------------------------------------
  /// No such resource. Nothing went anywhere; it was never there.
  ///
  /// **Also answers a method mismatch.** The enumeration is closed and its
  /// permitted-status list has no slot for `405`, so both services deliberately
  /// answer `POST /v1/foods/search` with this rather than inventing a code —
  /// "that route-and-method combination does not exist"
  /// (`contracts/README.md`, "Two gaps"). Adding `method_not_allowed` is a
  /// PF-X2 API change and belongs to Product.
  resourceNotFound('resource_not_found', 404, TrackCoreErrorCategory.resource,
      RetryAfterPolicy.forbidden),

  /// No such end user.
  userNotFound('user_not_found', 404, TrackCoreErrorCategory.resource,
      RetryAfterPolicy.forbidden),

  // -- 410 -------------------------------------------------------------------
  /// The food existed and no longer resolves from its provider.
  ///
  /// Distinct from [resourceNotFound] on purpose: this is the one code that
  /// justifies a client pruning a cached or favourited food.
  foodGone('food_gone', 410, TrackCoreErrorCategory.resource,
      RetryAfterPolicy.forbidden),

  // -- 413 -------------------------------------------------------------------
  /// The image exceeded the size ceiling.
  imageTooLarge('image_too_large', 413, TrackCoreErrorCategory.request,
      RetryAfterPolicy.forbidden),

  // -- 415 -------------------------------------------------------------------
  /// The image format is not supported.
  unsupportedImageFormat('unsupported_image_format', 415,
      TrackCoreErrorCategory.request, RetryAfterPolicy.forbidden),

  /// The request's media type is not supported.
  unsupportedMediaType('unsupported_media_type', 415,
      TrackCoreErrorCategory.request, RetryAfterPolicy.forbidden),

  // -- 422 -------------------------------------------------------------------
  /// The food is returned but cannot be logged (DM-S10 / P-031).
  foodUnusable('food_unusable', 422, TrackCoreErrorCategory.resource,
      RetryAfterPolicy.forbidden),

  /// A recipe refers to itself.
  recipeCycleDetected('recipe_cycle_detected', 422,
      TrackCoreErrorCategory.request, RetryAfterPolicy.forbidden),

  /// A recipe nests deeper than TrackCore will expand.
  recipeDepthExceeded('recipe_depth_exceeded', 422,
      TrackCoreErrorCategory.request, RetryAfterPolicy.forbidden),

  /// The serving id is not on this food.
  servingNotFound('serving_not_found', 422, TrackCoreErrorCategory.resource,
      RetryAfterPolicy.forbidden),

  // -- 429 -------------------------------------------------------------------
  /// Rate limited. `retry_after_seconds` is always present (PF-R2).
  rateLimited('rate_limited', 429, TrackCoreErrorCategory.rate,
      RetryAfterPolicy.required),

  // -- 500 -------------------------------------------------------------------
  /// TrackCore failed. Not retried by this SDK: nothing says it is transient.
  internalError('internal_error', 500, TrackCoreErrorCategory.server,
      RetryAfterPolicy.forbidden),

  // -- 502 -------------------------------------------------------------------
  /// A service TrackCore depends on is unavailable.
  ///
  /// Retried at most once — see `TrackCoreRetryPolicy.badGatewayMaxAttempts`
  /// for why a 502 is not treated as a plain transient.
  upstreamUnavailable('upstream_unavailable', 502,
      TrackCoreErrorCategory.dependency, RetryAfterPolicy.optional),

  // -- 503 -------------------------------------------------------------------
  /// A capability is deliberately out of service (SDK-O5).
  ///
  /// This is a *decision*, not an outage. It is never retried by the SDK;
  /// `retry_after_seconds` says when to come back, and the customer is expected
  /// to show a maintenance banner.
  capabilityMaintenance('capability_maintenance', 503,
      TrackCoreErrorCategory.maintenance, RetryAfterPolicy.required),

  // -- not a contract row ----------------------------------------------------
  /// A code this build of the SDK does not know.
  ///
  /// The enumeration is closed, so this should never arrive — but an SDK older
  /// than the API it is talking to is an ordinary fact of mobile releases, and
  /// crashing on an unrecognised code would be strictly worse than reporting
  /// it. The raw string is on `TrackCoreApiException.rawCode`.
  unknown('', 0, TrackCoreErrorCategory.unknown, RetryAfterPolicy.optional);

  const TrackCoreErrorCode(
    this.wireName,
    this.httpStatus,
    this.category,
    this.retryAfterPolicy,
  );

  /// The `code` string as it appears in the envelope.
  final String wireName;

  /// The HTTP status this code is always written with. `0` for [unknown].
  final int httpStatus;

  /// The kind of failure this code describes.
  final TrackCoreErrorCategory category;

  /// Whether this code's envelope may carry `retry_after_seconds`.
  final RetryAfterPolicy retryAfterPolicy;

  /// The published documentation page for this code.
  String get docsUrl => this == unknown
      ? 'https://docs.trackcore.dev/errors'
      : 'https://docs.trackcore.dev/errors/$wireName';

  static final Map<String, TrackCoreErrorCode> _byWireName = {
    for (final code in TrackCoreErrorCode.values)
      if (code != TrackCoreErrorCode.unknown) code.wireName: code,
  };

  /// Looks up a code by its wire string, or [unknown] if this build has no row.
  static TrackCoreErrorCode fromWireName(String wireName) =>
      _byWireName[wireName] ?? TrackCoreErrorCode.unknown;

  /// Every code in the contract. Excludes [unknown], which is not a row.
  static List<TrackCoreErrorCode> get contractCodes => List.unmodifiable(
        TrackCoreErrorCode.values.where((c) => c != TrackCoreErrorCode.unknown),
      );
}
