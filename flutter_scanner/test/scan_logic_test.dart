import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trackcore/trackcore.dart';
import 'package:trackcore_scanner/src/frame.dart';
import 'package:trackcore_scanner/trackcore_scanner.dart';

void main() {
  test('the same code is suppressed inside the window and a new code is not',
      () {
    var now = DateTime.utc(2026, 10, 30, 12);
    final debounce = ScanDebounce(
      window: const Duration(seconds: 2),
      clock: () => now,
    );
    const cola = ScannedBarcode(code: '3017624010701', format: BarcodeFormat.ean13);
    const other = ScannedBarcode(code: '96385074', format: BarcodeFormat.ean8);

    expect(debounce.consider(cola), cola);
    now = now.add(const Duration(milliseconds: 500));
    expect(debounce.consider(cola), isNull);
    expect(debounce.consider(other), other);
    now = now.add(const Duration(seconds: 2));
    expect(debounce.consider(other), other);
  });

  test('only product symbologies are kept', () {
    expect(productFormat('ean-13'), BarcodeFormat.ean13);
    expect(productFormat('upc_a'), BarcodeFormat.upcA);
    expect(productFormat('upcE'), BarcodeFormat.upcE);
    expect(productFormat('ean8'), BarcodeFormat.ean8);
    expect(productFormat('qr'), isNull);
    expect(productFormat('qrCode'), isNull);
    expect(productFormat('code128'), isNull);
  });

  test('a denied prompt can be asked again and a blocked one cannot', () {
    final denied = permissionException('CameraAccessDenied', 'denied');
    expect(denied?.code, TrackCoreScanErrorCode.cameraPermissionDenied);
    expect(denied?.canReprompt, isTrue);

    final blocked = permissionException(
      'CameraAccessDeniedWithoutPrompt',
      'blocked',
    );
    expect(blocked?.canReprompt, isFalse);

    final missing = permissionException(
      'CameraAccessDenied',
      'This app has crashed because it attempted to access privacy-sensitive data without a usage description. The app\'s Info.plist must contain an NSCameraUsageDescription key.',
    );
    expect(missing?.code, TrackCoreScanErrorCode.cameraPermissionMissing);
    expect(missing?.canReprompt, isFalse);

    expect(permissionException('CameraNotReadable', 'busy'), isNull);
  });

  test('yuv420 planes pack into nv21 with the chroma order ML Kit expects', () {
    final packed = yuv420ToNv21(
      y: Uint8List.fromList(<int>[1, 2, 3, 4]),
      u: Uint8List.fromList(<int>[5]),
      v: Uint8List.fromList(<int>[6]),
      width: 2,
      height: 2,
      yRowStride: 2,
      uvRowStride: 1,
      uvPixelStride: 1,
    );
    expect(packed, <int>[1, 2, 3, 4, 6, 5]);
  });
}
