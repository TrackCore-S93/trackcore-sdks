/// Surface detection on the web.
library;

import 'runtime_surface.dart';

/// Reports [TrackCoreRuntimeSurface.web].
///
/// This file is only ever compiled in when `dart.library.js_interop` is
/// available, so there is nothing to decide.
TrackCoreRuntimeSurface detectSurface() => TrackCoreRuntimeSurface.web;
