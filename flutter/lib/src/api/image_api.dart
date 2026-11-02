import 'dart:convert';
import 'dart:typed_data';

import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import '../http/transport.dart';

/// `POST /v1/image/food` and `POST /v1/image/fridge`.
///
/// Photo bytes in, FatSecret's recognition out. Opening a camera or a
/// gallery is `package:trackcore_label`. This class has no capture method.
/// `food` requires `ai.food_scan`. `fridge` requires `ai.fridge`.
final class TrackCoreImageApi {
  /// Creates the image API over the client's transport.
  const TrackCoreImageApi(this._transport);

  final TrackCoreTransport _transport;

  /// Sends a meal photo and returns TrackCore foods.
  ///
  /// `status: no_match` means nothing in the photo was recognised. It
  /// does not throw. An empty [bytes] is refused here, before a request.
  Future<Map<String, Object?>> food(
    Uint8List bytes, {
    String filename = 'food.jpg',
    String contentType = 'image/jpeg',
    String? region,
    String? language,
  }) {
    return _recognize(
      '/v1/image/food',
      bytes,
      filename: filename,
      contentType: contentType,
      region: region,
      language: language,
    );
  }

  /// Sends a fridge photo and returns FatSecret's recognition.
  ///
  /// Same result as [food]. The entitlement is `ai.fridge`.
  Future<Map<String, Object?>> fridge(
    Uint8List bytes, {
    String filename = 'fridge.jpg',
    String contentType = 'image/jpeg',
    String? region,
    String? language,
  }) {
    return _recognize(
      '/v1/image/fridge',
      bytes,
      filename: filename,
      contentType: contentType,
      region: region,
      language: language,
    );
  }

  Future<Map<String, Object?>> _recognize(
    String path,
    Uint8List bytes, {
    required String filename,
    required String contentType,
    String? region,
    String? language,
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
    final query = <String, String>{};
    if (region != null && region.isNotEmpty) query['region'] = region;
    if (language != null && language.isNotEmpty) query['language'] = language;
    final result = await _transport.post(
      path,
      body: packed.body,
      contentType: packed.contentType,
      query: query.isEmpty ? null : query,
      readTimeout: const Duration(seconds: 20),
      deadline: const Duration(seconds: 25),
    );
    final body = result.body;
    if (body['status'] is! String || body['result_kind'] is! String || body['items'] is! List) {
      throw TrackCoreProtocolException(
        "TrackCore's image response did not contain foods.",
        httpStatus: result.meta.statusCode,
        requestId: result.meta.requestId,
      );
    }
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
  const boundary = 'trackcore-image';
  final safeName = filename.replaceAll(RegExp(r'[\r\n"]'), '').trim();
  final name = safeName.isEmpty ? 'food.jpg' : safeName;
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
