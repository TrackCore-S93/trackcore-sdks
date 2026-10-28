/// The one failure the exact JSON layer can raise.
library;

/// Thrown when a document is not well-formed JSON, or carries a number this
/// SDK refuses to represent.
///
/// This is an internal boundary failure. The public surface converts it into a
/// `TrackCoreProtocolException` so a caller never has to catch two things for
/// one cause.
class TcJsonException implements Exception {
  /// Creates an exception describing one parse failure.
  const TcJsonException(this.message, [this.offset]);

  /// What went wrong. Never contains response content beyond a short, elided
  /// token — a malformed body may be an upstream error page and must not be
  /// surfaced verbatim (PF-X3).
  final String message;

  /// The character offset in the document where parsing stopped, if known.
  final int? offset;

  @override
  String toString() => offset == null
      ? 'TcJsonException: $message'
      : 'TcJsonException: $message (at offset $offset)';
}
