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
///
/// An item's `status` is `matched`, `default_serving`, `no_amount`,
/// `no_serving` or `no_match`. `no_amount` is a food found with an amount of
/// zero or less ("0 cookies"): `quantity` carries the number as said, and
/// `serving_id`, `consumed_quantity` and `consumed_nutrition` are null. There
/// is nothing to log; show the food and let the user put an amount in.
///
/// **Follow-ups.** To let the user add to a meal or change it by speaking
/// again ("and a banana", "make that two eggs", "remove the chicken breast"),
/// pass what they have said so far as `context`: the previous result's
/// `text`. Only the new recording is transcribed, and `items` is the whole
/// meal after the change. The map then also tells the two apart:
/// `transcript` is the new sentence on its own, `text` is the meal so far
/// with the new sentence after it. Nothing is kept on the server between
/// calls, so pass `context` every time.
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
  ///
  /// [context] is the meal so far, for a follow-up: the previous result's
  /// `text`. [text] is then applied to it and the whole meal is returned. At
  /// most 1000 characters; a longer one is refused by the server with reason
  /// `context_too_long`. Null or blank is a first sentence.
  ///
  /// [locale] is the user's language and country, for example `en-GB`. Food
  /// words are read the way they are used there (British "chips" are fries),
  /// text in another language is understood, and a spoken pint or fluid ounce
  /// is the local one (568 ml in the UK, 473 ml in the US). A language with
  /// an optional country: `en`, `en-GB`, `de_AT`. Anything else is refused
  /// by the server naming `locale`. Null or blank reads the sentence as
  /// written.
  Future<Map<String, Object?>> search(
    String text, {
    String? cookingMethod,
    String? context,
    String? locale,
  }) async {
    final earlier = _context(context);
    final result = await _transport.post(
      '/v1/nlp',
      body: Uint8List.fromList(
        utf8.encode(jsonEncode({'text': text, if (earlier != null) 'context': earlier})),
      ),
      contentType: 'application/json',
      query: _query(cookingMethod, locale),
      readTimeout: const Duration(seconds: 20),
      deadline: const Duration(seconds: 25),
    );
    return _read(result);
  }

  /// Sends a recording. whisper.cpp transcribes it, then the transcript is resolved like [search].
  ///
  /// [context] is the meal so far, for a second recording on the same meal:
  /// the previous result's `text`. One call then returns the new recording's
  /// `transcript`, the combined `text`, and the whole meal in `items`. Null
  /// or blank is a first recording.
  ///
  /// [locale] is the user's language and country, as it is for [search].
  Future<Map<String, Object?>> fromSpeech(
    Uint8List bytes, {
    String filename = 'speech.wav',
    String contentType = 'audio/wav',
    String? cookingMethod,
    String? context,
    String? locale,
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
    final earlier = _context(context);
    final builder = BytesBuilder(copy: false);
    if (earlier != null) {
      // One line of text, so it cannot contain the line that ends a part.
      builder.add(utf8.encode('--$boundary\r\n'
          'Content-Disposition: form-data; name="context"\r\n'
          '\r\n'
          '$earlier\r\n'));
    }
    builder
      ..add(utf8.encode(header))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    final result = await _transport.post(
      '/v1/nlp',
      body: builder.toBytes(),
      contentType: 'multipart/form-data; boundary=$boundary',
      query: _query(cookingMethod, locale),
      readTimeout: const Duration(seconds: 30),
      deadline: const Duration(seconds: 35),
    );
    return _read(result);
  }

  /// The two query parameters. A blank locale is no locale.
  Map<String, String>? _query(String? cookingMethod, String? locale) {
    final where = locale?.trim() ?? '';
    final query = <String, String>{
      if (cookingMethod != null) 'cooking_method': cookingMethod,
      if (where.isNotEmpty) 'locale': where,
    };
    return query.isEmpty ? null : query;
  }

  /// The meal so far as it is sent: one line, runs of whitespace as one
  /// space, which is how the server reads it. Null when there is none.
  static String? _context(String? context) {
    if (context == null) return null;
    final line = context.trim().replaceAll(RegExp(r'\s+'), ' ');
    return line.isEmpty ? null : line;
  }

  Map<String, Object?> _read(TransportResult result) {
    final text = result.body['text'];
    if (text is! String || result.body['results'] is! List) {
      throw TrackCoreProtocolException(
        "TrackCore's NLP response did not contain text and results.",
        httpStatus: result.meta.statusCode,
        requestId: result.meta.requestId,
      );
    }
    // A server from before follow-ups sends no `transcript`. One sentence was
    // said and `text` is it, which is what `transcript` means on a first call.
    if (result.body['transcript'] is String) return result.body;
    return {...result.body, 'transcript': text};
  }
}
