/// `GET /v1/capabilities` — the capability catalogue (PF-A2, T-040).
library;

import '../http/transport.dart';
import '../models/results.dart';

/// The capabilities surface.
///
/// Reached through `TrackCoreClient.capabilities`; not constructed directly.
/// A namespace rather than a bare method so the name matches the other SDKs'
/// `capabilities.list()` (SDK-C9) and so the tenant-scoped
/// `GET /v1/entitlements` (PF-E4, T-045) has somewhere to land when it is
/// built — the catalogue is the product's price list, entitlements are what a
/// customer holds, and they are different endpoints.
final class TrackCoreCapabilitiesApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreCapabilitiesApi(this._transport);

  final TrackCoreTransport _transport;

  /// Reads the whole catalogue.
  ///
  /// Every capability is listed, "coming soon" ones included and marked
  /// `selectable: false` — PF-A2 requires them *visible* and *not selectable*,
  /// and omitting them would satisfy neither half.
  ///
  /// Build a feature list from this rather than hard-coding one: it is the
  /// product's price list and it changes without an app release.
  ///
  /// This is the one endpoint that is behind a credential today. The food
  /// routes are served on loopback with no auth until T-064 puts them behind
  /// the gateway.
  Future<CapabilityCatalogue> list() async {
    final result = await _transport.get('/v1/capabilities');
    return CapabilityCatalogue.fromJson(result.body);
  }
}
