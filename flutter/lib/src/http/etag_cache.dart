/// `ETag` / `If-None-Match` revalidation — the only caching in scope (SDK-O4).
///
/// ## Why this exists at all
///
/// `grounds` ships a Hive cache for food reads that is **disabled in code**,
/// because the API it was written against gave it no staleness signal and the
/// team could not tell a stale row from a current one (DM-F5). TrackCore
/// returns a strong content-derived `ETag` on every food read and answers
/// `If-None-Match` with `304`, so the staleness question has an answer and the
/// cache can stay on.
///
/// ## What this is not
///
/// It is **not** an offline store. There is no mutation log, no replay queue
/// and no client-side scaling — the developer settled that on 2026-10-23:
/// portion edits require the network and clients never do their own arithmetic.
/// A 304 saves bytes and battery on a read the device could have made anyway;
/// it does not make the SDK work on a plane, and nothing here pretends it does.
library;

/// One revalidatable entry.
final class TrackCoreCacheEntry {
  /// Creates an entry.
  const TrackCoreCacheEntry({
    required this.etag,
    required this.body,
    required this.storedAt,
    required this.requestId,
  });

  /// The validator to send back as `If-None-Match`.
  final String etag;

  /// The decoded response body, exactly as the SDK parsed it.
  final Map<String, Object?> body;

  /// When this entry was stored or last revalidated.
  final DateTime storedAt;

  /// The `X-Request-Id` of the response that produced it.
  final String? requestId;
}

/// How the client's revalidating cache behaves.
final class TrackCoreCacheOptions {
  /// Creates cache options.
  const TrackCoreCacheOptions({
    this.maxEntries = 256,
    this.ttl = const Duration(minutes: 15),
    this.enabled = true,
  });

  /// A cache that does nothing.
  const TrackCoreCacheOptions.disabled()
      : maxEntries = 0,
        ttl = Duration.zero,
        enabled = false;

  /// The published size cap. Least-recently-used entries are evicted first.
  final int maxEntries;

  /// The published freshness window.
  ///
  /// Inside it a cached body is returned without any network call. Outside it
  /// the entry is **revalidated**, not dropped: that round trip is usually a
  /// `304` with no body, which is the point of holding the ETag.
  final Duration ttl;

  /// Whether the cache runs at all.
  final bool enabled;
}

/// A bounded, in-memory, least-recently-used cache of revalidatable responses.
///
/// In memory only. Nothing is written to disk: a food snapshot is a third
/// party's data under TrackCore's licence, and persisting it silently on a
/// customer's device is a decision for the customer, not a default.
final class TrackCoreEtagCache {
  /// Creates a cache with the given [options].
  TrackCoreEtagCache(this.options);

  /// How this cache behaves.
  final TrackCoreCacheOptions options;

  // A LinkedHashMap preserves insertion order, which is what makes the
  // least-recently-used eviction below a two-line operation.
  final Map<String, TrackCoreCacheEntry> _entries = {};

  /// How many entries are held. Exposed so a customer's UI can show it.
  int get length => _entries.length;

  /// The entry for [key], moved to most-recently-used, or `null`.
  TrackCoreCacheEntry? read(String key) {
    if (!options.enabled) return null;
    final entry = _entries.remove(key);
    if (entry == null) return null;
    _entries[key] = entry;
    return entry;
  }

  /// Whether [entry] is inside the freshness window and may be served without
  /// a network call.
  bool isFresh(TrackCoreCacheEntry entry, {DateTime? now}) {
    if (!options.enabled || options.ttl == Duration.zero) return false;
    final age = (now ?? DateTime.now()).difference(entry.storedAt);
    return !age.isNegative && age < options.ttl;
  }

  /// Stores or replaces the entry for [key], evicting if the cap is reached.
  void write(String key, TrackCoreCacheEntry entry) {
    if (!options.enabled || options.maxEntries <= 0) return;
    _entries.remove(key);
    _entries[key] = entry;
    while (_entries.length > options.maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// Marks [key] as revalidated now, after a `304`.
  void touch(String key, {String? requestId, DateTime? now}) {
    final entry = _entries.remove(key);
    if (entry == null) return;
    _entries[key] = TrackCoreCacheEntry(
      etag: entry.etag,
      body: entry.body,
      storedAt: now ?? DateTime.now(),
      requestId: requestId ?? entry.requestId,
    );
  }

  /// Removes one entry.
  void evict(String key) => _entries.remove(key);

  /// Removes every entry.
  void clear() => _entries.clear();
}
