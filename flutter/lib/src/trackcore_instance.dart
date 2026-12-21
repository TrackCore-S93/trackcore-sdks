/// `TrackCore.instance`: one client for the whole app, held by the SDK.
///
/// ```dart
/// await TrackCore.instance.configure(apiKey: 'tc_pk_live_…', baseUrl: '…');  // once, at start
/// await TrackCore.instance.initialize(user.uid);                            // on sign-in
/// await TrackCore.instance.diary.log(…);                                    // anywhere
/// await TrackCore.instance.signOut();                                       // on sign-out
/// ```
///
/// [TrackCore.initialize] names the user once: with a publishable key the SDK
/// mints the session itself and renews it when the server says it expired;
/// with a secret key (a server) it sets the user on every request. The
/// namespaces are the configured [TrackCoreClient]'s.
library;

import 'api/auth_api.dart';
import 'api/barcode_api.dart';
import 'api/capabilities_api.dart';
import 'api/diary_api.dart';
import 'api/features_api.dart';
import 'api/foods_api.dart';
import 'api/health_api.dart';
import 'api/image_api.dart';
import 'api/label_api.dart';
import 'api/nlp_api.dart';
import 'api/nutrition_api.dart';
import 'api/ownfood_api.dart';
import 'api/profile_api.dart';
import 'api/trackcore_client.dart';
import 'api/users_api.dart';
import 'auth/api_key.dart';
import 'auth/external_id.dart';
import 'errors/exceptions.dart';
import 'http/http_adapter.dart';
import 'http/retry_policy.dart';
import 'http/transport.dart';
import 'models/results.dart';

/// The app-wide singleton.
final class TrackCore {
  TrackCore._();

  /// The one instance.
  static final TrackCore instance = TrackCore._();

  TrackCoreClient? _client;
  String? _externalId;
  int _ttlSeconds = 86400;

  /// Creates the client. Calling it again replaces the client and signs out.
  ///
  /// [apiKey] is a publishable key in an app. A secret key is accepted only
  /// where a server runs, with [iUnderstandThisKeyMustNeverShipInAnAppBinary]
  /// set, exactly as `TrackCoreClient.serverSideSecret` requires.
  Future<void> configure({
    required String apiKey,
    required String baseUrl,
    bool iUnderstandThisKeyMustNeverShipInAnAppBinary = false,
    int sessionTtlSeconds = 86400,
    TrackCoreHttpAdapter? httpAdapter,
    TrackCoreRetryPolicy? retryPolicy,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration readTimeout = const Duration(seconds: 10),
    void Function(TrackCoreResponseMeta)? onResponse,
  }) async {
    final key = TrackCoreApiKey.parse(apiKey);
    final root = Uri.parse(baseUrl);
    _client?.close();
    _externalId = null;
    _ttlSeconds = sessionTtlSeconds;
    _client = key.kind == TrackCoreKeyKind.secret
        ? TrackCoreClient.serverSideSecret(
            secretKey: apiKey,
            iUnderstandThisKeyMustNeverShipInAnAppBinary:
                iUnderstandThisKeyMustNeverShipInAnAppBinary,
            baseUrl: root,
            httpAdapter: httpAdapter,
            retryPolicy: retryPolicy,
            connectTimeout: connectTimeout,
            readTimeout: readTimeout,
            onResponse: onResponse,
          )
        : TrackCoreClient.publishable(
            publishableKey: apiKey,
            baseUrl: root,
            httpAdapter: httpAdapter,
            retryPolicy: retryPolicy,
            connectTimeout: connectTimeout,
            readTimeout: readTimeout,
            onResponse: onResponse,
          );
  }

  /// Whether [configure] has run.
  bool get isConfigured => _client != null;

  /// Whether [initialize] has completed for a user.
  bool get isInitialized => _externalId != null;

  /// The user [initialize] was given, or null.
  String? get externalId => _externalId;

  /// Names the user after your own sign-in: a uid, an email, any stable id.
  ///
  /// With a publishable key this mints the session and installs the renewer;
  /// with a secret key it sets the user on every following request.
  Future<void> initialize(String externalId) async {
    final client = _require();
    final id = TrackCoreExternalId.checked(externalId);
    if (client.keyKind == TrackCoreKeyKind.secret) {
      client.clearSession();
      client.setUser(id);
      _externalId = id;
      return;
    }
    final session = await client.auth.createSession(
      externalId: id,
      ttlSeconds: _ttlSeconds,
    );
    client.setSession(session.sessionToken);
    _externalId = id;
    client.transport.onSessionExpired = () async {
      if (_externalId != id) return null;
      final renewed = await client.auth.createSession(
        externalId: id,
        ttlSeconds: _ttlSeconds,
      );
      return renewed.sessionToken;
    };
  }

  /// Forgets the user. The client stays configured.
  Future<void> signOut() async {
    final client = _client;
    if (client == null) return;
    client.transport.onSessionExpired = null;
    client.clearSession();
    client.clearUser();
    _externalId = null;
  }

  /// The configured client, for anything the namespaces below do not cover.
  TrackCoreClient get client => _require();

  /// Foods: `search`, `get`, `batch`.
  TrackCoreFoodsApi get foods => _require().foods;

  /// Barcode lookup.
  TrackCoreBarcodeApi get barcode => _require().barcode;

  /// The user's food log. Needs [initialize].
  TrackCoreDiaryApi get diary => _scoped().diary;

  /// The user's custom foods and recipes. Needs [initialize].
  TrackCoreOwnFoodApi get ownFoods => _scoped().ownFoods;

  /// The user's nutrition profile. Needs [initialize].
  TrackCoreProfileApi get profile => _scoped().profile;

  /// The user's health values. Needs [initialize].
  TrackCoreHealthApi get healthData => _scoped().healthData;

  /// BMR and TDEE.
  TrackCoreNutritionApi get nutrition => _require().nutrition;

  /// Label extraction.
  TrackCoreLabelApi get label => _require().label;

  /// Food and fridge photos.
  TrackCoreImageApi get image => _require().image;

  /// Speech or text into a meal.
  TrackCoreNlpApi get nlp => _require().nlp;

  /// The capability catalogue.
  TrackCoreCapabilitiesApi get capabilities => _require().capabilities;

  /// Which features are on and off for this app.
  TrackCoreFeaturesApi get features => _require().features;

  /// Session minting, for a server-side configuration.
  TrackCoreAuthApi get auth => _require().auth;

  /// End-user erasure, for a server-side configuration.
  TrackCoreUsersApi get users => _require().users;

  /// `GET /healthz`.
  Future<ProbeOk> health() => _require().health();

  TrackCoreClient _require() {
    final client = _client;
    if (client == null) {
      throw const TrackCoreConfigurationException(
        'Call await TrackCore.instance.configure(apiKey: …, baseUrl: …) before using the SDK.',
      );
    }
    return client;
  }

  TrackCoreClient _scoped() {
    final client = _require();
    if (_externalId == null) {
      throw const TrackCoreConfigurationException(
        'Call await TrackCore.instance.initialize(userId) after sign-in before reading or writing a user\'s data.',
      );
    }
    return client;
  }
}
