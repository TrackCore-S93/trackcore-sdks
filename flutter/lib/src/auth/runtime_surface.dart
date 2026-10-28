/// Where this code is running, to the extent Dart can tell.
///
/// The only question this answers is the one the secret-key guard needs: *is
/// this binary something an end user can get hold of?*
library;

import 'runtime_surface_io.dart'
    if (dart.library.js_interop) 'runtime_surface_web.dart' as impl;

/// The kind of place the SDK finds itself running in.
enum TrackCoreRuntimeSurface {
  /// A browser, or a Flutter web build. Everything is readable in devtools.
  web,

  /// An Android or iOS binary. Decompilable; a string constant is extractable
  /// in minutes.
  mobile,

  /// A macOS, Windows or Linux binary.
  ///
  /// Dart cannot tell a shipped Flutter desktop app from a server-side Dart
  /// process — both are `dart:io` on a desktop OS. The guard therefore treats
  /// this as "shipped binary unless the caller says otherwise in writing"; see
  /// `TrackCoreClient.serverSideSecret`.
  desktop;

  /// Whether a secret key is extractable from a binary on this surface.
  ///
  /// `true` for [web] and [mobile] unconditionally. [desktop] is `true` as
  /// well — a Flutter desktop app is as shipped as a phone app — which is why
  /// the escape hatch is an explicit argument rather than a platform check.
  bool get shipsToEndUsers => true;

  /// Whether this surface can ever be a server, under any circumstances.
  ///
  /// `false` for [web] and [mobile]. No argument, flag or override makes a
  /// browser or a phone into a server, so the guard refuses there outright.
  bool get couldBeAServer => this == TrackCoreRuntimeSurface.desktop;
}

/// The surface this process is running on.
///
/// Resolved once, at first use.
TrackCoreRuntimeSurface get currentRuntimeSurface => impl.detectSurface();
