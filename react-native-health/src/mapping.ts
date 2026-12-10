/**
 * Turns what the health store holds into the records TrackCore takes.
 *
 * Nothing here touches the phone or the network, so every rule in it is a
 * plain function with a test.
 */

import type { HealthInterval, HealthReading, HealthSleepSegment, HealthWorkoutReading } from "./store";
import type { HealthRecordInput, HealthSource, TrackCoreHealthType } from "./types";

/**
 * The length, in minutes, of the stretches a total or an average is read in.
 *
 * A quarter of an hour, counted from the hour in UTC, is the longest stretch
 * that starts on a local midnight in every time zone, the ones at +5:30 and
 * +5:45 included. A day's figure is then the same wherever the phone was
 * when it synced.
 */
export const HEALTH_STEP_MINUTES = 15;
const STEP_MS = HEALTH_STEP_MINUTES * 60_000;

/**
 * The id every quarter-hour record is sent with. A record is identified by
 * its type, this id and its start, so a stretch read again with a new figure
 * (a watch that synced late) corrects the stored one.
 */
export const INTERVAL_RECORD_ID = "q15";

/** The longest one sleep may run, the same as the server's bound. */
export const MAX_SLEEP_MS = 24 * 3_600_000;

/** The start of the quarter-hour `at` falls in. */
export function quarterHourFloor(at: Date): Date {
  return new Date(Math.floor(at.getTime() / STEP_MS) * STEP_MS);
}

/**
 * A number as an exact decimal with at most `places` after the point and no
 * trailing zeros. A count of steps goes through with `places` 0.
 */
export function decimalOf(value: number, places: number): string {
  let text = value.toFixed(places);
  if (text.includes(".")) text = text.replace(/0+$/, "").replace(/\.$/, "");
  return text === "-0" ? "0" : text;
}

const PLACES: Readonly<Partial<Record<TrackCoreHealthType, number>>> = {
  steps: 0,
  height: 4,
  body_mass: 3,
  active_energy_burned: 2,
  distance_walking_running: 2,
};

function places(type: TrackCoreHealthType): number {
  return PLACES[type] ?? 1;
}

function blankAsNull(text: string | undefined): string | null {
  return text === undefined || text.trim() === "" ? null : text;
}

function source(nativeType: string, sourceApp: string | undefined, device: string | undefined): HealthSource {
  return { native_type: nativeType, device: blankAsNull(device), source_app: blankAsNull(sourceApp) };
}

/**
 * Quarter-hour totals or averages as records.
 *
 * A stretch that does not start on a quarter-hour is left out: it would be
 * stored beside the proper ones and counted twice.
 */
export function intervalRecords(type: TrackCoreHealthType, intervals: readonly HealthInterval[]): HealthRecordInput[] {
  const records: HealthRecordInput[] = [];
  for (const interval of intervals) {
    const start = interval.start.getTime();
    if (start % STEP_MS !== 0 || !Number.isFinite(interval.value) || interval.value < 0) continue;
    records.push({
      type,
      value: decimalOf(interval.value, places(type)),
      startAt: new Date(start).toISOString(),
      endAt: new Date(start + STEP_MS).toISOString(),
      recordId: INTERVAL_RECORD_ID,
    });
  }
  return records;
}

/**
 * Activities nobody does on foot, by a word of their TrackCore name:
 * `cycling` covers `cycling_stationary` and `hand_cycling`. The distance of
 * one is not walking or running distance.
 */
const NOT_ON_FOOT: readonly string[] = [
  "cycling",
  "swimming",
  "rowing",
  "skiing",
  "snowboarding",
  "skating",
  "ice_skating",
  "paddling",
  "paddle",
  "kayaking",
  "sailing",
  "surfing",
  "wheelchair",
  "scuba_diving",
  "water_polo",
  "paragliding",
  "elliptical",
];

/** Whether an activity, by the store's name for it, is done on foot. */
export function onFoot(activity: string): boolean {
  const slug = activitySlug(activity);
  const padded = `_${slug}_`;
  return !NOT_ON_FOOT.some((name) => padded.includes(`_${name}_`));
}

/**
 * Distance with the workouts nobody did on foot taken out.
 *
 * Health Connect has one distance for every way of moving, so a bike ride's
 * kilometres sit in the same total as a walk's. TrackCore's type is walking
 * and running distance, as Apple Health's is. Each ride, swim or row has its
 * own distance, recorded by its own app, and that is taken out of the
 * stretches it ran over, in proportion to the time it spent in each. A
 * stretch left with nothing is left out: it holds no walking.
 *
 * A run or a hike is on foot and stays in, as it does in Apple Health.
 */
export function onFootDistance(
  intervals: readonly HealthInterval[],
  workouts: readonly HealthWorkoutReading[],
): HealthInterval[] {
  const rides = workouts.filter(
    (workout) =>
      !onFoot(workout.activity) &&
      workout.distanceM !== undefined &&
      workout.distanceM > 0 &&
      workout.end.getTime() > workout.start.getTime(),
  );
  if (rides.length === 0) return [...intervals];
  const out: HealthInterval[] = [];
  for (const interval of intervals) {
    let value = interval.value;
    for (const ride of rides) {
      const shared =
        Math.min(interval.end.getTime(), ride.end.getTime()) - Math.max(interval.start.getTime(), ride.start.getTime());
      if (shared <= 0) continue;
      value -= ((ride.distanceM as number) * shared) / (ride.end.getTime() - ride.start.getTime());
    }
    // Under half a centimetre is the arithmetic's remainder, not a walk.
    if (value >= 0.005) out.push({ start: interval.start, end: interval.end, value });
  }
  return out;
}

/** Single readings as records, each under the store's own id. */
export function readingRecords(type: TrackCoreHealthType, readings: readonly HealthReading[]): HealthRecordInput[] {
  const records: HealthRecordInput[] = [];
  for (const reading of readings) {
    if (!Number.isFinite(reading.value)) continue;
    const id = blankAsNull(reading.id);
    records.push({
      type,
      value: decimalOf(reading.value, places(type)),
      startAt: reading.at.toISOString(),
      ...(id === null ? {} : { recordId: id }),
      source: source(type, reading.sourceApp, reading.device),
    });
  }
  return records;
}

/** The stores' names for an activity that TrackCore writes another way. */
const ACTIVITY_NAMES: Readonly<Record<string, string>> = {
  biking: "cycling",
  biking_stationary: "cycling_stationary",
  high_intensity_interval_training: "hiit",
  traditional_strength_training: "strength_training",
  other_workout: "other",
};

const SLUG = /^[a-z][a-z0-9_]{0,62}$/;

/**
 * A store's name for an activity as a TrackCore slug. Apple Health's
 * `traditionalStrengthTraining` and Health Connect's `STRENGTH_TRAINING` are
 * both `strength_training`; `BIKING` and `cycling` are both `cycling`. A name
 * that cannot be a slug is `other`.
 */
export function activitySlug(name: string): string {
  const trimmed = name.trim();
  const snake = /[a-z]/.test(trimmed) ? trimmed.replace(/([a-z0-9])([A-Z])/g, "$1_$2") : trimmed;
  const lower = snake.toLowerCase();
  const slug = ACTIVITY_NAMES[lower] ?? lower;
  return SLUG.test(slug) ? slug : "other";
}

function positive(value: number | undefined, to: number): string | undefined {
  return value === undefined || !Number.isFinite(value) || value < 0 ? undefined : decimalOf(value, to);
}

/**
 * Workouts as records. A workout with no length is left out: it cannot be
 * stored, and the store would hand it back on every sync.
 */
export function workoutRecords(workouts: readonly HealthWorkoutReading[]): HealthRecordInput[] {
  const records: HealthRecordInput[] = [];
  for (const workout of workouts) {
    if (!(workout.end.getTime() > workout.start.getTime())) continue;
    const id = blankAsNull(workout.id);
    const energy = positive(workout.energyKcal, 2);
    const distance = positive(workout.distanceM, 2);
    records.push({
      type: "workout",
      startAt: workout.start.toISOString(),
      endAt: workout.end.toISOString(),
      ...(id === null ? {} : { recordId: id }),
      workout: {
        activity: activitySlug(workout.activity),
        ...(energy === undefined ? {} : { energyKcal: energy }),
        ...(distance === undefined ? {} : { distanceM: distance }),
      },
      source: source("workout", workout.sourceApp, workout.device),
    });
  }
  return records;
}

/** One sleep, put together from the store's stretches. */
export interface SleepSession {
  readonly sourceApp: string | null;
  readonly device: string | null;
  start: Date;
  end: Date;
  /** The stretches, in the order they began. */
  readonly segments: HealthSleepSegment[];
}

/**
 * Puts stretches of sleep together into sleeps.
 *
 * Apple Health holds no sleep as such: it holds a stretch per stage, and a
 * night is the run of them. Stretches from one source belong to one sleep
 * while each begins within `gapMs` of the end of what came before, and while
 * the sleep stays under a day. Stretches from another source are another
 * sleep: a phone and a watch each describing the night are two accounts of
 * it, and the server counts the fuller one, not both.
 */
export function sleepSessions(segments: readonly HealthSleepSegment[], gapMs = 3_600_000): SleepSession[] {
  const bySource = new Map<string, HealthSleepSegment[]>();
  for (const segment of segments) {
    if (!(segment.end.getTime() > segment.start.getTime())) continue;
    const key = `${segment.sourceApp ?? ""}|${segment.device ?? ""}`;
    const own = bySource.get(key);
    if (own === undefined) bySource.set(key, [segment]);
    else own.push(segment);
  }

  const sessions: SleepSession[] = [];
  for (const own of bySource.values()) {
    own.sort((a, b) => a.start.getTime() - b.start.getTime());
    let current: SleepSession | null = null;
    for (const segment of own) {
      const end: Date = current === null || segment.end.getTime() > current.end.getTime() ? segment.end : current.end;
      if (
        current === null ||
        segment.start.getTime() > current.end.getTime() + gapMs ||
        end.getTime() - current.start.getTime() > MAX_SLEEP_MS
      ) {
        current = {
          sourceApp: blankAsNull(segment.sourceApp),
          device: blankAsNull(segment.device),
          start: segment.start,
          end: segment.end,
          segments: [segment],
        };
        sessions.push(current);
        continue;
      }
      current.segments.push(segment);
      current.end = end;
    }
  }
  sessions.sort((a, b) => a.start.getTime() - b.start.getTime());
  return sessions;
}

/**
 * Sleeps as records.
 *
 * Only a sleep that began at or after `from` is sent. The store is read from
 * a day before `from`, so a sleep that began before it is seen whole and left
 * for the sync that covered it; cut off at `from` it would be sent as a
 * second, shorter sleep beside the stored one.
 *
 * A sleep is identified by its source and its start, so the same night read
 * again once it has ended corrects the stored one.
 */
export function sleepRecords(sessions: readonly SleepSession[], from: Date): HealthRecordInput[] {
  const records: HealthRecordInput[] = [];
  for (const session of sessions) {
    if (session.start.getTime() < from.getTime()) continue;
    records.push({
      type: "sleep",
      startAt: session.start.toISOString(),
      endAt: session.end.toISOString(),
      recordId: `sleep|${session.sourceApp ?? ""}|${session.device ?? ""}`.slice(0, 255),
      sleep: {
        stages: session.segments.map((segment) => ({
          stage: segment.stage,
          startAt: segment.start.toISOString(),
          endAt: segment.end.toISOString(),
        })),
      },
      source: source("sleep", session.sourceApp ?? undefined, session.device ?? undefined),
    });
  }
  return records;
}
