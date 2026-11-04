/// Who the end user is: the `X-External-Id` header and the rules it must obey.
///
/// TrackCore's dual-ID model (D-012, DM-T3) is that **you** keep owning your
/// user ids. You pass the id you already have — a Firebase UID, a row id, an
/// email — as `external_id`, and TrackCore creates and keys its own
/// `app_user` row against it, unique per customer. The id is never interpreted
/// and never shown back to you as anything else: the API speaks only your
/// `external_id` (PF-T3).
///
/// Everything here is decided on the device. An id that cannot be stored is
/// refused by `TrackCoreClient.setUser` before a single request carries it, so
/// a mistyped id surfaces at the sign-in that sets it rather than as a `400` on
/// a food search three screens later (T-047).
library;

import '../errors/error_code.dart';
import '../errors/exceptions.dart';

/// The `external_id` rules, mirrored from the gateway.
///
/// The first three are the gateway's own `validExternalID`
/// (`services/gateway/internal/httpx/guard.go`), reproduced exactly so that
/// this SDK and the server never disagree about what an id is:
///
/// * it must already be trimmed — leading or trailing whitespace is a
///   **rejection, not something this SDK quietly fixes**. `" alice"` and
///   `"alice"` are two different rows to a `unique (customer_id, external_id)`
///   index, so trimming on the caller's behalf would move an end user's whole
///   history to a different user the day the stray space stops being typed;
/// * it must not be empty;
/// * it must be at most [maxLength] **runes**. Counted with `runes.length`,
///   not `String.length`: Dart measures a string in UTF-16 code units, so a
///   128-emoji id would read as 256 and be refused although the server, which
///   counts Unicode code points, would have taken it.
///
/// ### The fourth rule is this SDK's own: printable ASCII only
///
/// Dart's HTTP stacks write header values as Latin-1. A rune above `0xFF`
/// throws inside the adapter, and a rune in `0x80`–`0xFF` is worse: it travels
/// as one Latin-1 byte where the caller meant UTF-8, so Go reads back a
/// *different* string and provisions an `app_user` under a corrupted id. The
/// end user then silently owns two accounts and sees neither one's data.
///
/// Refusing loudly at `setUser` beats corrupting quietly at the database, so
/// every rune must be `0x20`–`0x7E`. Firebase UIDs, UUIDs, integer ids and
/// ordinary email addresses are all inside that range; what it excludes is an
/// id built from a person's name in a non-Latin script.
///
/// The durable fix is percent-encoding the header with a matching decode on
/// the gateway. That is a contract change and is not in T-047; until it lands
/// this rule is the honest limit of what the wire can carry.
abstract final class TrackCoreExternalId {
  /// The header the gateway reads, in its canonical spelling.
  ///
  /// Exactly the string the JavaScript and React Native SDKs export as
  /// `EXTERNAL_ID_HEADER` (SDK-C9). One public name, spelled one way, in all
  /// three SDKs: a customer or a fixture comparing them must not find them
  /// disagreeing about the one value that is meant to be shared.
  ///
  /// What goes on the wire is this name **lower-cased**, because
  /// `TrackCoreRawRequest.headers` keys are lower-case by this SDK's own
  /// contract and the default adapters do not re-case them. That is a
  /// difference of presentation and nothing else: HTTP/1.1 header names are
  /// case-insensitive, Go's `net/textproto` canonicalises on read, and HTTP/2
  /// mandates lower case regardless. The transport derives the wire key from
  /// this constant rather than retyping it, and `external_id_test.dart` binds
  /// the two, so neither can drift from the other.
  static const String headerName = 'X-External-Id';

  /// The longest id the gateway stores, in runes.
  static const int maxLength = 255;

  /// The lowest rune a header value may carry: `U+0020`, space.
  static const int minRune = 0x20;

  /// The highest rune a header value may carry: `U+007E`, `~`.
  static const int maxRune = 0x7E;

  // The four slugs below are `TrackCoreValidationException.reason` values and
  // are **shared verbatim with the JavaScript and React Native SDKs**
  // (SDK-C9), where they are that SDK's `ConfigurationError.reason`. Changing
  // a string here is a breaking change in three SDKs at once.
  //
  // JavaScript has a fifth, `external_id_not_a_string`, guarding an untyped
  // caller who passes a number or `undefined`. Dart has four and not five on
  // purpose: `setUser(String)` makes that case unreachable at compile time.
  // Its absence is parity, not an omission.

  /// [checked] refused an id with leading or trailing whitespace.
  static const String reasonUntrimmed = 'external_id_untrimmed';

  /// [checked] refused an empty id.
  static const String reasonEmpty = 'external_id_empty';

  /// [checked] refused an id longer than [maxLength] runes.
  static const String reasonTooLong = 'external_id_too_long';

  /// [checked] refused an id carrying a rune outside [minRune]–[maxRune].
  static const String reasonNotAscii = 'external_id_not_ascii';

  /// Returns [externalId] unchanged, or throws if it is not storable.
  ///
  /// Throws [TrackCoreValidationException] with
  /// [TrackCoreErrorCode.invalidRequest] and field `external_id` — the row the
  /// gateway itself would answer with, decided here so that no request is made
  /// at all. The code stays `invalid_request` for all four refusals, because
  /// that is the one row the gateway has for them and a second code invented
  /// here would make this SDK's exception disagree with the server's envelope
  /// for the same input (SDK-C3).
  ///
  /// Which rule fired is [TrackCoreValidationException.reason] — one of
  /// [reasonUntrimmed], [reasonEmpty], [reasonTooLong] or [reasonNotAscii].
  /// Branch on that, never on the message text:
  ///
  /// ```dart
  /// try {
  ///   client.setUser(field.text);
  /// } on TrackCoreValidationException catch (error) {
  ///   setState(() => hint = switch (error.reason) {
  ///     TrackCoreExternalId.reasonUntrimmed => 'Remove the spaces around it.',
  ///     TrackCoreExternalId.reasonNotAscii => 'Letters, digits and symbols only.',
  ///     _ => 'That is not a usable id.',
  ///   });
  /// }
  /// ```
  ///
  /// The rejected value is never quoted in the message: it is the caller's
  /// data and someone will eventually pass a credential to it (PF-K8).
  static String checked(String externalId) {
    if (externalId != externalId.trim()) {
      throw const TrackCoreValidationException(
        'external_id must not have leading or trailing whitespace. It is '
        'stored exactly as given, so " alice" and "alice" would be two '
        'different end users; trim it yourself if that is what you meant.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'external_id',
        reason: reasonUntrimmed,
      );
    }
    if (externalId.isEmpty) {
      throw const TrackCoreValidationException(
        'external_id must not be empty. Call clearUser() to stop sending one.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'external_id',
        reason: reasonEmpty,
      );
    }
    if (externalId.runes.length > maxLength) {
      throw const TrackCoreValidationException(
        'external_id must be at most $maxLength characters, counted as '
        'Unicode runes.',
        code: TrackCoreErrorCode.invalidRequest,
        field: 'external_id',
        reason: reasonTooLong,
      );
    }
    for (final rune in externalId.runes) {
      if (rune < minRune || rune > maxRune) {
        throw const TrackCoreValidationException(
          'external_id must be printable ASCII (U+0020 to U+007E). A header '
          'value is written as Latin-1, so anything outside that range would '
          'either throw in the HTTP client or reach the server as different '
          'bytes and provision a different end user.',
          code: TrackCoreErrorCode.invalidRequest,
          field: 'external_id',
          reason: reasonNotAscii,
        );
      }
    }
    return externalId;
  }
}
