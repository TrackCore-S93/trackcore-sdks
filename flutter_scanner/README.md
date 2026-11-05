# trackcore_scanner

Optional Flutter camera for TrackCore barcode lookup. The core `trackcore`
package does not depend on this one.

`camera` ^0.12.2 opens the camera and streams frames. Those frames are decoded
with ML Kit, limited to UPC-A, UPC-E, EAN-8 and EAN-13.

```dart
final session = TrackCoreScanSession();
final pending = session.scanAndLookup(client);

// In the widget tree:
TrackCoreBarcodeScanner(session: session);
```

A miss from the server is a result. A missing declaration or a denial fails
the session with `camera_permission_missing` or `camera_permission_denied`.

## Installation

```yaml
dependencies:
  trackcore_scanner:
    git:
      url: https://github.com/TrackCore-S93/trackcore-sdk-flutter.git
      path: flutter_scanner
```

The core `trackcore` package comes with it. If the app also lists `trackcore`
directly, use the same `git:` block with `path: flutter` and the same `ref`
(or no `ref` on both).

## iOS

`camera` asks for both keys. This scanner does not record audio (`enableAudio`
is false); the microphone sentence is there because the plugin's own setup
lists it.

```xml
<key>NSCameraUsageDescription</key>
<string>Scan a food barcode.</string>
<key>NSMicrophoneUsageDescription</key>
<string>The camera plugin requires this key.</string>
```

## Android

```xml
<uses-permission android:name="android.permission.CAMERA" />
```
