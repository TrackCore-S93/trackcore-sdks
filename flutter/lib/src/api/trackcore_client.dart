/// The entry point: build a client, call a method, get typed data.
library;

import '../auth/api_key.dart';
import '../auth/runtime_surface.dart';
import '../errors/exceptions.dart';
import '../http/default_adapter.dart';
import '../http/etag_cache.dart';
import '../http/http_adapter.dart';
import '../http/retry_policy.dart';
import '../http/transport.dart';
import '../models/results.dart';
import 'barcode_api.dart';
import 'capabilities_api.dart';
import 'foods_api.dart';
import 'image_api.dart';
import 'label_api.dart';
import 'nlp_api.dart';

/// This package's version. Sent in the `User-Agent`.
const String trackCoreSdkVersion = '0.1.0';

/// The default API root.
final Uri defaultTrackCoreBaseUrl = Uri.parse('https://api.trackcore.dev');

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
        capabilities = TrackCoreCapabilitiesApi(_transport);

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

  /// The revalidating response cache (SDK-O4).
  ///
  /// Exposed so a customer's UI can report its depth and so a "pull to refresh"
  /// can [TrackCoreEtagCache.clear] it. It is **not** offline storage: see that
  /// class's documentation.
  TrackCoreEtagCache get cache => _cache;

  /// Which environment this client's key belongs to (PF-K5).
  TrackCoreEnvironment get environment => _transport.apiKey.environment;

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
