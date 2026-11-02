import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart'
    as mlkit;

import 'frame.dart';
import 'scan_logic.dart';
import 'session.dart';

/// The camera preview. Mount it, and [session] emits what it reads.
///
/// The customer does not construct a [CameraController]. This widget does,
/// on the back camera, and decodes UPC-A, UPC-E, EAN-8 and EAN-13. QR codes
/// are ignored.
///
/// Declare camera permission in the host app before this is built. The copy
/// is the app's, so this package cannot put it in the plist for you:
///
/// ```xml
/// <key>NSCameraUsageDescription</key>
/// <string>Scan a food barcode.</string>
/// <key>NSMicrophoneUsageDescription</key>
/// <string>The camera plugin requires this key. Audio is not recorded.</string>
/// ```
///
/// ```xml
/// <uses-permission android:name="android.permission.CAMERA" />
/// ```
///
/// A missing declaration fails the session with
/// [TrackCoreScanErrorCode.cameraPermissionMissing]. A denial fails it with
/// [TrackCoreScanErrorCode.cameraPermissionDenied].
class TrackCoreBarcodeScanner extends StatefulWidget {
  /// Creates a scanner that writes into [session].
  const TrackCoreBarcodeScanner({required this.session, super.key});

  /// Where decoded barcodes and permission failures are delivered.
  final TrackCoreScanSession session;

  @override
  State<TrackCoreBarcodeScanner> createState() =>
      _TrackCoreBarcodeScannerState();
}

class _TrackCoreBarcodeScannerState extends State<TrackCoreBarcodeScanner>
    with WidgetsBindingObserver {
  CameraController? _controller;
  late final mlkit.BarcodeScanner _reader = mlkit.BarcodeScanner(
    formats: const <mlkit.BarcodeFormat>[
      mlkit.BarcodeFormat.upca,
      mlkit.BarcodeFormat.upce,
      mlkit.BarcodeFormat.ean8,
      mlkit.BarcodeFormat.ean13,
    ],
  );
  var _busy = false;
  var _open = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      _controller = null;
      _open = false;
      unawaited(controller.dispose());
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed) {
      _openCamera();
    }
  }

  Future<void> _openCamera() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      widget.session.fail(
        const TrackCoreScanException(
          code: TrackCoreScanErrorCode.cameraUnavailable,
          message: 'Barcode scanning runs on iOS and Android.',
          canReprompt: false,
        ),
      );
      return;
    }
    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        widget.session.fail(
          const TrackCoreScanException(
            code: TrackCoreScanErrorCode.cameraUnavailable,
            message: 'This device has no camera.',
            canReprompt: false,
          ),
        );
        return;
      }
      var back = cameras.first;
      for (final camera in cameras) {
        if (camera.lensDirection == CameraLensDirection.back) {
          back = camera;
          break;
        }
      }
      final controller = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      _controller = controller;
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      await controller.startImageStream(_onFrame);
      setState(() => _open = true);
    } on CameraException catch (error) {
      final mapped = permissionException(error.code, error.description ?? '');
      widget.session.fail(
        mapped ??
            TrackCoreScanException(
              code: TrackCoreScanErrorCode.cameraUnavailable,
              message: 'The camera could not be opened.',
              canReprompt: false,
            ),
      );
    }
  }

  void _onFrame(CameraImage image) {
    if (_busy) return;
    _busy = true;
    _read(image).whenComplete(() => _busy = false);
  }

  Future<void> _read(CameraImage image) async {
    final input = _inputImage(image);
    if (input == null) return;
    final found = await _reader.processImage(input);
    for (final barcode in found) {
      final value = barcode.rawValue ?? barcode.displayValue;
      if (value == null) continue;
      widget.session.add(value, barcode.format.name);
    }
  }

  mlkit.InputImage? _inputImage(CameraImage image) {
    final controller = _controller;
    if (controller == null) return null;
    final rotation = _rotation(controller);
    if (rotation == null) return null;

    if (image.planes.length == 1) {
      final plane = image.planes.first;
      final format = Platform.isAndroid
          ? mlkit.InputImageFormat.nv21
          : mlkit.InputImageFormat.bgra8888;
      return mlkit.InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: mlkit.InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: format,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
    }

    if (!Platform.isAndroid || image.planes.length < 3) return null;
    final y = image.planes[0];
    final u = image.planes[1];
    final v = image.planes[2];
    final bytes = yuv420ToNv21(
      y: y.bytes,
      u: u.bytes,
      v: v.bytes,
      width: image.width,
      height: image.height,
      yRowStride: y.bytesPerRow,
      uvRowStride: u.bytesPerRow,
      uvPixelStride: u.bytesPerPixel ?? 1,
    );
    return mlkit.InputImage.fromBytes(
      bytes: bytes,
      metadata: mlkit.InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: mlkit.InputImageFormat.nv21,
        bytesPerRow: image.width,
      ),
    );
  }

  mlkit.InputImageRotation? _rotation(CameraController controller) {
    final sensor = controller.description.sensorOrientation;
    if (Platform.isIOS) {
      return mlkit.InputImageRotationValue.fromRawValue(sensor);
    }
    const turns = <DeviceOrientation, int>{
      DeviceOrientation.portraitUp: 0,
      DeviceOrientation.landscapeLeft: 90,
      DeviceOrientation.portraitDown: 180,
      DeviceOrientation.landscapeRight: 270,
    };
    final compensation = turns[controller.value.deviceOrientation];
    if (compensation == null) return null;
    final degrees = controller.description.lensDirection ==
            CameraLensDirection.front
        ? (sensor + compensation) % 360
        : (sensor - compensation + 360) % 360;
    return mlkit.InputImageRotationValue.fromRawValue(degrees);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      unawaited(controller.dispose());
    }
    unawaited(_reader.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (!_open || controller == null || !controller.value.isInitialized) {
      return const SizedBox.expand();
    }
    return CameraPreview(controller);
  }
}
