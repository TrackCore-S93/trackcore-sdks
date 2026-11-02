/// TrackCore barcode camera for Flutter.
///
/// This package is optional. The core `trackcore` package does not depend on
/// it, so an app that only looks food up by name links no camera plugin.
///
/// ```dart
/// final session = TrackCoreScanSession();
/// final lookup = session.scanAndLookup(client);
///
/// // In the tree:
/// TrackCoreBarcodeScanner(session: session);
/// ```
///
/// `camera` ^0.12.2 opens the device camera and streams frames. It does not
/// decode barcodes, so frames are read by ML Kit, limited to UPC-A, UPC-E,
/// EAN-8 and EAN-13.
///
/// ## Declarations the host app adds
///
/// iOS `Info.plist`:
///
/// ```xml
/// <key>NSCameraUsageDescription</key>
/// <string>Scan a food barcode.</string>
/// <key>NSMicrophoneUsageDescription</key>
/// <string>The camera plugin requires this key. Audio is not recorded.</string>
/// ```
///
/// Android `AndroidManifest.xml`:
///
/// ```xml
/// <uses-permission android:name="android.permission.CAMERA" />
/// ```
///
/// A missing declaration is `camera_permission_missing`. A denial is
/// `camera_permission_denied`, and `canReprompt` says whether the OS will ask
/// again.
library;

export 'src/scan_logic.dart'
    show
        ScanDebounce,
        ScannedBarcode,
        TrackCoreScanErrorCode,
        TrackCoreScanException,
        permissionException,
        productFormat;
export 'src/scanner_view.dart' show TrackCoreBarcodeScanner;
export 'src/session.dart' show TrackCoreScanSession;
