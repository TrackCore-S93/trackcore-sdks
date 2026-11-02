import 'dart:async';

import 'package:trackcore/trackcore.dart';

import 'scan_logic.dart';

/// The camera session a `TrackCoreBarcodeScanner` writes into.
///
/// [scan] is the stream of decoded product barcodes. [scanAndLookup] waits for
/// the next one and resolves it on the server. The widget is what opens the
/// camera; this object does not.
final class TrackCoreScanSession {
  /// Creates a session. [debounce] defaults to 2 seconds (barcode.md US-10).
  TrackCoreScanSession({
    Duration debounce = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : _debounce = ScanDebounce(window: debounce, clock: clock);

  final ScanDebounce _debounce;
  final StreamController<ScannedBarcode> _codes =
      StreamController<ScannedBarcode>.broadcast();
  TrackCoreScanException? _failure;

  /// Decoded product barcodes. A permission failure arrives as a
  /// [TrackCoreScanException] on this stream.
  ///
  /// Listen before the scanner widget is mounted if the first error must not
  /// be missed. [scanAndLookup] listens for you.
  Stream<ScannedBarcode> scan() async* {
    final failure = _failure;
    if (failure != null) throw failure;
    yield* _codes.stream;
  }

  /// Accepts one detector read. Duplicates inside the debounce window are
  /// dropped. QR codes and empty reads are dropped.
  void add(String code, String detectorFormat) {
    final trimmed = code.trim();
    if (trimmed.isEmpty || _codes.isClosed) return;
    final format = productFormat(detectorFormat);
    if (format == null) return;
    final accepted = _debounce.consider(
      ScannedBarcode(code: trimmed, format: format),
    );
    if (accepted != null) _codes.add(accepted);
  }

  /// Stops the stream with [error]. A later [scan] or [scanAndLookup] throws
  /// the same error.
  void fail(TrackCoreScanException error) {
    _failure = error;
    if (!_codes.isClosed) _codes.addError(error);
  }

  /// The lookup of the next barcode the camera accepts.
  ///
  /// A miss is the returned [BarcodeLookup], not an exception. A permission
  /// failure throws [TrackCoreScanException].
  Future<BarcodeLookup> scanAndLookup(TrackCoreClient client) async {
    final failure = _failure;
    if (failure != null) throw failure;
    final scanned = await _codes.stream.first;
    return client.barcode.lookup(scanned.code);
  }

  /// Closes the stream. The widget's camera is stopped by disposing the widget.
  Future<void> close() => _codes.close();
}
