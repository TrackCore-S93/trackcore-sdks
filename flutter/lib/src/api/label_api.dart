import 'dart:convert';
import 'dart:typed_data';

import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import '../http/transport.dart';

/// `POST /v1/label`.
///
/// Photo bytes in, the scanner's extraction out. Opening a camera or a
/// gallery is `package:trackcore_label`. This class has no capture method.
final class TrackCoreLabelApi {
  /// Creates the label API over the client's transport.
  const TrackCoreLabelApi(this._transport);

  final TrackCoreTransport _transport;

  /// Sends [bytes] and returns the extraction.
  ///
  /// The map is a TrackCore food. A photo that is not a label comes back
  /// with `food` null and does not throw. An empty [bytes] is refused here,
  /// before a request is sent.
  Future<Map<String, Object?>> extract(
    Uint8List bytes, {
    String filename = 'label.jpg',
    String contentType = 'image/jpeg',
  }) async {
    if (bytes.isEmpty) {
      throw const TrackCoreValidationException(
        'image must not be empty.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'image',
      );
    }
    final packed = _multipartImage(
      bytes: bytes,
      filename: filename,
      contentType: contentType,
    );
    final result = await _transport.post(
      '/v1/label',
      body: packed.body,
      contentType: packed.contentType,
      readTimeout: const Duration(seconds: 30),
      deadline: const Duration(seconds: 35),
    );
    return result.body;
  }
}

final class _MultipartImage {
  const _MultipartImage({required this.body, required this.contentType});

  final Uint8List body;
  final String contentType;
}

_MultipartImage _multipartImage({
  required Uint8List bytes,
  required String filename,
  required String contentType,
}) {
  const boundary = 'trackcore-label';
  final safeName = filename.replaceAll(RegExp(r'[\r\n"]'), '').trim();
  final name = safeName.isEmpty ? 'label.jpg' : safeName;
  final header = '--$boundary\r\n'
      'Content-Disposition: form-data; name="image"; filename="$name"\r\n'
      'Content-Type: $contentType\r\n'
      '\r\n';
  final builder = BytesBuilder(copy: false);
  builder
    ..add(utf8.encode(header))
    ..add(bytes)
    ..add(utf8.encode('\r\n--$boundary--\r\n'));
  return _MultipartImage(
    body: builder.toBytes(),
    contentType: 'multipart/form-data; boundary=$boundary',
  );
}
