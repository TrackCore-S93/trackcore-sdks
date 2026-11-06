/// `DELETE /v1/users/{external_id}` — erasing an end user (PF-T5).
library;

import 'dart:typed_data';

import '../auth/external_id.dart';
import '../http/transport.dart';
import '../models/diary.dart';

/// The end-user erasure surface.
///
/// Reached through `TrackCoreClient.users`; not constructed directly.
///
/// ## This is a server-side call
///
/// It requires a **secret key**, so it belongs in the customer's own backend,
/// in the code path that handles "delete my account". A device cannot call it,
/// by design: the most destructive thing the API can do to one person's data
/// must not be reachable with a credential that ships inside an app binary.
///
/// ## What it deletes
///
/// Every row TrackCore holds for that end user — diary entries and their
/// snapshots, meals, days, goals, favourites, recents, custom foods and
/// recipes, owned snapshot blobs, health data, sessions — and the end user
/// record itself, in one transaction. The receipt says how many rows went from
/// each table; every table in the server's erasure registry appears, zero
/// included, so "nothing there" is distinguishable from an uncovered table.
///
/// ## Idempotent
///
/// Calling it again for someone already erased returns the **original**
/// receipt with `replayed` true. An id this account has never named and never
/// erased is `404 user_not_found`, the one place that code is used.
///
/// ## Not a diary delete
///
/// `diary.deleteEntry` and friends are "I did not eat that". This is the GDPR
/// erasure. The id is sent in the path, not as `X-External-Id`, so the call
/// does not depend on `setUser` and does not provision the user it is about
/// to delete.
final class TrackCoreUsersApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreUsersApi(this._transport);

  final TrackCoreTransport _transport;

  /// Erases one end user and everything stored for them.
  ///
  /// [externalId] is checked by the same rule as `setUser` — trimmed, 1 to 255
  /// runes, printable ASCII — and a bad one throws
  /// `TrackCoreValidationException` before any request is made, so a padded id
  /// can never be sent in a path where it would name a different end user
  /// than the unpadded one does.
  Future<ErasureReceipt> delete(String externalId) async {
    final id = TrackCoreExternalId.checked(externalId);
    final result = await _transport.post(
      '/v1/users/${Uri.encodeComponent(id)}',
      method: 'DELETE',
      contentType: 'application/json',
      body: Uint8List(0),
    );
    return ErasureReceipt.fromJson(result.body);
  }
}
