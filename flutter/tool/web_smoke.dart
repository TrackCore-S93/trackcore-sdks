// A compile target for the web branch of the conditional imports.
//
// `dart analyze` only ever sees the `dart:io` side of
// `lib/src/http/default_adapter.dart` and `lib/src/auth/runtime_surface.dart`,
// so a web-only compile error in `default_adapter_web.dart` would sit there
// until a customer's `flutter build web` found it. This file exists so CI can
// find it instead:
//
//     dart compile js --no-source-maps -o "$(mktemp -d)/out.js" tool/web_smoke.dart
//
// It must print `TrackCoreRuntimeSurface.web`, which also proves the
// conditional import resolved to the web implementation rather than silently
// falling back.

import 'package:trackcore/trackcore.dart';

void main() {
  final client = TrackCoreClient.publishable(
    publishableKey: 'tc_pk_live_${'a' * 40}',
  );
  print(client.environment);
  print(currentRuntimeSurface);
  client.close();
}
