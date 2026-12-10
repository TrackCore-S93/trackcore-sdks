/**
 * Health Connect, read through `react-native-health-connect`.
 *
 * Only `platformStore.android.ts` imports this file, so an iPhone app never
 * links the library.
 */

import { Linking } from "react-native";
import {
  ExerciseType,
  SdkAvailabilityStatus,
  SleepStageType,
  aggregateGroupByDuration,
  getGrantedPermissions,
  getSdkStatus,
  initialize,
  readRecords,
  requestPermission,
} from "react-native-health-connect";
import type { Permission, ReadRecordsOptions, RecordType } from "react-native-health-connect";

import type {
  HealthAvailability,
  HealthInterval,
  HealthReading,
  HealthSleepSegment,
  HealthStore,
  HealthWorkoutReading,
} from "./store";
import type { TrackCoreHealthType } from "./types";

const PROVIDER = "com.google.android.apps.healthdata";

type TimeRangeFilter = ReadRecordsOptions["timeRangeFilter"];

/**
 * Health Connect has one distance for every way of moving. Apple Health keeps
 * walking and running apart from cycling and swimming.
 */
const RECORD_TYPES: Readonly<Record<TrackCoreHealthType, RecordType>> = {
  steps: "Steps",
  heart_rate: "HeartRate",
  resting_heart_rate: "RestingHeartRate",
  active_energy_burned: "ActiveCaloriesBurned",
  distance_walking_running: "Distance",
  body_mass: "Weight",
  height: "Height",
  water: "Hydration",
  workout: "ExerciseSession",
  sleep: "SleepSession",
};

const EXERCISE_NAMES: Readonly<Record<number, string>> = Object.fromEntries(
  Object.entries(ExerciseType).map(([name, code]) => [code, name]),
);

const SLEEP_STAGES: Readonly<Record<number, string>> = {
  [SleepStageType.UNKNOWN]: "unknown",
  [SleepStageType.AWAKE]: "awake",
  [SleepStageType.SLEEPING]: "asleep",
  [SleepStageType.OUT_OF_BED]: "out_of_bed",
  [SleepStageType.LIGHT]: "light",
  [SleepStageType.DEEP]: "deep",
  [SleepStageType.REM]: "rem",
  // Awake in bed. Health Connect has it; the library's list does not name it.
  7: "awake",
};

interface Origin {
  readonly metadata?: { readonly id?: string; readonly dataOrigin?: string; readonly device?: { readonly manufacturer?: string; readonly model?: string } };
}

function deviceOf(record: Origin): string | undefined {
  const device = record.metadata?.device;
  const name = [device?.manufacturer, device?.model].filter((part) => part !== undefined && part !== "").join(" ");
  return name === "" ? undefined : name;
}

function between(from: Date, to: Date): TimeRangeFilter {
  return { operator: "between", startTime: from.toISOString(), endTime: to.toISOString() };
}

function permissions(types: readonly TrackCoreHealthType[]): Permission[] {
  const wanted = new Set<RecordType>(types.map((type) => RECORD_TYPES[type]));
  return [...wanted].map((recordType) => ({ accessType: "read", recordType }));
}

/**
 * What a workout's energy and distance are read from. Health Connect keeps
 * them as records of their own beside the session, each behind its own
 * permission. They are asked for with workouts and never required: a workout
 * syncs without them, and simply carries no energy or distance.
 */
const WORKOUT_DETAIL: readonly RecordType[] = ["ActiveCaloriesBurned", "TotalCaloriesBurned", "Distance"];

function workoutDetail(types: readonly TrackCoreHealthType[], asked: readonly Permission[]): Permission[] {
  if (!types.includes("workout")) return [];
  return WORKOUT_DETAIL.filter((recordType) => !asked.some((each) => each.recordType === recordType)).map(
    (recordType) => ({ accessType: "read", recordType }),
  );
}

export class HealthConnectStore implements HealthStore {
  readonly platform = "health_connect" as const;
  private started: Promise<boolean> | null = null;

  async availability(): Promise<HealthAvailability> {
    const status = await getSdkStatus();
    if (status === SdkAvailabilityStatus.SDK_AVAILABLE) return "available";
    if (status === SdkAvailabilityStatus.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED) return "needs_install";
    return "unavailable";
  }

  async openInstall(): Promise<void> {
    await Linking.openURL(`market://details?id=${PROVIDER}`);
  }

  async requestAccess(types: readonly TrackCoreHealthType[]): Promise<boolean> {
    await this.ready();
    const asked = permissions(types);
    const detail = workoutDetail(types, asked);
    let granted: Awaited<ReturnType<typeof requestPermission>>;
    try {
      granted = await requestPermission([...asked, ...detail]);
    } catch (error) {
      // An app whose manifest does not declare a detail permission cannot ask
      // for it. The types themselves are still asked for.
      if (detail.length === 0) throw error;
      granted = await requestPermission(asked);
    }
    return asked.every((want) => granted.some((got) => got.accessType === "read" && got.recordType === want.recordType));
  }

  async hasAccess(types: readonly TrackCoreHealthType[]): Promise<boolean> {
    await this.ready();
    const granted = await getGrantedPermissions();
    return permissions(types).every((want) =>
      granted.some((got) => got.accessType === "read" && got.recordType === want.recordType),
    );
  }

  async intervals(type: TrackCoreHealthType, from: Date, to: Date, stepMinutes: number): Promise<HealthInterval[]> {
    await this.ready();
    const timeRangeFilter = between(from, to);
    const timeRangeSlicer = { duration: "MINUTES", length: stepMinutes } as const;
    const out: HealthInterval[] = [];
    // Health Connect answers with every stretch in the window, the empty ones
    // too, as a zero or as nothing. An empty stretch is not a measurement.
    const add = (startTime: string, endTime: string, value: number | undefined | null): void => {
      if (value === undefined || value === null || !(value > 0)) return;
      out.push({ start: new Date(startTime), end: new Date(endTime), value });
    };
    switch (type) {
      case "steps":
        for (const group of await aggregateGroupByDuration({ recordType: "Steps", timeRangeFilter, timeRangeSlicer })) {
          add(group.startTime, group.endTime, group.result.COUNT_TOTAL);
        }
        break;
      case "active_energy_burned":
        for (const group of await aggregateGroupByDuration({ recordType: "ActiveCaloriesBurned", timeRangeFilter, timeRangeSlicer })) {
          add(group.startTime, group.endTime, group.result.ACTIVE_CALORIES_TOTAL?.inKilocalories);
        }
        break;
      case "distance_walking_running":
        for (const group of await aggregateGroupByDuration({ recordType: "Distance", timeRangeFilter, timeRangeSlicer })) {
          add(group.startTime, group.endTime, group.result.DISTANCE?.inMeters);
        }
        break;
      case "water":
        for (const group of await aggregateGroupByDuration({ recordType: "Hydration", timeRangeFilter, timeRangeSlicer })) {
          add(group.startTime, group.endTime, group.result.VOLUME_TOTAL?.inMilliliters);
        }
        break;
      case "heart_rate":
        for (const group of await aggregateGroupByDuration({ recordType: "HeartRate", timeRangeFilter, timeRangeSlicer })) {
          // A stretch with no measurement has no average to send.
          if (!(group.result.BPM_AVG > 0)) continue;
          add(group.startTime, group.endTime, group.result.BPM_AVG);
        }
        break;
      default:
        throw new Error(`TrackCore health: ${type} is not read in stretches`);
    }
    return out;
  }

  async readings(type: TrackCoreHealthType, from: Date, to: Date): Promise<HealthReading[]> {
    await this.ready();
    switch (type) {
      case "body_mass":
        return (await this.all("Weight", from, to)).map((record) => ({
          id: record.metadata?.id ?? "",
          at: new Date(record.time),
          value: record.weight.inKilograms,
          sourceApp: record.metadata?.dataOrigin,
          device: deviceOf(record),
        }));
      case "height":
        return (await this.all("Height", from, to)).map((record) => ({
          id: record.metadata?.id ?? "",
          at: new Date(record.time),
          value: record.height.inMeters,
          sourceApp: record.metadata?.dataOrigin,
          device: deviceOf(record),
        }));
      case "resting_heart_rate":
        return (await this.all("RestingHeartRate", from, to)).map((record) => ({
          id: record.metadata?.id ?? "",
          at: new Date(record.time),
          value: record.beatsPerMinute,
          sourceApp: record.metadata?.dataOrigin,
          device: deviceOf(record),
        }));
      default:
        throw new Error(`TrackCore health: ${type} is not a single reading`);
    }
  }

  async workouts(from: Date, to: Date): Promise<HealthWorkoutReading[]> {
    await this.ready();
    const sessions = await this.all("ExerciseSession", from, to);
    const workouts: HealthWorkoutReading[] = [];
    for (const session of sessions) {
      const origin = session.metadata?.dataOrigin;
      const start = new Date(session.startTime);
      const end = new Date(session.endTime);
      // Only what the workout's own app recorded over it. Another app's
      // records of the same stretch, such as the phone counting the same run,
      // would count it twice.
      const total = <T extends RecordType>(recordType: T, value: (record: Awaited<ReturnType<typeof readRecords<T>>>["records"][number]) => number) =>
        quietly(async () =>
          origin === undefined
            ? undefined
            : (await this.all(recordType, start, end, origin)).reduce((sum, record) => sum + value(record), 0),
        );
      workouts.push({
        id: session.metadata?.id ?? "",
        start: new Date(session.startTime),
        end: new Date(session.endTime),
        activity: EXERCISE_NAMES[session.exerciseType] ?? "other",
        // Health Connect keeps a session's energy and distance as separate
        // records over the same stretch. Without permission to read them,
        // or with none written, the workout simply goes without.
        //
        // The energy is the active energy, as Apple Health's is. An app that
        // recorded only the total, resting energy included, has that passed
        // on: it is the one figure the workout has.
        energyKcal:
          (await total("ActiveCaloriesBurned", (record) => record.energy.inKilocalories)) ??
          (await total("TotalCaloriesBurned", (record) => record.energy.inKilocalories)),
        distanceM: await total("Distance", (record) => record.distance.inMeters),
        sourceApp: origin,
        device: deviceOf(session),
      });
    }
    return workouts;
  }

  async sleepSegments(from: Date, to: Date): Promise<HealthSleepSegment[]> {
    await this.ready();
    const segments: HealthSleepSegment[] = [];
    for (const session of await this.all("SleepSession", from, to)) {
      const sourceApp = session.metadata?.dataOrigin;
      const device = deviceOf(session);
      // The session itself is the time in bed. Its stages say what happened in it.
      segments.push({ stage: "in_bed", start: new Date(session.startTime), end: new Date(session.endTime), sourceApp, device });
      for (const stage of session.stages ?? []) {
        segments.push({
          stage: SLEEP_STAGES[stage.stage] ?? "unknown",
          start: new Date(stage.startTime),
          end: new Date(stage.endTime),
          sourceApp,
          device,
        });
      }
    }
    return segments;
  }

  /** Every record in the window, a page at a time. */
  private async all<T extends RecordType>(recordType: T, from: Date, to: Date, origin?: string | undefined) {
    const options: ReadRecordsOptions = {
      timeRangeFilter: between(from, to),
      ascendingOrder: true,
      pageSize: 1000,
      ...(origin === undefined ? {} : { dataOriginFilter: [origin] }),
    };
    const first = await readRecords(recordType, options);
    const records = [...first.records];
    // The last page carries a null token, whatever the library's types say.
    // Sent back, a null reads the first page again, for ever.
    const more = (token: unknown): token is string => typeof token === "string" && token !== "";
    let next: unknown = first.pageToken;
    while (more(next)) {
      const page = await readRecords(recordType, { ...options, pageToken: next });
      records.push(...page.records);
      next = page.pageToken;
    }
    return records;
  }

  private ready(): Promise<boolean> {
    return (this.started ??= initialize());
  }
}

async function quietly(read: () => Promise<number | undefined>): Promise<number | undefined> {
  try {
    const value = await read();
    return value !== undefined && value > 0 ? value : undefined;
  } catch {
    return undefined;
  }
}
