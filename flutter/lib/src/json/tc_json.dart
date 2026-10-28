/// An exact JSON codec.
///
/// `dart:convert`'s `jsonDecode` turns every JSON number into a `num` — a
/// `double` for anything with a point — before any reviver or model sees it. By
/// then `138.000` is already `138.0` and `0.039` is already
/// `0.039000000000000000832667268468867405317723751068115234375`. There is no
/// hook that runs earlier, so there is no way to recover the digits the server
/// sent.
///
/// This decoder reads the number **token** out of the source text and hands it
/// to [TcDecimal] intact. Everything else behaves like `jsonDecode`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'tc_decimal.dart';
import 'tc_json_exception.dart';

/// Decodes and encodes JSON without ever routing a number through a `double`.
abstract final class TcJson {
  /// The largest document this decoder will accept, in bytes.
  ///
  /// A response larger than this is refused before it is parsed rather than
  /// after: the parser allocates in proportion to the input, and a hostile or
  /// broken proxy must not be able to exhaust a phone's memory. 32 MiB is far
  /// above the largest real response — a 50-result search page with full
  /// serving lists is well under 1 MiB.
  static const int maxDocumentBytes = 32 * 1024 * 1024;

  /// Decodes UTF-8 [bytes] as JSON.
  ///
  /// Numbers become [TcDecimal]. Objects become insertion-ordered [Map]s, so
  /// the catalogue order the server emits nutrients in survives (it is what
  /// makes the content-derived ETag reliable).
  static Object? decodeBytes(Uint8List bytes) {
    if (bytes.length > maxDocumentBytes) {
      throw TcJsonException(
        'document is ${bytes.length} bytes, over the $maxDocumentBytes-byte ceiling',
      );
    }
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException catch (error) {
      throw TcJsonException('body is not valid UTF-8: ${error.message}');
    }
    return decode(text);
  }

  /// Decodes [source] as JSON.
  static Object? decode(String source) => _Parser(source).parseDocument();

  /// Decodes [source] and requires the result to be a JSON object.
  static Map<String, Object?> decodeObject(String source) {
    final value = decode(source);
    if (value is! Map<String, Object?>) {
      throw const TcJsonException('expected a JSON object at the top level');
    }
    return value;
  }

  /// Encodes [value] as JSON, writing a [TcDecimal] as a bare number literal.
  ///
  /// This is the mirror of [decode]: a value decoded from a response and
  /// re-encoded here produces the same number tokens it arrived with.
  static String encode(Object? value) {
    final buffer = StringBuffer();
    _write(buffer, value);
    return buffer.toString();
  }

  static void _write(StringBuffer out, Object? value) {
    switch (value) {
      case null:
        out.write('null');
      case final TcDecimal decimal:
        // Deliberately not quoted, and deliberately the original token.
        out.write(decimal.toString());
      case final bool flag:
        out.write(flag ? 'true' : 'false');
      case final String text:
        out.write(jsonEncode(text));
      case final int number:
        out.write(number);
      case final Map<String, Object?> map:
        out.write('{');
        var first = true;
        for (final entry in map.entries) {
          if (!first) out.write(',');
          first = false;
          out
            ..write(jsonEncode(entry.key))
            ..write(':');
          _write(out, entry.value);
        }
        out.write('}');
      case final Iterable<Object?> list:
        out.write('[');
        var first = true;
        for (final item in list) {
          if (!first) out.write(',');
          first = false;
          _write(out, item);
        }
        out.write(']');
      case final double _:
        // Reaching here means a double was built somewhere inside the SDK and
        // is about to be sent as a number — the exact defect this codec exists
        // to prevent. Fail loudly rather than emit it.
        throw const TcJsonException(
          'refusing to encode a double; use TcDecimal (DM-N1)',
        );
      default:
        throw TcJsonException('cannot encode ${value.runtimeType}');
    }
  }
}

/// A recursive-descent JSON reader.
///
/// Depth is bounded: a document of 100 000 nested arrays would otherwise
/// overflow the Dart stack, which on a device is a crash rather than an
/// exception.
class _Parser {
  _Parser(this._source);

  final String _source;
  int _index = 0;

  static const int _maxDepth = 256;

  Object? parseDocument() {
    _skipWhitespace();
    final value = _parseValue(0);
    _skipWhitespace();
    if (_index != _source.length) {
      throw TcJsonException('trailing content after the JSON value', _index);
    }
    return value;
  }

  Object? _parseValue(int depth) {
    if (depth > _maxDepth) {
      throw TcJsonException('nesting deeper than $_maxDepth levels', _index);
    }
    if (_index >= _source.length) {
      throw TcJsonException('unexpected end of document', _index);
    }
    switch (_source.codeUnitAt(_index)) {
      case 0x7b: // {
        return _parseObject(depth);
      case 0x5b: // [
        return _parseArray(depth);
      case 0x22: // "
        return _parseString();
      case 0x74: // t
        _expect('true');
        return true;
      case 0x66: // f
        _expect('false');
        return false;
      case 0x6e: // n
        _expect('null');
        return null;
      default:
        return _parseNumber();
    }
  }

  Map<String, Object?> _parseObject(int depth) {
    _index++; // {
    final map = <String, Object?>{};
    _skipWhitespace();
    if (_peek() == 0x7d) {
      _index++;
      return map;
    }
    while (true) {
      _skipWhitespace();
      if (_peek() != 0x22) {
        throw TcJsonException('expected an object key', _index);
      }
      final key = _parseString();
      _skipWhitespace();
      if (_peek() != 0x3a) {
        throw TcJsonException("expected ':' after an object key", _index);
      }
      _index++;
      _skipWhitespace();
      map[key] = _parseValue(depth + 1);
      _skipWhitespace();
      final next = _peek();
      if (next == 0x2c) {
        _index++;
        continue;
      }
      if (next == 0x7d) {
        _index++;
        return map;
      }
      throw TcJsonException("expected ',' or '}' in an object", _index);
    }
  }

  List<Object?> _parseArray(int depth) {
    _index++; // [
    final list = <Object?>[];
    _skipWhitespace();
    if (_peek() == 0x5d) {
      _index++;
      return list;
    }
    while (true) {
      _skipWhitespace();
      list.add(_parseValue(depth + 1));
      _skipWhitespace();
      final next = _peek();
      if (next == 0x2c) {
        _index++;
        continue;
      }
      if (next == 0x5d) {
        _index++;
        return list;
      }
      throw TcJsonException("expected ',' or ']' in an array", _index);
    }
  }

  String _parseString() {
    _index++; // opening quote
    final buffer = StringBuffer();
    var chunkStart = _index;
    while (true) {
      if (_index >= _source.length) {
        throw TcJsonException('unterminated string', _index);
      }
      final unit = _source.codeUnitAt(_index);
      if (unit == 0x22) {
        buffer.write(_source.substring(chunkStart, _index));
        _index++;
        return buffer.toString();
      }
      if (unit == 0x5c) {
        buffer.write(_source.substring(chunkStart, _index));
        _index++;
        buffer.writeCharCode(_parseEscape());
        chunkStart = _index;
        continue;
      }
      if (unit < 0x20) {
        throw TcJsonException(
          'unescaped control character in a string',
          _index,
        );
      }
      _index++;
    }
  }

  int _parseEscape() {
    if (_index >= _source.length) {
      throw TcJsonException('unterminated escape', _index);
    }
    final unit = _source.codeUnitAt(_index);
    _index++;
    switch (unit) {
      case 0x22:
        return 0x22; // "
      case 0x5c:
        return 0x5c; // backslash
      case 0x2f:
        return 0x2f; // /
      case 0x62:
        return 0x08; // b
      case 0x66:
        return 0x0c; // f
      case 0x6e:
        return 0x0a; // n
      case 0x72:
        return 0x0d; // r
      case 0x74:
        return 0x09; // t
      case 0x75: // u
        if (_index + 4 > _source.length) {
          throw TcJsonException('truncated \\u escape', _index);
        }
        final hex = _source.substring(_index, _index + 4);
        final value = int.tryParse(hex, radix: 16);
        if (value == null) {
          throw TcJsonException('malformed \\u escape', _index);
        }
        _index += 4;
        // Surrogate halves are written through as-is; Dart strings are UTF-16,
        // so a well-formed pair reassembles itself.
        return value;
      default:
        throw TcJsonException('unknown escape', _index - 1);
    }
  }

  TcDecimal _parseNumber() {
    final start = _index;
    if (_peek() == 0x2d) _index++; // -
    while (_index < _source.length) {
      final unit = _source.codeUnitAt(_index);
      final isNumberChar = (unit >= 0x30 && unit <= 0x39) || // 0-9
          unit == 0x2e || // .
          unit == 0x65 || // e
          unit == 0x45 || // E
          unit == 0x2b || // +
          unit == 0x2d; // -
      if (!isNumberChar) break;
      _index++;
    }
    final token = _source.substring(start, _index);
    final parsed = TcDecimal.tryParse(token);
    if (parsed == null) {
      throw TcJsonException(
        'not a JSON number: ${token.length <= 32 ? token : '${token.substring(0, 32)}…'}',
        start,
      );
    }
    return parsed;
  }

  void _expect(String literal) {
    if (!_source.startsWith(literal, _index)) {
      throw TcJsonException('expected $literal', _index);
    }
    _index += literal.length;
  }

  int _peek() => _index < _source.length ? _source.codeUnitAt(_index) : -1;

  void _skipWhitespace() {
    while (_index < _source.length) {
      final unit = _source.codeUnitAt(_index);
      if (unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d) {
        _index++;
        continue;
      }
      return;
    }
  }
}
