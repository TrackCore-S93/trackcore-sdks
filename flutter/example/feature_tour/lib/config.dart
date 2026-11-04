import 'package:trackcore/trackcore.dart';

/// How this harness is pointed at a gateway, and which credential it carries.
///
/// ## Two ways in, and only one of them is how a real app works
///
/// A shipped Flutter app carries a **publishable key plus a session token** its
/// own backend minted. That is [Mode.device], and it is the flow worth
/// believing: a publishable key alone cannot read one end user's diary, and the
/// SDK will not even construct with a secret key in an app binary.
///
/// This harness also offers [Mode.backend], which uses a secret key through
/// `TrackCoreClient.serverSideSecret`. That is **not** how an app should be
/// built. It exists here because a harness has to be able to mint a session
/// token to demonstrate the device flow, and because running every check
/// without standing up a backend first is the point of a harness. The UI says
/// so wherever it is selected.
enum Mode {
  /// Secret key. Development harness only — never an app you ship.
  backend,

  /// Publishable key plus a session token. What a real app carries.
  device,
}

/// The harness's settings.
class Config {
  /// Creates a configuration.
  const Config({
    required this.baseUrl,
    required this.mode,
    required this.secretKey,
    required this.publishableKey,
    required this.sessionToken,
    required this.externalId,
    required this.timezone,
  });

  /// The defaults, which assume a gateway on the host machine.
  ///
  /// `10.0.2.2` is the host as seen from an Android emulator; an iOS simulator
  /// shares the host's loopback, so `127.0.0.1` works there. Both are wrong on
  /// a physical device, which needs the machine's LAN address.
  factory Config.initial() => const Config(
        baseUrl: 'http://127.0.0.1:9824',
        mode: Mode.backend,
        secretKey: '',
        publishableKey: '',
        sessionToken: '',
        externalId: 'tour_user',
        timezone: 'Europe/London',
      );

  /// Gateway origin.
  final String baseUrl;

  /// Which credential to build a client from.
  final Mode mode;

  /// `tc_sk_…`. Used only in [Mode.backend].
  final String secretKey;

  /// `tc_pk_…`. Used in [Mode.device].
  final String publishableKey;

  /// `tc_st_…`, minted by a backend. Used in [Mode.device].
  final String sessionToken;

  /// The customer's own id for the end user (D-012).
  final String externalId;

  /// IANA zone, which decides what "today" means for this end user.
  final String timezone;

  /// Returns a copy with the named fields replaced.
  Config copyWith({
    String? baseUrl,
    Mode? mode,
    String? secretKey,
    String? publishableKey,
    String? sessionToken,
    String? externalId,
    String? timezone,
  }) =>
      Config(
        baseUrl: baseUrl ?? this.baseUrl,
        mode: mode ?? this.mode,
        secretKey: secretKey ?? this.secretKey,
        publishableKey: publishableKey ?? this.publishableKey,
        sessionToken: sessionToken ?? this.sessionToken,
        externalId: externalId ?? this.externalId,
        timezone: timezone ?? this.timezone,
      );

  /// Why a client cannot be built yet, or null when one can.
  String? get blocker {
    if (Uri.tryParse(baseUrl)?.hasScheme != true) {
      return 'Base URL needs a scheme, e.g. http://127.0.0.1:9824';
    }
    switch (mode) {
      case Mode.backend:
        if (!secretKey.startsWith('tc_sk_')) return 'A secret key starts tc_sk_';
      case Mode.device:
        if (!publishableKey.startsWith('tc_pk_')) {
          return 'A publishable key starts tc_pk_';
        }
        if (!sessionToken.startsWith('tc_st_')) {
          return 'A session token starts tc_st_ — mint one in Session';
        }
    }
    if (externalId.isEmpty) return 'An end-user id is required';
    return null;
  }

  /// Builds a client for this configuration.
  ///
  /// In [Mode.device] the session token is set and `setUser` is **not** called:
  /// the token already says who the end user is, and naming a different one is
  /// `403 user_scope_violation`.
  TrackCoreClient buildClient() {
    final url = Uri.parse(baseUrl);
    switch (mode) {
      case Mode.backend:
        final client = TrackCoreClient.serverSideSecret(
          secretKey: secretKey,
          baseUrl: url,
          // True because this is a harness run from a development machine. In
          // an app you ship there is no honest way to pass this.
          iUnderstandThisKeyMustNeverShipInAnAppBinary: true,
        );
        client.setUser(externalId);
        return client;
      case Mode.device:
        final client = TrackCoreClient.publishable(
          publishableKey: publishableKey,
          baseUrl: url,
        );
        client.setSession(sessionToken);
        return client;
    }
  }
}
