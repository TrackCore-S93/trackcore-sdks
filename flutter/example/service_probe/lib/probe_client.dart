import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// One call against the gateway, including the status and the body text.
class ProbeResult {
  /// Creates a finished call.
  const ProbeResult({
    required this.name,
    required this.statusCode,
    required this.body,
    required this.elapsed,
  });

  /// The button the operator pressed.
  final String name;

  /// HTTP status. Zero means the call never got a response.
  final int statusCode;

  /// Pretty JSON when the body parses, otherwise the raw text.
  final String body;

  /// Time from send to the last byte.
  final Duration elapsed;

  /// A one-line summary for the status chip.
  String get headline {
    if (statusCode == 0) return 'no response';
    return '$statusCode  ${elapsed.inMilliseconds} ms';
  }
}

/// Calls the gateway the same way the SDK does, and returns the raw body.
///
/// The Flutter SDK refuses a `tc_sk_` key on a phone and refuses plain http
/// except on loopback. This probe exists so the live VPS can be read anyway.
class ProbeClient {
  /// Creates a client. [apiKey] is sent as `Authorization: Bearer`.
  ProbeClient({required this.baseUrl, required this.apiKey});

  /// Gateway origin, with no path. Example: `https://api.trackcore.app`.
  final String baseUrl;

  /// TrackCore token. Empty is allowed for `/healthz`.
  final String apiKey;

  /// Sends [method] to [path] and returns the response text.
  Future<ProbeResult> send(
    String name,
    String method,
    String path, {
    Uint8List? body,
    String? contentType,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    final root = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$root$path');
    final client = HttpClient();
    final started = DateTime.now();
    try {
      final request = await client.openUrl(method, uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final key = apiKey.trim();
      if (key.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      }
      if (contentType != null) {
        request.headers.set(HttpHeaders.contentTypeHeader, contentType);
      }
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      final response = await request.close().timeout(timeout);
      final text = await response.transform(utf8.decoder).join();
      return ProbeResult(
        name: name,
        statusCode: response.statusCode,
        body: _pretty(text),
        elapsed: DateTime.now().difference(started),
      );
    } on Exception catch (error) {
      return ProbeResult(
        name: name,
        statusCode: 0,
        body: error.toString(),
        elapsed: DateTime.now().difference(started),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// `POST /v1/nlp` with a transcript.
  Future<ProbeResult> nlp(String text) {
    return send(
      'NLP text',
      'POST',
      '/v1/nlp',
      body: Uint8List.fromList(utf8.encode(jsonEncode({'text': text}))),
      contentType: 'application/json',
    );
  }

  /// Multipart photo call used by label, food scan, and fridge.
  Future<ProbeResult> photo(
    String name,
    String path,
    Uint8List bytes, {
    String filename = 'photo.jpg',
    String contentType = 'image/jpeg',
  }) {
    const boundary = 'trackcore-probe';
    final safeName = filename.replaceAll(RegExp(r'[\r\n"]'), '').trim();
    final header = '--$boundary\r\n'
        'Content-Disposition: form-data; name="image"; filename="${safeName.isEmpty ? 'photo.jpg' : safeName}"\r\n'
        'Content-Type: $contentType\r\n'
        '\r\n';
    final builder = BytesBuilder(copy: false)
      ..add(utf8.encode(header))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    return send(
      name,
      'POST',
      path,
      body: builder.toBytes(),
      contentType: 'multipart/form-data; boundary=$boundary',
    );
  }
}

String _pretty(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return '(empty body)';
  try {
    final decoded = jsonDecode(trimmed);
    return const JsonEncoder.withIndent('  ').convert(decoded);
  } on FormatException {
    return text;
  }
}
