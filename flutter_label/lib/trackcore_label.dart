/// Capture a nutrition-label photo and send it to TrackCore.
///
/// ```dart
/// final result = await captureLabel(
///   client: client,
///   source: TrackCoreLabelSource.camera,
/// );
/// ```
///
/// The future is null when the user cancels. A denied camera or photo
/// permission throws `TrackCoreLabelPermissionException`. That exception is
/// the picker's own code. It is not an HTTP error from TrackCore.
///
/// The core SDK does not depend on this package. An app that only searches
/// for food links no picker.
library;

export 'src/capture.dart';
