import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import '../http/transport.dart';
import '../models/results.dart';

/// `GET /v1/foods/barcode/{code}`.
///
/// Lookup only. Opening a camera is `package:trackcore_scanner`, which depends
/// on `camera` ^0.12.2. This class has no `scan` method, because a method that
/// exists only to throw is how a customer finds the gap in production.
final class TrackCoreBarcodeApi {
  /// Creates the barcode API over the client's transport.
  const TrackCoreBarcodeApi(this._transport);

  final TrackCoreTransport _transport;

  /// Resolves [code] on the server.
  ///
  /// A miss returns a [BarcodeLookup] with `status: not_found` and a null
  /// food. It does not throw. A code the server rejects throws
  /// [TrackCoreApiException] with [TrackCoreErrorCode.invalidBarcode], and no
  /// provider was contacted.
  Future<BarcodeLookup> lookup(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      throw const TrackCoreValidationException(
        'barcode must not be empty.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'barcode',
      );
    }
    final result = await _transport.get(
      '/v1/foods/barcode/${Uri.encodeComponent(trimmed)}',
    );
    return BarcodeLookup.fromJson(result.body);
  }
}
