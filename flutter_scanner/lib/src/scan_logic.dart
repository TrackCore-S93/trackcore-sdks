import 'package:trackcore/trackcore.dart';

/// A barcode the camera decoded.
///
/// [format] is one of the four product symbologies the lookup route accepts.
/// QR and every other symbology are dropped before a value of this type exists.
final class ScannedBarcode {
  /// Creates a decoded product barcode.
  const ScannedBarcode({required this.code, required this.format});

  /// The digits, as the detector read them.
  final String code;

  /// The symbology those digits were read as.
  final BarcodeFormat format;

  @override
  bool operator ==(Object other) =>
      other is ScannedBarcode && other.code == code && other.format == format;

  @override
  int get hashCode => Object.hash(code, format);
}

/// Why a scan failed before a code was read.
enum TrackCoreScanErrorCode {
  /// The host app has not declared camera permission.
  ///
  /// iOS: `NSCameraUsageDescription` is absent from `Info.plist`. Android: the
  /// merged manifest has no `android.permission.CAMERA`.
  cameraPermissionMissing('camera_permission_missing'),

  /// The end user denied camera access, or the OS will not show the prompt.
  cameraPermissionDenied('camera_permission_denied'),

  /// This device has no usable camera, or scanning was asked for off iOS and
  /// Android.
  cameraUnavailable('camera_unavailable');

  /// Creates a code with its wire [name].
  const TrackCoreScanErrorCode(this.name);

  /// The stable name a caller switches on.
  final String name;
}

/// A scan that stopped before a barcode was read.
final class TrackCoreScanException implements Exception {
  /// Creates a scan failure.
  const TrackCoreScanException({
    required this.code,
    required this.message,
    required this.canReprompt,
  });

  /// Which failure this is.
  final TrackCoreScanErrorCode code;

  /// What to show. This is TrackCore's sentence, not an OS dialog string.
  final String message;

  /// Whether the OS will show the permission prompt again.
  ///
  /// `false` after a permanent denial, a restricted account, or a missing
  /// declaration. `true` when a later request can still raise the dialog.
  final bool canReprompt;

  @override
  String toString() => 'TrackCoreScanException(${code.name}): $message';
}

/// Maps a `camera` plugin failure onto the two permission errors.
///
/// Returns null when [code] is not a permission failure, so the caller can
/// surface that as [TrackCoreScanErrorCode.cameraUnavailable] instead of
/// pretending the user denied a prompt that never existed.
TrackCoreScanException? permissionException(String code, String description) {
  final text = description.toLowerCase();
  final missingDeclaration = text.contains('nscamerausagedescription') ||
      text.contains('info.plist') ||
      text.contains('privacy-sensitive') ||
      (text.contains('manifest') && text.contains('camera'));
  if (missingDeclaration) {
    return const TrackCoreScanException(
      code: TrackCoreScanErrorCode.cameraPermissionMissing,
      message:
          'The app has not declared camera permission. Add NSCameraUsageDescription on iOS and android.permission.CAMERA on Android.',
      canReprompt: false,
    );
  }
  switch (code) {
    case 'CameraAccessDenied':
      return const TrackCoreScanException(
        code: TrackCoreScanErrorCode.cameraPermissionDenied,
        message: 'Camera access was denied.',
        canReprompt: true,
      );
    case 'CameraAccessDeniedWithoutPrompt':
    case 'CameraAccessRestricted':
      return const TrackCoreScanException(
        code: TrackCoreScanErrorCode.cameraPermissionDenied,
        message: 'Camera access was denied.',
        canReprompt: false,
      );
    default:
      return null;
  }
}

/// The same code is not emitted again until [window] has passed.
///
/// A different code emits immediately. That is barcode.md US-10: holding the
/// camera on one barcode must not flood the stream, and moving to another
/// barcode must not wait out the previous code's window.
final class ScanDebounce {
  /// Creates a debounce. [clock] is injectable so a test does not wait.
  ScanDebounce({
    this.window = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// How long the same digits stay suppressed. Default 2 seconds.
  final Duration window;

  final DateTime Function() _clock;
  String? _code;
  DateTime? _at;

  /// The code to emit, or null when this read is inside the window.
  ScannedBarcode? consider(ScannedBarcode next) {
    final now = _clock();
    if (_code == next.code && _at != null && now.difference(_at!) < window) {
      return null;
    }
    _code = next.code;
    _at = now;
    return next;
  }
}

/// Product symbologies only. QR and the rest return null and are not emitted.
BarcodeFormat? productFormat(String detectorName) {
  switch (detectorName.toLowerCase().replaceAll('-', '').replaceAll('_', '')) {
    case 'upca':
    case 'upceanextension':
      return BarcodeFormat.upcA;
    case 'upce':
      return BarcodeFormat.upcE;
    case 'ean8':
      return BarcodeFormat.ean8;
    case 'ean13':
      return BarcodeFormat.ean13;
    default:
      return null;
  }
}
