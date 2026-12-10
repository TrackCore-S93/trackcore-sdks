/// `/v1/health/records` and `/v1/health/daily` — weight, water, steps,
/// workouts, sleep and the other health values an end user logs or syncs.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../http/transport.dart';
import '../json/tc_decimal.dart';
import '../json/tc_json.dart';
import '../models/health.dart';

/// One record to log.
final class HealthRecordInput {
  /// Creates a record of one value.
  const HealthRecordInput({
    required this.type,
    required TcDecimal this.value,
    this.startAt,
    this.unit,
    this.endAt,
    this.timezone,
    this.recordId,
    this.source,
    this.recordedAt,
  })  : workout = null,
        sleep = null;

  /// Creates a workout. It takes no value: the server works out the minutes
  /// it lasted from [startAt] and [endAt], which are both required.
  const HealthRecordInput.workout({
    required String this.startAt,
    required String this.endAt,
    HealthWorkout this.workout = const HealthWorkout(),
    this.timezone,
    this.recordId,
    this.source,
    this.recordedAt,
  })  : type = 'workout',
        value = null,
        unit = null,
        sleep = null;

  /// Creates a sleep. It takes no value: the server works out the minutes
  /// asleep from the stages, or from [startAt] and [endAt] when there are
  /// none. A sleep counts towards the day it ended on.
  const HealthRecordInput.sleep({
    required String this.startAt,
    required String this.endAt,
    HealthSleep this.sleep = const HealthSleep(),
    this.timezone,
    this.recordId,
    this.source,
    this.recordedAt,
  })  : type = 'sleep',
        value = null,
        unit = null,
        workout = null;

  /// A catalogue code: `water`, `body_mass`, `steps`, `heart_rate`, …
  final String type;

  /// The value, exactly. Null on a workout or a sleep, whose value the server
  /// works out.
  final TcDecimal? value;

  /// A workout's detail; null on every other record.
  final HealthWorkout? workout;

  /// A sleep's detail; null on every other record.
  final HealthSleep? sleep;

  /// The type's canonical unit (`ml`, `kg`, `count`, `bpm`). Omitted means
  /// that unit; another is refused rather than converted.
  final String? unit;

  /// RFC 3339, when the value was measured or consumed. Omitted means now,
  /// the moment the server receives it.
  final String? startAt;

  /// RFC 3339, for a value measured over a window.
  final String? endAt;

  /// IANA zone deciding the record's local day. Omitted means the batch's.
  final String? timezone;

  /// The platform's record id. Omitted derives one from the measurement, so
  /// the same reading sent twice is one row.
  final String? recordId;

  /// Where it came from, for a synced value.
  final HealthSource? source;

  /// When the platform recorded it.
  final String? recordedAt;

  /// The wire form.
  Map<String, Object?> toJson() => <String, Object?>{
        'type': type,
        if (value != null) 'value': value,
        if (startAt != null) 'start_at': startAt,
        if (unit != null) 'unit': unit,
        if (endAt != null) 'end_at': endAt,
        if (timezone != null) 'timezone': timezone,
        if (recordId != null) 'record_id': recordId,
        if (source != null) 'source': source!.toJson(),
        if (recordedAt != null) 'recorded_at': recordedAt,
        if (workout != null) 'workout': workout!.toJson(),
        if (sleep != null) 'sleep': sleep!.toJson(),
      };
}

/// The health-values surface.
///
/// Reached through `TrackCoreClient.healthData`; not constructed directly.
///
/// ## Values the app already has
///
/// This package reads no platform health store. It sends values the app holds
/// — a glass of water the user tapped, a weight they typed, or a batch a
/// device package read — to the API, which encrypts every value before storing
/// it (PF-T7).
///
/// ## Two gates on top of the end user
///
/// The customer needs the `health.sync` entitlement **and** a Data Processing
/// Agreement on file, else `403 dpa_required`. The DPA is recorded by
/// TrackCore operations for the customer; it is not a request parameter.
///
/// ## A manual entry is a batch of one
///
/// `log([HealthRecordInput(type: 'water', value: TcDecimal.parse('250'))],
/// timezone: 'Europe/London')` with the default `platform` of `app` and, with
/// no `startAt`, the moment it was sent.
final class TrackCoreHealthApi {
  /// Wraps a transport. Created by `TrackCoreClient`.
  const TrackCoreHealthApi(this._transport);

  final TrackCoreTransport _transport;

  /// `POST /v1/health/records` — log a batch.
  ///
  /// [platform] is `app` (the default), `healthkit` or `health_connect`.
  /// [timezone] applies to records that carry none, and is required unless
  /// every record has its own: without one the server answers
  /// `400 timezone_required`. A record the server
  /// cannot take is a [HealthRejection], never a failed batch; the others
  /// land. A record is identified by its type, id and start, so sending the
  /// same reading twice stores it once.
  ///
  /// [idempotencyKey] makes the whole batch safe to send twice: a batch sent
  /// again with the same key comes back with the first one's counts and
  /// [HealthUploadResult.replayed] true. The app makes the key up; the SDK
  /// never does.
  Future<HealthUploadResult> log(
    List<HealthRecordInput> records, {
    String platform = 'app',
    String? timezone,
    String? idempotencyKey,
  }) async {
    final result = await _transport.post(
      '/v1/health/records',
      contentType: 'application/json',
      idempotencyKey: idempotencyKey,
      body: Uint8List.fromList(utf8.encode(TcJson.encode(<String, Object?>{
        'platform': platform,
        if (timezone != null) 'timezone': timezone,
        'records': records.map((r) => r.toJson()).toList(growable: false),
      }))),
    );
    return HealthUploadResult.fromJson(result.body);
  }

  /// `GET /v1/health/records` — read back, decrypted, newest first.
  ///
  /// [from] (inclusive) and [to] (exclusive) are RFC 3339; omitted means the
  /// last 30 days. [types] omitted means every enabled type. [limit] is 100 by
  /// default and at most 500.
  Future<HealthRecords> records({
    List<String>? types,
    String? from,
    String? to,
    int? limit,
  }) async {
    final result = await _transport.get('/v1/health/records', query: {
      if (types != null && types.isNotEmpty) 'types': types.join(','),
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      if (limit != null) 'limit': '$limit',
    });
    return HealthRecords.fromJson(result.body);
  }

  /// `GET /v1/health/daily` — one value per local day per type.
  ///
  /// [from] and [to] are `YYYY-MM-DD`, inclusive, at most 366 days apart.
  /// Only days with data are returned; the client draws the gaps.
  Future<HealthDaily> daily({
    required String from,
    required String to,
    List<String>? types,
  }) async {
    final result = await _transport.get('/v1/health/daily', query: {
      if (types != null && types.isNotEmpty) 'types': types.join(','),
      'from': from,
      'to': to,
    });
    return HealthDaily.fromJson(result.body);
  }

  /// `DELETE /v1/health/records` — a bounded delete.
  ///
  /// All three are required: a delete is bounded on purpose, never by
  /// default. Every day the records counted towards is recomputed.
  Future<HealthDeleteResult> delete({
    required List<String> types,
    required String from,
    required String to,
  }) async {
    final result = await _transport.post(
      '/v1/health/records',
      method: 'DELETE',
      contentType: 'application/json',
      body: Uint8List(0),
      query: {'types': types.join(','), 'from': from, 'to': to},
    );
    return HealthDeleteResult.fromJson(result.body);
  }
}
