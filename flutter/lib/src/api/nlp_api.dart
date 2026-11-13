import 'dart:convert';
import 'dart:typed_data';

import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import '../http/transport.dart';

/// `POST /v1/nlp`.
///
/// A recording goes to whisper.cpp; the transcript, or the text passed
/// directly, is split into the foods it names, and each is resolved to a
/// catalogue food, one of its servings and the nutrition for the spoken
/// amount. The map carries `text`, `items` (each with `phrase`, `quantity`,
/// `unit`, `status`, `food`, `serving_id`, `consumed_quantity` and
/// `consumed_nutrition`) and `results`, the matched foods. Pass bytes the app
/// already recorded, or pass the text itself.
final class TrackCoreNlpApi {
  /// Creates the NLP API over the client's transport.
  const TrackCoreNlpApi(this._transport);

  final TrackCoreTransport _transport;

  /// Resolves [text] into items. whisper.cpp is not called.
  ///
  /// [cookingMethod], one of `air_fried`, `boiled`, `deep_fried`, `grilled`,
  /// `mixed` or `not_sure`, steers every item's catalogue search towards the
  /// cooked form and is echoed back as `cooking_method`. Pass the same value
  /// to `diary.log`.
  Future<Map<String, Object?>> search(String text, {String? cookingMethod}) async {
    final result = await _transport.post(
      '/v1/nlp',
      body: Uint8List.fromList(utf8.encode(jsonEncode({'text': text}))),
      contentType: 'application/json',
      query: _query(cookingMethod),
      readTimeout: const Duration(seconds: 20),
      deadline: const Duration(seconds: 25),
    );
    return _read(result);
  }

  /// Sends a recording. whisper.cpp transcribes it, then the transcript is resolved like [search].
  Future<Map<String, Object?>> fromSpeech(
    Uint8List bytes, {
    String filename = 'speech.wav',
    String contentType = 'audio/wav',
    String? cookingMethod,
  }) async {
    if (bytes.isEmpty) {
      throw const TrackCoreValidationException(
        'audio must not be empty.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'audio',
      );
    }
    const boundary = 'trackcore-nlp';
    final safeName = filename.replaceAll(RegExp(r'[\r\n"]'), '').trim();
    final name = safeName.isEmpty ? 'speech.wav' : safeName;
    final header = '--$boundary\r\n'
        'Content-Disposition: form-data; name="audio"; filename="$name"\r\n'
        'Content-Type: $contentType\r\n'
        '\r\n';
    final builder = BytesBuilder(copy: false);
    builder
      ..add(utf8.encode(header))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    final result = await _transport.post(
      '/v1/nlp',
      body: builder.toBytes(),
      contentType: 'multipart/form-data; boundary=$boundary',
      query: _query(cookingMethod),
      readTimeout: const Duration(seconds: 30),
      deadline: const Duration(seconds: 35),
    );
    return _read(result);
  }

  Map<String, String>? _query(String? cookingMethod) =>
      cookingMethod == null ? null : {'cooking_method': cookingMethod};

  Map<String, Object?> _read(TransportResult result) {
    if (result.body['text'] is! String || result.body['results'] is! List) {
      throw TrackCoreProtocolException(
        "TrackCore's NLP response did not contain text and results.",
        httpStatus: result.meta.statusCode,
        requestId: result.meta.requestId,
      );
    }
    return result.body;
  }
}
