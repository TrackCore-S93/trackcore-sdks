# trackcore_label

Optional Flutter label capture for TrackCore. Take a photo of a nutrition
label, or pick one from the gallery, and send it through the core `trackcore`
client. The core package does not depend on this one, so an app that never
reads a label links no picker.

```dart
final result = await captureLabel(
  client: client,
  source: TrackCoreLabelSource.camera,
);
```

The future completes with `null` when the user cancels. A denied camera or
photo permission throws `TrackCoreLabelPermissionException`, which is the
picker's own code and not an HTTP error from TrackCore.

## Installation

```yaml
dependencies:
  trackcore_label:
    git:
      url: https://github.com/TrackCore-S93/trackcore-sdk-flutter.git
      path: flutter_label
```

The core `trackcore` package comes with it. If the app also lists `trackcore`
directly, use the same `git:` block with `path: flutter` and the same `ref`
(or no `ref` on both).

## iOS

`image_picker` needs the camera and photo-library usage strings:

```xml
<key>NSCameraUsageDescription</key>
<string>Photograph a nutrition label.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Choose a photo of a nutrition label.</string>
```

## Android

No manifest entry is required; `image_picker` uses the system picker.
