/// TrackCore API keys, and the rule that a secret one never ships in a binary.
///
/// ## Why this is a type and not a `String`
///
/// Both of the customer's existing apps shipped a secret key inside a mobile
/// binary. A secret key in an app store build is extractable in minutes — it is
/// a string constant in a decompilable archive — and it carries the whole
/// account, every capability and every end user's data. Making that hard to do
/// by accident is one of the reasons this product exists, so the SDK refuses it
/// rather than warning about it.
library;

import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import 'runtime_surface.dart';

/// Which of the two kinds of key this is.
enum TrackCoreKeyKind {
  /// `tc_pk_…` — publishable. Safe in a mobile binary, in a web bundle and in
  /// source control. Scoped to what a client is allowed to do.
  publishable,

  /// `tc_sk_…` — secret. **Server side only.** Shown once at creation and never
  /// again.
  secret,
}

/// Which environment the key belongs to (PF-K5).
enum TrackCoreEnvironment {
  /// `…_test_…` — metered apart, marked in every response.
  test,

  /// `…_live_…` — production.
  live,
}

/// A parsed, validated TrackCore API key.
///
/// Never printed. [toString] redacts, so a key cannot reach a log through an
/// incidental `'$client'` or a crash reporter's object dump (PF-K8, SDK-C7).
final class TrackCoreApiKey {
  const TrackCoreApiKey._(this._value, this.kind, this.environment);

  final String _value;

  /// Publishable or secret.
  final TrackCoreKeyKind kind;

  /// Test or live.
  final TrackCoreEnvironment environment;

  /// The shape of a TrackCore key.
  ///
  /// Mirrors `keys.TokenPattern()` in `services/gateway` exactly. Validating
  /// here means a mistyped key is caught before a credential leaves the device
  /// to be told it was the wrong shape.
  static final RegExp pattern =
      RegExp(r'^tc_(sk|pk)_(live|test)_([0-9A-Za-z]{40,86})$');

  /// Parses [value], or throws [TrackCoreConfigurationException].
  ///
  /// The thrown exception carries [TrackCoreErrorCode.credentialMalformed] —
  /// the same row the gateway would have returned — and never echoes the
  /// rejected value.
  factory TrackCoreApiKey.parse(String value) {
    final trimmed = value.trim();
    final match = pattern.firstMatch(trimmed);
    if (match == null) {
      throw const TrackCoreConfigurationException(
        'The API key is not a TrackCore key. Expected '
        'tc_pk_live_…, tc_pk_test_…, tc_sk_live_… or tc_sk_test_…',
        code: TrackCoreErrorCode.credentialMalformed,
      );
    }
    final kind = match.group(1) == 'sk'
        ? TrackCoreKeyKind.secret
        : TrackCoreKeyKind.publishable;
    final environment = match.group(2) == 'live'
        ? TrackCoreEnvironment.live
        : TrackCoreEnvironment.test;
    return TrackCoreApiKey._(trimmed, kind, environment);
  }

  /// `tc_pk_live`, `tc_sk_test`, and so on. Safe to log.
  String get prefix {
    final kindPart = kind == TrackCoreKeyKind.secret ? 'sk' : 'pk';
    return 'tc_${kindPart}_${environment.name}';
  }

  /// The key itself.
  ///
  /// The single call site in this SDK is the `Authorization` header. Do not
  /// assign the result to anything that outlives the call.
  String reveal() => _value;

  /// Redacted. There is no way to print a key by accident.
  @override
  String toString() => '${prefix}_••••••••';
}

/// The result of asking whether a key may be used from here.
///
/// Returned rather than thrown so that the guard can be unit-tested for every
/// surface without a device, and so that the refusal text lives in one place.
final class SecretKeyGuardDecision {
  const SecretKeyGuardDecision._(this.allowed, this.refusal);

  /// Whether the key may be used.
  final bool allowed;

  /// Why not, when [allowed] is `false`.
  final String? refusal;

  /// Throws a [TrackCoreConfigurationException] when this decision is a refusal.
  void enforce() {
    if (allowed) return;
    throw TrackCoreConfigurationException(
      refusal!,
      code: TrackCoreErrorCode.credentialMalformed,
    );
  }
}

/// Decides whether [key] may be used on [surface].
///
/// The rules, in order:
///
/// 1. A publishable key is always allowed. That is what it is for.
/// 2. A secret key on [TrackCoreRuntimeSurface.web] or
///    [TrackCoreRuntimeSurface.mobile] is **always refused**. There is no flag,
///    option or override: a browser bundle and an app archive are both readable
///    by whoever holds them, so a secret presented from either has already
///    leaked.
/// 3. A secret key on [TrackCoreRuntimeSurface.desktop] is refused *unless*
///    the caller passed [acknowledgedServerSideOnly]. Dart cannot distinguish a
///    shipped Flutter desktop app from a Dart server process, so the distinction
///    has to be made by a human — and the acknowledgement is a named argument
///    that shows up in every diff and code review.
SecretKeyGuardDecision guardSecretKey({
  required TrackCoreApiKey key,
  required TrackCoreRuntimeSurface surface,
  required bool acknowledgedServerSideOnly,
}) {
  if (key.kind == TrackCoreKeyKind.publishable) {
    return const SecretKeyGuardDecision._(true, null);
  }

  if (!surface.couldBeAServer) {
    return SecretKeyGuardDecision._(
      false,
      'A secret key (${key.prefix}_…) cannot be used from a '
      '${surface.name} build. It is extractable from the binary or the '
      'bundle, and it carries your whole account. Use a publishable key '
      '(tc_pk_…) in the app and keep the secret key on your server. '
      'See https://docs.trackcore.dev/keys',
    );
  }

  if (!acknowledgedServerSideOnly) {
    return SecretKeyGuardDecision._(
      false,
      'A secret key (${key.prefix}_…) was passed on a ${surface.name} '
      'platform. The SDK cannot tell a Flutter desktop app from a Dart '
      'server here, so it refuses by default. If this really is server-side '
      'code, call TrackCoreClient.serverSideSecret with '
      'iUnderstandThisKeyMustNeverShipInAnAppBinary: true. If it is an app '
      'you ship to people, use a publishable key instead. '
      'See https://docs.trackcore.dev/keys',
    );
  }

  return const SecretKeyGuardDecision._(true, null);
}
