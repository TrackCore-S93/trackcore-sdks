/// `GET /v1/features`: which features are on and off for the app.
library;

import '../http/transport.dart';
import '../models/results.dart';

/// The features surface.
///
/// Reached through `TrackCore.instance.features`; not constructed directly.
final class TrackCoreFeaturesApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreFeaturesApi(this._transport);

  final TrackCoreTransport _transport;

  /// Reads every feature TrackCore sells, each on or off for this app.
  ///
  /// A feature is off when the customer does not hold it, when the app's
  /// creator switched it off in the TrackCore dashboard, or when it needs a
  /// Data Processing Agreement and none is on file. `Feature.reason` says
  /// which.
  ///
  /// ```dart
  /// final features = await TrackCore.instance.features.list();
  /// if (features.isOn('ai.label')) showLabelScanner();
  /// ```
  ///
  /// A switch made in the dashboard shows here within a minute, which is
  /// also when calls to the feature start being refused. So read it again
  /// when the app comes back to the front, and still handle
  /// `entitlement_required` on a call.
  Future<FeatureList> list() async {
    final result = await _transport.get('/v1/features');
    return FeatureList.fromJson(result.body);
  }
}
