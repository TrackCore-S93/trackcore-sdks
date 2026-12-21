/// The entry point: build a client, call a method, get typed data.
library;

import '../auth/api_key.dart';
import '../auth/external_id.dart';
import '../auth/runtime_surface.dart';
import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import '../http/default_adapter.dart';
import '../http/etag_cache.dart';
import '../http/http_adapter.dart';
import '../http/retry_policy.dart';
import '../http/transport.dart';
import '../models/results.dart';
import 'auth_api.dart';
import 'barcode_api.dart';
import 'capabilities_api.dart';
import 'diary_api.dart';
import 'features_api.dart';
import 'foods_api.dart';
import 'health_api.dart';
import 'image_api.dart';
import 'label_api.dart';
import 'nlp_api.dart';
import 'nutrition_api.dart';
import 'ownfood_api.dart';
import 'profile_api.dart';
import 'users_api.dart';

/// This package's version. Sent in the `User-Agent`.
const String trackCoreSdkVersion = '0.3.1';

/// The default API root.
final Uri defaultTrackCoreBaseUrl = Uri.parse('https://api.trackcore.app');

/// A configured TrackCore client.
///
/// There are two constructors and no general one, so the secret-key path cannot
/// be reached by autocomplete:
///
/// ```dart
/// // In an app. This is almost always what you want.
/// final client = TrackCoreClient.publishable(
///   publishableKey: 'tc_pk_live_…',
/// );
///
/// // On a server, and nowhere else.
/// final client = TrackCoreClient.serverSideSecret(
///   secretKey: Platform.environment['TRACKCORE_SECRET_KEY']!,
///   iUnderstandThisKeyMustNeverShipInAnAppBinary: true,
/// );
/// ```
///
/// Call [close] when you are done; on a Flutter screen that means `dispose()`.
/// A client that is never closed holds its connection pool open for the life of
/// the isolate.
final class TrackCoreClient {
  TrackCoreClient._(this._transport, this._cache)
      : foods = TrackCoreFoodsApi(_transport),
        barcode = TrackCoreBarcodeApi(_transport),
        label = TrackCoreLabelApi(_transport),
        image = TrackCoreImageApi(_transport),
        nlp = TrackCoreNlpApi(_transport),
        capabilities = TrackCoreCapabilitiesApi(_transport),
        features = TrackCoreFeaturesApi(_transport),
        diary = TrackCoreDiaryApi(_transport),
        auth = TrackCoreAuthApi(_transport),
        users = TrackCoreUsersApi(_transport),
        ownFoods = TrackCoreOwnFoodApi(_transport),
        nutrition = TrackCoreNutritionApi(_transport),
        profile = TrackCoreProfileApi(_transport),
        healthData = TrackCoreHealthApi(_transport);

  /// Builds a client from a **publishable** key (`tc_pk_…`).
  ///
  /// This is the constructor for anything you ship: a Flutter app on iOS or
  /// Android, a Flutter web build, a desktop build. A publishable key is meant
  /// to be in the binary.
  ///
  /// Throws [TrackCoreConfigurationException] if the key is malformed, or if it
  /// is a secret key — see [TrackCoreClient.serverSideSecret] for the one way to use one of
  /// those, and why it looks the way it does.
  factory TrackCoreClient.publishable({
    required String publishableKey,
    Uri? baseUrl,
    TrackCoreHttpAdapter? httpAdapter,
    TrackCoreRetryPolicy? retryPolicy,
    TrackCoreCacheOptions cacheOptions = const TrackCoreCacheOptions(),
    Duration connectTimeout = const Duration(seconds: 5),
    Duration readTimeout = const Duration(seconds: 10),
    void Function(TrackCoreResponseMeta)? onResponse,
  }) {
    final key = TrackCoreApiKey.parse(publishableKey);
    guardSecretKey(
      key: key,
      surface: currentRuntimeSurface,
      acknowledgedServerSideOnly: false,
    ).enforce();
    return TrackCoreClient._build(
      key: key,
      baseUrl: baseUrl,
      httpAdapter: httpAdapter,
      retryPolicy: retryPolicy,
      cacheOptions: cacheOptions,
      connectTimeout: connectTimeout,
      readTimeout: readTimeout,
      onResponse: onResponse,
    );
  }

  /// Builds a client from a **secret** key (`tc_sk_…`), for server-side Dart.
  ///
  /// ## Read this before you use it
  ///
  /// A secret key carries your whole account: every capability, every end
  /// user's data, and the ability to mint credentials. Shipped inside a mobile
  /// binary it is extractable in minutes — it is a string constant in a
  /// decompilable archive — and both of this product's reference apps did
  /// exactly that. Rotating it afterwards means a forced app update for every
  /// installed copy.
  ///
  /// So this constructor:
  ///
  /// * **refuses outright** on web and on iOS/Android, whatever you pass. A
  ///   browser bundle and an app archive are readable by whoever holds them, so
  ///   a secret presented from either has already leaked;
  /// * refuses on desktop unless
  ///   [iUnderstandThisKeyMustNeverShipInAnAppBinary] is `true`. Dart cannot
  ///   tell a shipped Flutter desktop app from a `dart run` server process, so
  ///   that judgement is a person's. The argument is named the way it is so
  ///   that it is impossible to pass by accident and impossible to miss in a
  ///   diff.
  ///
  /// Use [TrackCoreClient.publishable] in anything you ship. The device credential model that
  /// replaces this entirely is T-127, blocked on OQ-10.
  ///
  /// Throws [TrackCoreConfigurationException] on every refusal.
  factory TrackCoreClient.serverSideSecret({
    required String secretKey,
    required bool iUnderstandThisKeyMustNeverShipInAnAppBinary,
    Uri? baseUrl,
    TrackCoreHttpAdapter? httpAdapter,
    TrackCoreRetryPolicy? retryPolicy,
    TrackCoreCacheOptions cacheOptions = const TrackCoreCacheOptions(),
    Duration connectTimeout = const Duration(seconds: 5),
    Duration readTimeout = const Duration(seconds: 10),
    void Function(TrackCoreResponseMeta)? onResponse,
  }) {
    final key = TrackCoreApiKey.parse(secretKey);
    guardSecretKey(
      key: key,
      surface: currentRuntimeSurface,
      acknowledgedServerSideOnly:
          iUnderstandThisKeyMustNeverShipInAnAppBinary,
    ).enforce();
    return TrackCoreClient._build(
      key: key,
      baseUrl: baseUrl,
      httpAdapter: httpAdapter,
      retryPolicy: retryPolicy,
      cacheOptions: cacheOptions,
      connectTimeout: connectTimeout,
      readTimeout: readTimeout,
      onResponse: onResponse,
    );
  }

  static TrackCoreClient _build({
    required TrackCoreApiKey key,
    required Uri? baseUrl,
    required TrackCoreHttpAdapter? httpAdapter,
    required TrackCoreRetryPolicy? retryPolicy,
    required TrackCoreCacheOptions cacheOptions,
    required Duration connectTimeout,
    required Duration readTimeout,
    required void Function(TrackCoreResponseMeta)? onResponse,
  }) {
    final root = baseUrl ?? defaultTrackCoreBaseUrl;
    if (!root.isScheme('https') && !_isLocal(root)) {
      throw TrackCoreConfigurationException(
        'baseUrl must be https. A credential sent over http is readable by '
        'anything on the path. Got: ${root.scheme}://${root.host}',
      );
    }
    final cache = TrackCoreEtagCache(cacheOptions);
    final transport = TrackCoreTransport(
      baseUrl: root,
      apiKey: key,
      adapter: httpAdapter ?? createDefaultHttpAdapter(),
      retryPolicy: retryPolicy ?? TrackCoreRetryPolicy(),
      cache: cache,
      userAgent: 'trackcore-dart/$trackCoreSdkVersion',
      connectTimeout: connectTimeout,
      readTimeout: readTimeout,
      onResponse: onResponse,
    );
    return TrackCoreClient._(transport, cache);
  }

  // A plain-http localhost base URL is allowed so that a developer can run
  // against the service on their own machine without a certificate. Nothing
  // else is: PF-K8 is not negotiable over the public internet.
  static bool _isLocal(Uri uri) =>
      uri.host == 'localhost' ||
      uri.host == '127.0.0.1' ||
      uri.host == '::1' ||
      uri.host == '10.0.2.2'; // the Android emulator's view of the host

  final TrackCoreTransport _transport;
  final TrackCoreEtagCache _cache;

  /// The HTTP layer, for a request the client does not wrap and for
  /// `TrackCore.instance`'s session renewer.
  TrackCoreTransport get transport => _transport;

  /// Whether the client was built with a secret or a publishable key.
  TrackCoreKeyKind get keyKind => _transport.apiKey.kind;
  var _closed = false;

  /// Foods: `search`, `get`, `batch`.
  final TrackCoreFoodsApi foods;

  /// Barcode lookup. There is no camera method on this object.
  final TrackCoreBarcodeApi barcode;

  /// Label extraction. Pass photo bytes. Capture lives in `trackcore_label`.
  final TrackCoreLabelApi label;

  /// Food and fridge photos. Pass photo bytes. Capture lives in `trackcore_label`.
  final TrackCoreImageApi image;

  /// Speech or text, searched as ten foods. Pass a recording or a transcript.
  final TrackCoreNlpApi nlp;

  /// The capability catalogue: `capabilities.list()`.
  final TrackCoreCapabilitiesApi capabilities;

  /// Which features are on and off for this app: `features.list()`.
  final TrackCoreFeaturesApi features;

  /// One end user's food log (T-096 … T-105).
  ///
  /// Every call needs an end user: [setUser] where a secret key is safe, or
  /// [setSession] on a device. Without one the server answers
  /// `403 user_scope_violation`.
  final TrackCoreDiaryApi diary;

  /// The end user's own custom foods and recipes.
  ///
  /// A custom food is an ordinary food: it comes back in the same shape as a
  /// provider one and [foods] resolves it by id (DM-F6), so it is loggable
  /// through [diary] exactly like anything else.
  final TrackCoreOwnFoodApi ownFoods;

  /// BMR and TDEE (T-102).
  ///
  /// Returns real energy-expenditure figures; the daily targets themselves are
  /// the customer's own numbers and come back null. Set them with
  /// `diary.setGoal`.
  final TrackCoreNutritionApi nutrition;

  /// The end user's nutrition profile: sex, date of birth, height, activity
  /// level, goal direction and target weight. Needs an end user, like [diary].
  final TrackCoreProfileApi profile;

  /// Weight, water, steps and the other health values, encrypted at rest.
  ///
  /// Needs an end user, the `health.sync` entitlement and a Data Processing
  /// Agreement on file. Reads no platform health store: pass values the app
  /// already has. Named apart from [health], the liveness probe.
  final TrackCoreHealthApi healthData;

  /// Minting end-user session tokens (T-126).
  ///
  /// **Server-side only.** It needs a secret key, which on a device means
  /// `TrackCoreClient.serverSideSecret` — a constructor that will not compile
  /// without acknowledging that the key must never ship in an app binary. A
  /// publishable-key client cannot mint a token, by design: one that could
  /// would be able to mint one for anybody.
  final TrackCoreAuthApi auth;

  /// Erasing an end user (PF-T5).
  ///
  /// **Server-side only.** It needs a secret key, so it belongs in the code
  /// path that handles "delete my account". Every row TrackCore holds for that
  /// person goes, and the receipt counts them per table.
  final TrackCoreUsersApi users;

  /// The revalidating response cache (SDK-O4).
  ///
  /// Exposed so a customer's UI can report its depth and so a "pull to refresh"
  /// can [TrackCoreEtagCache.clear] it. It is **not** offline storage: see that
  /// class's documentation.
  TrackCoreEtagCache get cache => _cache;

  /// Which environment this client's key belongs to (PF-K5).
  TrackCoreEnvironment get environment => _transport.apiKey.environment;

  /// Sets the end-user session token this client carries (T-126).
  ///
  /// The device half of the credential. Minted by **your own backend** with
  /// `auth.createSession` and a secret key, then handed here:
  ///
  /// ```dart
  /// final client = TrackCoreClient.publishable(apiKey: publishableKey);
  /// client.setSession(tokenFromYourBackend);
  /// final day = await client.diary.day('2026-11-04');
  /// ```
  ///
  /// The token already says who the end user is, so [setUser] is unnecessary
  /// alongside it — and naming a *different* end user is
  /// `403 user_scope_violation`.
  ///
  /// On `401 session_expired`, fetch a fresh token and call this again. The SDK
  /// cannot refresh for you: it has no route to your backend, and a device that
  /// could mint its own replacement would defeat the point.
  void setSession(String sessionToken) {
    _transport.sessionToken = sessionToken;
  }

  /// Clears the session token. The client is then scoped to no end user.
  void clearSession() {
    _transport.sessionToken = null;
  }

  /// The session token currently carried, or null.
  String? get sessionToken => _transport.sessionToken;

  /// Attributes every subsequent call to one of **your** end users.
  ///
  /// TrackCore does not want to own your user ids (D-012, DM-T3). Pass the id
  /// you already have — a Firebase UID, a database row id, an email — and the
  /// gateway creates its own `app_user` against it on first use, keyed
  /// `unique (customer_id, external_id)`. Nothing else is needed to provision
  /// a user: there is no "create user" call, and the id you pass is the only
  /// one the API ever speaks back to you (PF-T3).
  ///
  /// ```dart
  /// // wherever your app learns who is signed in
  /// client.setUser(FirebaseAuth.instance.currentUser!.uid);
  /// // …and at sign-out
  /// client.clearUser();
  /// ```
  ///
  /// This is a local assignment: **no network call**, nothing awaited. From
  /// here on every request this client makes carries
  /// `X-External-Id: <externalId>` — food reads, photo posts, the revalidating
  /// `304` reads and the health probe alike, because the header is added in
  /// the transport rather than per method. Calling it again switches user;
  /// [clearUser] stops sending it at all.
  ///
  /// Throws [TrackCoreValidationException] with
  /// [TrackCoreErrorCode.invalidRequest], without sending anything, when the
  /// id is one the gateway would refuse: padded with whitespace, empty, over
  /// 255 runes, or carrying anything outside printable ASCII. The message says
  /// which. [TrackCoreExternalId] documents each rule and why the ASCII one is
  /// this SDK's own; the short version is that a header value is written as
  /// Latin-1, so a non-ASCII id would reach the server as different bytes and
  /// provision a *different* end user. A refused id leaves the previous one in
  /// place, so a bad call cannot silently sign your user out.
  ///
  /// The response [cache] is **not** cleared on a switch, and does not need to
  /// be: everything this SDK caches is catalogue data, identical for every end
  /// user. Nothing user-scoped is stored on the device at all.
  void setUser(String externalId) => _transport.externalId = externalId;

  /// Stops attributing calls to an end user — this is sign-out.
  ///
  /// After this the `X-External-Id` header is **absent**, not blank. The
  /// gateway cannot tell those two apart — it reads an absent header and a
  /// present-but-blank one as the same empty value, and both mean "provision
  /// nobody" rather than being an error — so omitting it is simply the
  /// unambiguous way to say so on the wire, and the form that stays correct if
  /// the blank case is ever tightened. Safe to call when no user was ever set.
  void clearUser() => _transport.externalId = null;

  /// The end user calls are currently attributed to, or `null` when none is
  /// set.
  ///
  /// Exactly the string passed to [setUser] — TrackCore's own `app_user` id is
  /// internal and never leaves the server (PF-T3, DM-T2). Named for the thing
  /// it holds, and named the same in the JavaScript and React Native SDKs
  /// (SDK-C9).
  String? get externalId => _transport.externalId;

  /// Reads the service's liveness probe.
  ///
  /// Liveness only — it deliberately does not test the upstream provider, so a
  /// healthy answer here does not promise a successful food read.
  Future<ProbeOk> health() async {
    final result = await _transport.get('/healthz');
    return ProbeOk.fromJson(result.body);
  }

  /// Releases the connection pool and empties the cache.
  ///
  /// Safe to call more than once. In a Flutter widget, call it from
  /// `dispose()`; a client that outlives its screen keeps sockets open.
  void close() {
    if (_closed) return;
    _closed = true;
    _cache.clear();
    _transport.close();
  }
}
