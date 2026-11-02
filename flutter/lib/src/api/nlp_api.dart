import 'dart:convert';
import 'dart:typed_data';

import '../errors/error_code.dart';
import '../errors/exceptions.dart';
import '../http/transport.dart';

/// `POST /v1/nlp`.
///
/// A recording goes to whisper.cpp. The transcript is a catalog search of
/// ten foods. Pass bytes the app already recorded, or pass the text itself.
final class TrackCoreNlpApi {
  /// Creates the NLP API over the client's transport.
  const TrackCoreNlpApi(this._transport);

  final TrackCoreTransport _transport;

  /// Searches [text]. whisper.cpp is not called.
  Future<Map<String, Object?>> search(String text) async {
    final result = await _transport.post(
      '/v1/nlp',
      body: Uint8List.fromList(utf8.encode(jsonEncode({'text': text}))),
      contentType: 'application/json',
      readTimeout: const Duration(seconds: 20),
      deadline: const Duration(seconds: 25),
    );
    return _read(result);
  }

  /// Sends a recording. whisper.cpp transcribes it, then the text is searched.
  Future<Map<String, Object?>> fromSpeech(
    Uint8List bytes, {
    String filename = 'speech.wav',
    String contentType = 'audio/wav',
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
      readTimeout: const Duration(seconds: 30),
      deadline: const Duration(seconds: 35),
    );
    return _read(result);
  }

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
