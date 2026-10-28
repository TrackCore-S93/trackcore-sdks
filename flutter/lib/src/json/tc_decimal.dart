/// TrackCore's numeric type on the Dart side.
///
/// Every nutrient value in a TrackCore response arrives as a JSON **number**,
/// deliberately: the upstream provider sends `"calories": "72"` and the whole
/// reason this product exists is to return `72`. Dart's `num`/`double` is
/// IEEE-754 binary floating point and cannot represent most decimal fractions
/// exactly, so handing a customer a `double` would reintroduce, in the client,
/// precisely the drift the backend removed — and it compounds across a day's
/// logging.
///
/// See the README section "The decimal decision" for the trade-off.
library;

import 'tc_json_exception.dart';

/// An exact decimal number, carried as the digits the server actually sent.
///
/// A [TcDecimal] stores two things:
///
/// * the **literal** text of the JSON number token (`138.000`, `0.039`,
///   `19.06`), so a value round-trips byte for byte, trailing zeros and all;
/// * an exact `(unscaled, scale)` pair, so two values can be compared and
///   ordered without ever touching a `double`.
///
/// ## There is no arithmetic here, and that is the point
///
/// This type deliberately has **no** `+`, `-`, `*` or `/`. The customer's
/// `grounds` app lost 12 of 19 nutrients when it scaled a portion, because it
/// scaled a hand-written subset of fields in client code. DM-N9/DM-N10 and
/// SDK-C2 forbid client-side nutrition maths outright; a decimal type with
/// operators is an invitation to break that rule one nutrient at a time, so the
/// operators are not offered.
///
/// To change a portion, select a different serving from the food's own serving
/// list — every food read returns every serving (DM-S1), so no arithmetic and
/// no network call is needed for the portions the provider published. Anything
/// else is a server call.
///
/// If you genuinely need a number for a chart or a progress ring, call
/// [toDoubleLossy] — named so that the loss is visible at the call site — or
/// read [unscaled] and [scale] and do exact integer maths yourself.
final class TcDecimal implements Comparable<TcDecimal> {
  TcDecimal._(this._literal, this._unscaled, this._scale);

  /// The JSON number token exactly as it was received.
  final String _literal;

  /// The value as an integer, before the decimal point is applied.
  ///
  /// `138.000` is `(unscaled: 138000, scale: 3)`.
  final BigInt _unscaled;

  final int _scale;

  /// The most fractional digits this type accepts.
  ///
  /// `contracts/openapi.yaml`'s `Decimal` schema: "At most 60 fractional digits
  /// and 120 significant digits."
  static const int maxFractionalDigits = 60;

  /// The most significant digits this type accepts.
  ///
  /// The pair of ceilings exists because `1e2000000000` is a valid JSON number
  /// whose plain decimal form is two gigabytes of text. Rendering one would be
  /// a denial of service against the app, so it is refused at the boundary
  /// rather than after.
  static const int maxSignificantDigits = 120;

  /// Zero, with no fractional digits.
  static final TcDecimal zero = TcDecimal._('0', BigInt.zero, 0);

  /// Parses a JSON number token.
  ///
  /// [literal] must be a complete JSON number as defined by RFC 8259:
  /// an optional `-`, an integer part, an optional fraction and an optional
  /// exponent. A quoted numeral is **not** accepted — `"72"` is the upstream
  /// defect TrackCore exists to remove, and accepting it here would let it back
  /// in through a round trip of our own response.
  ///
  /// Throws [TcJsonException] if [literal] is not a JSON number or if its scale
  /// exceeds [maxFractionalDigits] or [maxSignificantDigits].
  factory TcDecimal.parse(String literal) {
    final parsed = TcDecimal.tryParse(literal);
    if (parsed == null) {
      throw TcJsonException('not a JSON number: ${_elide(literal)}');
    }
    return parsed;
  }

  /// Parses a JSON number token, returning `null` rather than throwing.
  static TcDecimal? tryParse(String literal) {
    final source = literal.trim();
    if (source.isEmpty) return null;

    var i = 0;
    final length = source.length;

    if (source[i] == '-') i++;

    // Integer part: `0`, or a non-zero digit followed by digits. JSON forbids
    // a leading zero (`01`), and so does this.
    final intStart = i;
    if (i >= length || !_isDigit(source.codeUnitAt(i))) return null;
    if (source.codeUnitAt(i) == _zeroCode) {
      i++;
    } else {
      while (i < length && _isDigit(source.codeUnitAt(i))) {
        i++;
      }
    }
    if (i == intStart) return null;
    final intDigits = source.substring(intStart, i);

    var fracDigits = '';
    if (i < length && source[i] == '.') {
      i++;
      final fracStart = i;
      while (i < length && _isDigit(source.codeUnitAt(i))) {
        i++;
      }
      if (i == fracStart) return null; // `1.` is not a JSON number
      fracDigits = source.substring(fracStart, i);
    }

    var exponent = 0;
    if (i < length && (source[i] == 'e' || source[i] == 'E')) {
      i++;
      var expNegative = false;
      if (i < length && (source[i] == '+' || source[i] == '-')) {
        expNegative = source[i] == '-';
        i++;
      }
      final expStart = i;
      while (i < length && _isDigit(source.codeUnitAt(i))) {
        i++;
      }
      if (i == expStart) return null;
      final digits = source.substring(expStart, i);
      // An exponent that cannot fit in an int is already far outside maxScale.
      if (digits.length > 10) return null;
      exponent = int.parse(digits);
      if (expNegative) exponent = -exponent;
    }

    if (i != length) return null; // trailing junk

    // scale = fractional digits, minus the exponent. `1.5e2` is 150, scale 0.
    final scale = fracDigits.length - exponent;
    if (scale > maxFractionalDigits) return null;
    // A negative scale becomes trailing zeros on the unscaled integer, so the
    // significant-digit ceiling is what bounds it.
    if (intDigits.length + fracDigits.length - (scale < 0 ? scale : 0) >
        maxSignificantDigits) {
      return null;
    }

    var unscaled = BigInt.parse('$intDigits$fracDigits');
    var effectiveScale = scale;
    if (effectiveScale < 0) {
      // `1e3` -> unscaled 1000, scale 0. Safe: |scale| <= maxScale.
      unscaled *= _pow10(-effectiveScale);
      effectiveScale = 0;
    }
    if (source.startsWith('-')) unscaled = -unscaled;

    return TcDecimal._(source, unscaled, effectiveScale);
  }

  /// Builds a decimal from an exact `(unscaled, scale)` pair.
  ///
  /// `TcDecimal.fromUnscaled(BigInt.from(138000), 3)` is `138.000`.
  factory TcDecimal.fromUnscaled(BigInt unscaled, int scale) {
    if (scale < 0 || scale > maxFractionalDigits) {
      throw TcJsonException('scale $scale is outside 0..$maxFractionalDigits');
    }
    return TcDecimal._(_render(unscaled, scale), unscaled, scale);
  }

  /// Builds a decimal from an [int]. Exact: an `int` is already an integer.
  factory TcDecimal.fromInt(int value) =>
      TcDecimal._('$value', BigInt.from(value), 0);

  /// The value as an integer, before [scale] is applied.
  BigInt get unscaled => _unscaled;

  /// How many digits of [unscaled] fall to the right of the decimal point.
  int get scale => _scale;

  /// Whether this value has no fractional part once trailing zeros are removed.
  ///
  /// `138.000` is an integer; `19.06` is not.
  bool get isInteger => _normalised().$2 == 0;

  /// Whether this value is exactly zero.
  bool get isZero => _unscaled == BigInt.zero;

  /// Whether this value is below zero.
  bool get isNegative => _unscaled.isNegative;

  /// This value as a [BigInt], if [isInteger].
  ///
  /// Returns `null` otherwise, rather than rounding — rounding here would be a
  /// silent loss of exactly the kind this type exists to prevent.
  BigInt? toBigIntExact() {
    final (unscaled, scale) = _normalised();
    return scale == 0 ? unscaled : null;
  }

  /// This value as a `double`.
  ///
  /// **Lossy, by construction.** `0.039` has no exact IEEE-754 representation,
  /// so the result is the nearest `double` and is no longer the number the
  /// server sent. Use it for a chart axis, a progress ring or a font size —
  /// never to compute, store, re-send or display a nutrient total. The name is
  /// long so that the loss is visible in review.
  double toDoubleLossy() => double.parse(_literal);

  /// The JSON number token exactly as received, byte for byte.
  ///
  /// `TcDecimal.parse('138.000').toString()` is `'138.000'`, not `'138'` and
  /// not `'138.0'`. Trailing zeros are a statement about precision that the
  /// provider made and TrackCore preserved; dropping them here would make the
  /// SDK disagree with the response it was handed, and with the ETag computed
  /// over it.
  @override
  String toString() => _literal;

  /// The shortest exact rendering of this value, trailing zeros removed.
  ///
  /// `138.000` becomes `138`; `19.06` is unchanged. Use this when displaying a
  /// number to a person; use [toString] when fidelity to the response matters.
  String toPlainString() {
    final (unscaled, scale) = _normalised();
    return _render(unscaled, scale);
  }

  /// Equality is by **value**, not by literal.
  ///
  /// `138.000` equals `138`. Use [hasSameLiteral] when the exact digits matter,
  /// for example when asserting that a response round-tripped unchanged.
  @override
  bool operator ==(Object other) =>
      other is TcDecimal && compareTo(other) == 0;

  @override
  int get hashCode {
    final (unscaled, scale) = _normalised();
    return Object.hash(unscaled, scale);
  }

  /// Whether [other] carries the identical JSON token, trailing zeros included.
  bool hasSameLiteral(TcDecimal other) => _literal == other._literal;

  @override
  int compareTo(TcDecimal other) {
    if (_scale == other._scale) return _unscaled.compareTo(other._unscaled);
    final target = _scale > other._scale ? _scale : other._scale;
    final left = _unscaled * _pow10(target - _scale);
    final right = other._unscaled * _pow10(target - other._scale);
    return left.compareTo(right);
  }

  (BigInt, int) _normalised() {
    var unscaled = _unscaled;
    var scale = _scale;
    final ten = BigInt.from(10);
    while (scale > 0 && unscaled != BigInt.zero && unscaled % ten == BigInt.zero) {
      unscaled = unscaled ~/ ten;
      scale--;
    }
    if (unscaled == BigInt.zero) scale = 0;
    return (unscaled, scale);
  }

  static String _render(BigInt unscaled, int scale) {
    if (scale == 0) return unscaled.toString();
    final negative = unscaled.isNegative;
    var digits = unscaled.abs().toString();
    if (digits.length <= scale) {
      digits = digits.padLeft(scale + 1, '0');
    }
    final cut = digits.length - scale;
    final rendered = '${digits.substring(0, cut)}.${digits.substring(cut)}';
    return negative ? '-$rendered' : rendered;
  }

  static final Map<int, BigInt> _powers = <int, BigInt>{};

  static BigInt _pow10(int exponent) =>
      _powers[exponent] ??= BigInt.from(10).pow(exponent);

  static const int _zeroCode = 0x30;
  static const int _nineCode = 0x39;

  static bool _isDigit(int codeUnit) =>
      codeUnit >= _zeroCode && codeUnit <= _nineCode;

  static String _elide(String value) =>
      value.length <= 32 ? value : '${value.substring(0, 32)}…';
}
