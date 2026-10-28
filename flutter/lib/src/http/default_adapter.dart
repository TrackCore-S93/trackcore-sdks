/// Picks the default HTTP adapter for whatever platform this is.
library;

import 'default_adapter_io.dart'
    if (dart.library.js_interop) 'default_adapter_web.dart' as impl;
import 'http_adapter.dart';

/// Builds the adapter the client uses when the caller supplies none.
///
/// `dart:io` `HttpClient` on native, the browser's `fetch` on the web. Pass
/// your own [TrackCoreHttpAdapter] to `TrackCoreClient` to replace it.
TrackCoreHttpAdapter createDefaultHttpAdapter() => impl.createDefaultAdapter();
