/// `POST /v1/auth/session` — minting end-user session tokens (T-126).
library;

import 'dart:convert';
import 'dart:typed_data';

import '../http/transport.dart';
import '../json/tc_json.dart';
import '../models/diary.dart';

/// The session surface.
///
/// Reached through `TrackCoreClient.auth`; not constructed directly.
///
/// ## This is a server-side call
///
/// It requires a **secret key**, so it belongs in the customer's own backend. A
/// device cannot call it: if a device could mint its own session token it could
/// mint one for any end user, which is the hole the token closes.
///
/// The flow is:
///
///   1. your backend authenticates your user however it already does
///   2. your backend calls [createSession] with its secret key and that user's id
///   3. your backend hands the token to the device
///   4. the device's client carries a publishable key plus the token
///      (`setSession`), and can then reach only that user's diary
///
/// A token for user A used against user B is `403 user_scope_violation`, and an
/// expired or revoked one is `401 session_expired` — which a device should
/// treat as "ask the backend for a fresh one".
final class TrackCoreAuthApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreAuthApi(this._transport);

  final TrackCoreTransport _transport;

  /// Mints a session token for one end user.
  ///
  /// [ttlSeconds] defaults to one hour and may be at most 24 hours. A longer
  /// one is refused rather than clamped: silently handing back a shorter-lived
  /// token than the one you asked for puts an expiry you did not plan for into
  /// a device.
  ///
  /// **The token is opaque.** It is not a JWT and carries nothing to decode —
  /// the response states the end user and the expiry explicitly instead. That
  /// is a deliberate departure from an earlier design note and is still subject
  /// to change.
  Future<SessionToken> createSession({
    required String externalId,
    int? ttlSeconds,
  }) async {
    final result = await _transport.post(
      '/v1/auth/session',
      contentType: 'application/json',
      body: Uint8List.fromList(utf8.encode(TcJson.encode(<String, Object?>{
        'external_id': externalId,
        if (ttlSeconds != null) 'ttl_seconds': ttlSeconds,
      }))),
    );
    return SessionToken.fromJson(result.body);
  }
}
