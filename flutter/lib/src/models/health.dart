/// Health values (migration 0019, PF-T7): weight, water, steps and the other
/// types an end user logs or syncs, encrypted at rest on the server.
library;

import '../json/tc_decimal.dart';

/// Reads a counter. A count is an `int`; nothing nutritional ever is.
int asInt(Object? value) {
  if (value is TcDecimal) return int.parse(value.toString());
  if (value is int) return value;
  return 0;
}

/// Reads a counter that may be null.
int? asIntOrNull(Object? value) => value == null ? null : asInt(value);

/// The newest weight known on a day.
final class DayWeight {
  /// Creates a weight.
  const DayWeight({
    required this.value,
    required this.unit,
    required this.measuredOn,
  });

  /// Reads one `weight_kg` or `current_weight_kg` object.
  factory DayWeight.fromJson(Map<String, Object?> json) => DayWeight(
        value: json['value'] as TcDecimal? ?? TcDecimal.parse('0'),
        unit: json['unit'] as String? ?? 'kg',
        measuredOn: json['measured_on'] as String? ?? '',
      );

  /// Kilograms, exactly as recorded.
  final TcDecimal value;

  /// `kg`.
  final String unit;

  /// The local day of the reading, which may be earlier than the day asked
  /// about.
  final String measuredOn;
}

/// One daily target against the day's recorded total.
final class DayCounter {
  /// Creates a counter.
  const DayCounter({
    required this.unit,
    this.recorded,
    this.target,
    this.remaining,
  });

  /// Reads one `water` or `steps` object of a day.
  factory DayCounter.fromJson(Map<String, Object?> json) => DayCounter(
        recorded: json['recorded'] as TcDecimal?,
        target: asIntOrNull(json['target']),
        remaining: json['remaining'] as TcDecimal?,
        unit: json['unit'] as String? ?? '',
      );

  /// The day's total from the health records, or null when nothing was
  /// recorded. Null and zero are different facts.
  final TcDecimal? recorded;

  /// The goal in force, or null when the goal set none.
  final int? target;

  /// Target minus recorded, never below zero; null when there is no target.
  final TcDecimal? remaining;

  /// `ml` or `count`.
  final String unit;
}

/// Where a synced value came from, as the platform reports it.
final class HealthSource {
  /// Creates a source.
  const HealthSource({
    this.platform = 'app',
    this.nativeType,
    this.device,
    this.sourceApp,
  });

  /// Reads a record's `source`.
  factory HealthSource.fromJson(Map<String, Object?> json) => HealthSource(
        platform: json['platform'] as String? ?? 'app',
        nativeType: json['native_type'] as String?,
        device: json['device'] as String?,
        sourceApp: json['source_app'] as String?,
      );

  /// `app`, `healthkit` or `health_connect`.
  final String platform;

  /// The platform's own type name.
  final String? nativeType;

  /// The device that measured it.
  final String? device;

  /// The app that wrote it.
  final String? sourceApp;

  /// The input form, without `platform` (the batch carries that).
  Map<String, Object?> toJson() => <String, Object?>{
        'native_type': nativeType,
        'device': device,
        'source_app': sourceApp,
      };
}

/// What a workout record carries beside its window.
final class HealthWorkout {
  /// Creates a workout's detail.
  const HealthWorkout({this.activity = 'other', this.energyKcal, this.distanceM});

  /// Reads a record's `workout`.
  factory HealthWorkout.fromJson(Map<String, Object?> json) => HealthWorkout(
        activity: json['activity'] as String? ?? 'other',
        energyKcal: json['energy_kcal'] as TcDecimal?,
        distanceM: json['distance_m'] as TcDecimal?,
      );

  /// What was done, as a lowercase slug: `running`, `cycling`,
  /// `strength_training`. The list is open. `other` when the source named
  /// none.
  final String activity;

  /// Active energy burned, in kilocalories, or null when the source gave none.
  final TcDecimal? energyKcal;

  /// Distance covered, in metres, or null when the source gave none.
  final TcDecimal? distanceM;

  /// The wire form.
  Map<String, Object?> toJson() => <String, Object?>{
        'activity': activity,
        if (energyKcal != null) 'energy_kcal': energyKcal,
        if (distanceM != null) 'distance_m': distanceM,
      };
}

/// One stretch of a sleep in one stage.
final class HealthSleepStage {
  /// Creates a stage.
  const HealthSleepStage({
    required this.stage,
    required this.startAt,
    required this.endAt,
  });

  /// Reads one element of a sleep's `stages`.
  factory HealthSleepStage.fromJson(Map<String, Object?> json) => HealthSleepStage(
        stage: json['stage'] as String? ?? 'unknown',
        startAt: json['start_at'] as String? ?? '',
        endAt: json['end_at'] as String? ?? '',
      );

  /// `in_bed`, `awake`, `asleep`, `light`, `deep`, `rem`, `out_of_bed` or
  /// `unknown`. `asleep` is sleep whose depth the source did not measure.
  final String stage;

  /// RFC 3339.
  final String startAt;

  /// RFC 3339, after [startAt].
  final String endAt;

  /// The wire form.
  Map<String, Object?> toJson() => <String, Object?>{
        'stage': stage,
        'start_at': startAt,
        'end_at': endAt,
      };
}

/// What a sleep record carries beside its window.
final class HealthSleep {
  /// Creates a sleep's detail.
  const HealthSleep({this.stages = const <HealthSleepStage>[]});

  /// Reads a record's `sleep`.
  factory HealthSleep.fromJson(Map<String, Object?> json) => HealthSleep(
        stages: ((json['stages'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<String, Object?>>()
            .map(HealthSleepStage.fromJson)
            .toList(growable: false),
      );

  /// The night in stretches, in time order when read.
  final List<HealthSleepStage> stages;

  /// The wire form.
  Map<String, Object?> toJson() => <String, Object?>{
        'stages': stages.map((s) => s.toJson()).toList(growable: false),
      };
}

/// One record of a batch that was not stored, by its index in the batch.
final class HealthRejection {
  /// Creates a rejection.
  const HealthRejection({
    required this.index,
    required this.code,
    this.parameter,
  });

  /// Reads one element of `rejections[]`.
  factory HealthRejection.fromJson(Map<String, Object?> json) => HealthRejection(
        index: asInt(json['index']),
        code: json['code'] as String? ?? '',
        parameter: json['parameter'] as String?,
      );

  /// The record's index in the batch.
  final int index;

  /// `unknown_type`, `unsupported_type`, `wrong_unit`, `out_of_range`,
  /// `invalid_value`, `invalid_time`, `invalid_timezone` or `outside_window`.
  ///
  /// `outside_window` is a record whose start is in a month the server keeps
  /// no records for: older than about a year, or far in the future.
  final String code;

  /// The field at fault.
  final String? parameter;
}

/// The counts of one upload.
final class HealthUploadResult {
  /// Creates a result.
  const HealthUploadResult({
    required this.externalId,
    required this.accepted,
    required this.duplicatesIgnored,
    required this.rejected,
    required this.rejections,
    required this.syncCursor,
    required this.replayed,
    required this.environment,
  });

  /// Reads one `POST /v1/health/records`.
  factory HealthUploadResult.fromJson(Map<String, Object?> json) => HealthUploadResult(
        externalId: json['external_id'] as String? ?? '',
        accepted: asInt(json['accepted']),
        duplicatesIgnored: asInt(json['duplicates_ignored']),
        rejected: asInt(json['rejected']),
        rejections: ((json['rejections'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<String, Object?>>()
            .map(HealthRejection.fromJson)
            .toList(growable: false),
        syncCursor: ((json['sync_cursor'] as Map<String, Object?>?) ?? const <String, Object?>{})
            .map((type, at) => MapEntry(type, at as String? ?? '')),
        replayed: json['replayed'] == true,
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// Records stored.
  final int accepted;

  /// Records already stored, by their dedupe key.
  final int duplicatesIgnored;

  /// Records refused; [rejections] says which and why.
  final int rejected;

  /// The refused records.
  final List<HealthRejection> rejections;

  /// Per type, the newest `start_at` accepted in this batch.
  final Map<String, String> syncCursor;

  /// True when this is an earlier batch's answer.
  final bool replayed;

  /// `test` or `live`.
  final String environment;
}

/// One stored value, decrypted.
final class HealthRecord {
  /// Creates a record.
  const HealthRecord({
    required this.type,
    required this.recordId,
    required this.startAt,
    required this.localDate,
    required this.timezone,
    required this.value,
    required this.unit,
    required this.source,
    required this.isUserEntered,
    this.endAt,
    this.recordedAt,
    this.workout,
    this.sleep,
  });

  /// Reads one element of `records[]`.
  factory HealthRecord.fromJson(Map<String, Object?> json) => HealthRecord(
        type: json['type'] as String? ?? '',
        recordId: json['record_id'] as String? ?? '',
        startAt: json['start_at'] as String? ?? '',
        endAt: json['end_at'] as String?,
        localDate: json['local_date'] as String? ?? '',
        timezone: json['timezone'] as String? ?? '',
        value: json['value'] as TcDecimal? ?? TcDecimal.parse('0'),
        unit: json['unit'] as String? ?? '',
        source: HealthSource.fromJson(
          (json['source'] as Map<String, Object?>?) ?? const <String, Object?>{},
        ),
        isUserEntered: json['is_user_entered'] == true,
        recordedAt: json['recorded_at'] as String?,
        workout: switch (json['workout']) {
          final Map<String, Object?> workout => HealthWorkout.fromJson(workout),
          _ => null,
        },
        sleep: switch (json['sleep']) {
          final Map<String, Object?> sleep => HealthSleep.fromJson(sleep),
          _ => null,
        },
      );

  /// The type code: `water`, `body_mass`, `steps`, `workout`, `sleep`, …
  final String type;

  /// The dedupe id, the platform's or derived.
  final String recordId;

  /// RFC 3339.
  final String startAt;

  /// RFC 3339, or null for an instant.
  final String? endAt;

  /// The local day the record counts towards.
  final String localDate;

  /// The zone that decided [localDate].
  final String timezone;

  /// The value, exactly as recorded. For a workout it is the minutes it
  /// lasted, and for a sleep the minutes asleep; the server works both out.
  final TcDecimal value;

  /// The type's canonical unit; `min` for a workout or a sleep.
  final String unit;

  /// Where it came from.
  final HealthSource source;

  /// True for a value the end user typed.
  final bool isUserEntered;

  /// When the platform recorded it, when known.
  final String? recordedAt;

  /// A workout's detail; null on every other record.
  final HealthWorkout? workout;

  /// A sleep's detail; null on every other record.
  final HealthSleep? sleep;
}

/// A page of records.
final class HealthRecords {
  /// Creates a page.
  const HealthRecords({
    required this.externalId,
    required this.from,
    required this.to,
    required this.records,
    required this.environment,
  });

  /// Reads one `GET /v1/health/records`.
  factory HealthRecords.fromJson(Map<String, Object?> json) => HealthRecords(
        externalId: json['external_id'] as String? ?? '',
        from: json['from'] as String? ?? '',
        to: json['to'] as String? ?? '',
        records: ((json['records'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<String, Object?>>()
            .map(HealthRecord.fromJson)
            .toList(growable: false),
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// The window's start, inclusive.
  final String from;

  /// The window's end, exclusive.
  final String to;

  /// Newest first.
  final List<HealthRecord> records;

  /// `test` or `live`.
  final String environment;
}

/// What a bounded delete removed.
final class HealthDeleteResult {
  /// Creates a result.
  const HealthDeleteResult({
    required this.externalId,
    required this.deleted,
    required this.daysRecomputed,
    required this.environment,
  });

  /// Reads one `DELETE /v1/health/records`.
  factory HealthDeleteResult.fromJson(Map<String, Object?> json) => HealthDeleteResult(
        externalId: json['external_id'] as String? ?? '',
        deleted: asInt(json['deleted']),
        daysRecomputed: asInt(json['days_recomputed']),
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// Records removed.
  final int deleted;

  /// Daily totals recomputed.
  final int daysRecomputed;

  /// `test` or `live`.
  final String environment;
}

/// One day's value for one type.
final class HealthDailyValue {
  /// Creates a value.
  const HealthDailyValue({
    required this.value,
    required this.unit,
    required this.records,
    required this.sources,
    required this.aggregation,
  });

  /// Reads one entry of a day's `values`.
  factory HealthDailyValue.fromJson(Map<String, Object?> json) => HealthDailyValue(
        value: json['value'] as TcDecimal? ?? TcDecimal.parse('0'),
        unit: json['unit'] as String? ?? '',
        records: asInt(json['records']),
        sources: asInt(json['sources']),
        aggregation: json['aggregation'] as String? ?? '',
      );

  /// The day's value.
  final TcDecimal value;

  /// The type's unit.
  final String unit;

  /// How many records it was computed from.
  final int records;

  /// How many distinct sources contributed. Above one, the multi-source rule
  /// applied: a sum is the largest single source's, never two added.
  final int sources;

  /// `sum`, `avg`, `min`, `max`, `latest` or `session_sum`.
  final String aggregation;
}

/// One local day of totals.
final class HealthDailyDay {
  /// Creates a day.
  const HealthDailyDay({required this.localDate, required this.values});

  /// Reads one element of `days[]`.
  factory HealthDailyDay.fromJson(Map<String, Object?> json) => HealthDailyDay(
        localDate: json['local_date'] as String? ?? '',
        values: ((json['values'] as Map<String, Object?>?) ?? const <String, Object?>{})
            .map((type, value) => MapEntry(
                  type,
                  HealthDailyValue.fromJson((value as Map<String, Object?>?) ?? const <String, Object?>{}),
                )),
      );

  /// The local day.
  final String localDate;

  /// Keyed by type code.
  final Map<String, HealthDailyValue> values;
}

/// Per-day totals. Only days with data are listed.
final class HealthDaily {
  /// Creates a range.
  const HealthDaily({
    required this.externalId,
    required this.from,
    required this.to,
    required this.days,
    required this.environment,
  });

  /// Reads one `GET /v1/health/daily`.
  factory HealthDaily.fromJson(Map<String, Object?> json) => HealthDaily(
        externalId: json['external_id'] as String? ?? '',
        from: json['from'] as String? ?? '',
        to: json['to'] as String? ?? '',
        days: ((json['days'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<String, Object?>>()
            .map(HealthDailyDay.fromJson)
            .toList(growable: false),
        environment: json['environment'] as String? ?? '',
      );

  /// The end user.
  final String externalId;

  /// The first local day, inclusive.
  final String from;

  /// The last local day, inclusive.
  final String to;

  /// Ascending by day.
  final List<HealthDailyDay> days;

  /// `test` or `live`.
  final String environment;
}
