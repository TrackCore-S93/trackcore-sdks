# @trackcore/react-native-scanner

Optional React Native camera for TrackCore barcode lookup. The core
`@trackcore/react-native` package does not depend on this one.

The camera is `react-native-camera-kit`. It decodes the barcode. This package
asks it for UPC-A, UPC-E, EAN-8 and EAN-13, and it does not emit the same
digits again for two seconds.

```tsx
const session = new BarcodeScanSession();
const pending = session.scanAndLookup(client);
return <TrackCoreBarcodeScanner session={session} />;
```

A miss from the server is a result. A missing declaration is
`camera_permission_missing`. A denial is `camera_permission_denied`, and
`canReprompt` says whether the OS will ask again.

## Installation

The package is not on the npm registry. Both it and the core are installed
from the tarball on their release; this package has no build step, so its
tarball is its source. Shown with npm; `bun add`, `pnpm add` and `yarn add` take
the same arguments, except that yarn 2 and later want the package name in
front of the tarball URL (`@trackcore/react-native@https://…`):

```sh
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/react-native-v0.14.0/trackcore-react-native-0.14.0.tgz
npm install https://github.com/TrackCore-S93/trackcore-sdks/releases/download/react-native-scanner-v0.1.0/trackcore-react-native-scanner-0.1.0.tgz
npm install react-native-camera-kit
```

`@trackcore/react-native` and `react-native-camera-kit` are peer dependencies.
The core is marked optional only so that npm does not look for it on the
registry, where it is not published; install it from its release first, as
above.
The camera is native code, so adding it needs a development build (it does not
run in Expo Go). The package ships TypeScript source, which Metro compiles.


```xml
<key>NSCameraUsageDescription</key>
<string>Scan a food barcode.</string>
```

## Android

```xml
<uses-permission android:name="android.permission.CAMERA" />
```
