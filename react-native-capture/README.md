# @trackcore/react-native-capture

Optional React Native photo capture for TrackCore. Takes or picks a photo of a
nutrition label, a meal or a fridge and sends it through the core
`@trackcore/react-native` client. The core package does not depend on this
one, so an app that never photographs a label links no picker.

The picker is `react-native-image-picker`. This package asks it for one photo,
resizes it to what each route wants, reads the bytes, and calls the core.

```ts
import { captureLabel, captureFood, captureFridge } from "@trackcore/react-native-capture";

const reading = await captureLabel({ client, source: "camera" });
if (reading === null) return;              // the user cancelled
if (reading.food === null) showNotALabel();

const meal = await captureFood({ client, source: "gallery", region: "GB" });
const contents = await captureFridge({ client, source: "camera" });
```

A meal or a fridge photo can carry the user's own note about it. It is
optional and a hint only: it is used where it fits what the photo shows, to
name a food more exactly, to add what a photo cannot show, or to set an
amount. Only the first 500 characters are used. It needs a
`@trackcore/react-native` whose core client sends it, the release after
0.14.0; an older one leaves the note out.

```ts
const meal = await captureFood({
  client,
  source: "camera",
  description: "turkey burger, about 150 g of fries, cooked in butter",
});
```

From 0.2.0 the gallery can hand over several photos, scanned as one meal or
one fridge. It needs `@trackcore/react-native` 0.8.0 or later.

```ts
import { captureFoodPhotos, captureFridgePhotos } from "@trackcore/react-native-capture";

const meal = await captureFoodPhotos({ client, limit: 5, region: "GB" });
if (meal === null) return;                 // the user cancelled
meal.items;                                // every photo's foods, in photo order
meal.failed;                               // how many photos could not be scanned
```

`limit` is how many photos the user may choose, 1 to 10, and 10 by default.
Each photo is its own request and its own metered scan. The gallery is the
only source, because a camera takes one photo at a time.

Each promise resolves with `null` when the user cancels. A denied or
unavailable camera or photo library rejects with
`TrackCorePhotoPermissionError`, whose `code` is the picker's own
(`permission`, `camera_unavailable`, `others`) and not a TrackCore HTTP error
code. A meal or fridge photo that is neither JPEG nor PNG, judged by its bytes,
rejects with `TrackCorePhotoFormatError` before anything is sent.

A label photo is kept up to 2000 pixels on its long side, because the scanner
reads digits and wants about 1200 pixels across the label. A meal or fridge
photo is kept near 512 pixels, which fits the recognition provider's limit.

## Installation

The package ships TypeScript source, which Metro compiles, so there is no
build step. It and the core are installed from the tarball on their release.

```sh
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/react-native-v0.14.0/trackcore-react-native-0.14.0.tgz
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/react-native-capture-v0.2.0/trackcore-react-native-capture-0.2.0.tgz
npm install react-native-image-picker
```

`@trackcore/react-native` and `react-native-image-picker` are peer
dependencies. The core is marked optional only so that npm does not look for
it on the registry, where it is not published; install it from its release
first, as above. The picker is native code, so adding it needs a development
build; it does not run in Expo Go.

## iOS

`react-native-image-picker` needs the camera and photo-library usage strings
in `Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>Photograph a nutrition label.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Choose a photo of a nutrition label.</string>
```

## Android

The camera needs `android.permission.CAMERA` in `AndroidManifest.xml`. The
gallery needs no permission on Android 13 and later, and
`READ_EXTERNAL_STORAGE` before it.

```xml
<uses-permission android:name="android.permission.CAMERA" />
```

## Bringing your own picker

`picker` accepts anything that implements `PhotoPicker`: one `pick(source,
{ maxWidth, quality })` call resolving a `CapturedPhoto` of `bytes`,
`filename` and `contentType`, or `null` on cancel. Use it to route through
`expo-image-picker`, a camera view you already have, or a test double.

## Development

```sh
npm install
npm run typecheck
npm test
```

The tests drive the three calls with a fake picker and a fake client, and the
default picker with fake launch functions. No device is needed.
