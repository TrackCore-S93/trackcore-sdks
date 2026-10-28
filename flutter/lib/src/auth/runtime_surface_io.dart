/// Surface detection on a `dart:io` platform.
library;

import 'dart:io' show Platform;

import 'runtime_surface.dart';

/// Reports the surface for a native build.
///
/// Android, iOS and Fuchsia are [TrackCoreRuntimeSurface.mobile]; everything
/// else `dart:io` can run on is [TrackCoreRuntimeSurface.desktop].
TrackCoreRuntimeSurface detectSurface() {
  if (Platform.isAndroid || Platform.isIOS || Platform.isFuchsia) {
    return TrackCoreRuntimeSurface.mobile;
  }
  return TrackCoreRuntimeSurface.desktop;
}
