/// Where a sync remembers how far it got.
library;

/// Remembers, per end user and type, the time the last sync read up to.
///
/// The default keeps it in memory, so the first sync after the app starts
/// reads the whole look-back window again. That is safe, because TrackCore
/// stores a record once however often it is sent, and it costs a longer first
/// sync. To keep the time across launches, implement this over whatever the
/// app already stores small values in and pass it to `TrackCoreHealthSync`.
abstract interface class HealthSyncCursorStore {
  /// The time the last sync of [type] for [externalId] read up to, or null.
  Future<DateTime?> read(String externalId, String type);

  /// Remembers that a sync of [type] for [externalId] read up to [syncedTo].
  Future<void> write(String externalId, String type, DateTime syncedTo);
}

/// Keeps the times in memory, for as long as the app runs.
final class InMemoryHealthSyncCursorStore implements HealthSyncCursorStore {
  final Map<String, DateTime> _times = <String, DateTime>{};

  @override
  Future<DateTime?> read(String externalId, String type) async => _times['$externalId|$type'];

  @override
  Future<void> write(String externalId, String type, DateTime syncedTo) async {
    _times['$externalId|$type'] = syncedTo;
  }
}
