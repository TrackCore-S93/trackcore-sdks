import 'dart:convert';
import 'dart:typed_data';

import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import '../http/transport.dart';

/// What happened to one photo of a several-photo scan.
final class PhotoScan {
  /// Creates the outcome of one photo.
  const PhotoScan({
    required this.index,
    required this.status,
    required this.items,
    required this.result,
    required this.error,
    this.stackTrace,
  });

  /// The photo's position in the list that was passed in, from 0.
  final int index;

  /// `ok` and `no_match` are the server's own answer for this photo.
  /// `failed` means this photo's request threw; see [error].
  final String status;

  /// The foods recognised in this photo. Empty unless [status] is `ok`.
  final List<Object?> items;

  /// The server's whole answer for this photo, as a single-photo call
  /// returns it. Null when it failed.
  final Map<String, Object?>? result;

  /// What this photo's request threw, normally a `TrackCoreException`. Null
  /// unless [status] is `failed`.
  final Object? error;

  /// Where [error] was thrown.
  final StackTrace? stackTrace;

  /// Whether this photo's request threw.
  bool get failed => status == 'failed';
}

/// Several photos scanned as one meal or one fridge.
///
/// [status], [resultKind] and [items] mean what `status`, `result_kind` and
/// `items` mean on a single-photo result.
final class PhotosRecognition {
  /// Creates the joined result.
  const PhotosRecognition({
    required this.status,
    required this.resultKind,
    required this.items,
    required this.photos,
    required this.failed,
  });

  /// `ok` when any photo had a food in it, `no_match` when none did.
  final String status;

  /// As the server names it.
  final String resultKind;

  /// Every photo's foods, in the order the photos were passed. A food seen
  /// in two photos is in here twice.
  final List<Object?> items;

  /// One entry per photo, in the order they were passed.
  final List<PhotoScan> photos;

  /// How many photos failed. Their entries in [photos] carry the error.
  final int failed;
}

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

  /// The most photos one [foodPhotos] or [fridgePhotos] call takes.
  static const int maxPhotosPerCall = 10;

  /// Scans several photos of one meal and returns them as one result.
  ///
  /// The API takes one photo per request, so each photo is its own
  /// `POST /v1/image/food`: its own timeout, its own retries, and its own
  /// metered scan. Up to [maxPhotosPerCall] photos. Each is sent as JPEG or
  /// PNG by its first bytes.
  ///
  /// One photo failing does not lose the others: it is reported in
  /// [PhotosRecognition.photos] and counted in [PhotosRecognition.failed].
  /// The call throws only when every photo failed (the first photo's
  /// error), or when [photos] is empty or too long.
  ///
  /// [concurrency] is how many photos are being sent at once, 1 to 4. The
  /// server resizes large photos one at a time, so more gains nothing.
  Future<PhotosRecognition> foodPhotos(
    List<Uint8List> photos, {
    String? region,
    String? language,
    int concurrency = 2,
  }) {
    return _recognizeMany('/v1/image/food', 'food', photos, region: region, language: language, concurrency: concurrency);
  }

  /// Scans several photos of one fridge. Same behaviour as [foodPhotos].
  /// The entitlement is `ai.fridge`.
  Future<PhotosRecognition> fridgePhotos(
    List<Uint8List> photos, {
    String? region,
    String? language,
    int concurrency = 2,
  }) {
    return _recognizeMany('/v1/image/fridge', 'fridge', photos, region: region, language: language, concurrency: concurrency);
  }

  Future<PhotosRecognition> _recognizeMany(
    String path,
    String kind,
    List<Uint8List> photos, {
    required String? region,
    required String? language,
    required int concurrency,
  }) async {
    if (photos.isEmpty) {
      throw const TrackCoreValidationException(
        'At least one photo is required.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'photos',
      );
    }
    if (photos.length > maxPhotosPerCall) {
      throw const TrackCoreValidationException(
        'At most $maxPhotosPerCall photos can be scanned in one call.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'photos',
      );
    }
    if (concurrency < 1) {
      throw const TrackCoreValidationException(
        'concurrency must be at least 1.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'concurrency',
      );
    }
    final lanes = [concurrency, 4, photos.length].reduce((a, b) => a < b ? a : b);
    final scans = List<PhotoScan?>.filled(photos.length, null);
    var next = 0;

    Future<void> lane() async {
      while (true) {
        final index = next++;
        if (index >= photos.length) return;
        final bytes = photos[index];
        final png = bytes.length >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4e && bytes[3] == 0x47;
        try {
          final result = await _recognize(
            path,
            bytes,
            filename: '$kind-${index + 1}.${png ? 'png' : 'jpg'}',
            contentType: png ? 'image/png' : 'image/jpeg',
            region: region,
            language: language,
          );
          final items = result['items']! as List<Object?>;
          final matched = result['status'] != 'no_match' && items.isNotEmpty;
          scans[index] = PhotoScan(
            index: index,
            status: matched ? 'ok' : 'no_match',
            items: matched ? items : const [],
            result: result,
            error: null,
          );
        } catch (error, stackTrace) {
          scans[index] = PhotoScan(
            index: index,
            status: 'failed',
            items: const [],
            result: null,
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }

    await Future.wait([for (var i = 0; i < lanes; i++) lane()]);

    final done = [for (final scan in scans) scan!];
    final failures = [for (final scan in done) if (scan.failed) scan];
    if (failures.length == done.length) {
      final first = failures.first;
      Error.throwWithStackTrace(first.error!, first.stackTrace ?? StackTrace.current);
    }
    final items = [for (final scan in done) ...scan.items];
    return PhotosRecognition(
      status: items.isEmpty ? 'no_match' : 'ok',
      resultKind: done.firstWhere((scan) => scan.result != null).result!['result_kind']! as String,
      items: List.unmodifiable(items),
      photos: List.unmodifiable(done),
      failed: failures.length,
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
