/**
 * Apple Health, read through `@kingstinct/react-native-healthkit`.
 *
 * Only `platformStore.ios.ts` imports this file, so an Android app never
 * links the library.
 */

import {
  CategoryValueSleepAnalysis,
  WorkoutActivityType,
  isHealthDataAvailableAsync,
  queryCategorySamples,
  queryQuantitySamples,
  queryStatisticsCollectionForQuantity,
  queryWorkoutSamples,
  requestAuthorization,
} from "@kingstinct/react-native-healthkit";
import type { ObjectTypeIdentifier, QuantityTypeIdentifier, UnitForIdentifier } from "@kingstinct/react-native-healthkit";

import type {
  HealthAvailability,
  HealthInterval,
  HealthReading,
  HealthSleepSegment,
  HealthStore,
  HealthWorkoutReading,
} from "./store";
import { healthKind, type TrackCoreHealthType } from "./types";

interface Quantity {
  readonly identifier: QuantityTypeIdentifier;
  readonly unit: string;
}

/** Checks, where it is written, that the unit is one HealthKit has for the type. */
function quantity<T extends QuantityTypeIdentifier>(identifier: T, unit: UnitForIdentifier<T>): Quantity {
  return { identifier, unit };
}

/** Each type in TrackCore's unit, so no figure is converted on the way. */
const QUANTITIES: Readonly<Partial<Record<TrackCoreHealthType, Quantity>>> = {
  steps: quantity("HKQuantityTypeIdentifierStepCount", "count"),
  heart_rate: quantity("HKQuantityTypeIdentifierHeartRate", "count/min"),
  resting_heart_rate: quantity("HKQuantityTypeIdentifierRestingHeartRate", "count/min"),
  active_energy_burned: quantity("HKQuantityTypeIdentifierActiveEnergyBurned", "kcal"),
  distance_walking_running: quantity("HKQuantityTypeIdentifierDistanceWalkingRunning", "m"),
  body_mass: quantity("HKQuantityTypeIdentifierBodyMass", "kg"),
  height: quantity("HKQuantityTypeIdentifierHeight", "m"),
  water: quantity("HKQuantityTypeIdentifierDietaryWater", "mL"),
};

const SLEEP = "HKCategoryTypeIdentifierSleepAnalysis";
const WORKOUT = "HKWorkoutTypeIdentifier";

/** Apple Health holds a stretch per stage, and `in bed` beside them. */
const SLEEP_STAGES: Readonly<Record<number, string>> = {
  [CategoryValueSleepAnalysis.inBed]: "in_bed",
  [CategoryValueSleepAnalysis.asleepUnspecified]: "asleep",
  [CategoryValueSleepAnalysis.awake]: "awake",
  [CategoryValueSleepAnalysis.asleepCore]: "light",
  [CategoryValueSleepAnalysis.asleepDeep]: "deep",
  [CategoryValueSleepAnalysis.asleepREM]: "rem",
};

function identifierOf(type: TrackCoreHealthType): ObjectTypeIdentifier {
  if (type === "sleep") return SLEEP;
  if (type === "workout") return WORKOUT;
  return quantityOf(type).identifier;
}

function quantityOf(type: TrackCoreHealthType): Quantity {
  const found = QUANTITIES[type];
  if (found === undefined) throw new Error(`TrackCore health: ${type} is not a quantity`);
  return found;
}

interface Origin {
  readonly sourceRevision?: { readonly source?: { readonly bundleIdentifier?: string }; readonly productType?: string };
  readonly device?: { readonly name?: string; readonly model?: string };
}

function sourceApp(sample: Origin): string | undefined {
  return sample.sourceRevision?.source?.bundleIdentifier;
}

function device(sample: Origin): string | undefined {
  return sample.device?.name ?? sample.device?.model ?? sample.sourceRevision?.productType;
}

export class HealthKitStore implements HealthStore {
  readonly platform = "healthkit" as const;

  async availability(): Promise<HealthAvailability> {
    return (await isHealthDataAvailableAsync()) ? "available" : "unavailable";
  }

  async openInstall(): Promise<void> {}

  requestAccess(types: readonly TrackCoreHealthType[]): Promise<boolean> {
    return requestAuthorization({ toRead: types.map(identifierOf) });
  }

  /** Apple does not tell an app what it may read. */
  async hasAccess(): Promise<null> {
    return null;
  }

  async intervals(type: TrackCoreHealthType, from: Date, to: Date, stepMinutes: number): Promise<HealthInterval[]> {
    const { identifier, unit } = quantityOf(type);
    const average = healthKind(type) === "average";
    const stretches = await queryStatisticsCollectionForQuantity<QuantityTypeIdentifier>(
      identifier,
      [average ? "discreteAverage" : "cumulativeSum"],
      from,
      { minute: stepMinutes },
      { filter: { date: { startDate: from, endDate: to } }, unit },
    );
    const intervals: HealthInterval[] = [];
    for (const stretch of stretches) {
      const value = (average ? stretch.averageQuantity : stretch.sumQuantity)?.quantity;
      if (value === undefined || stretch.startDate === undefined || stretch.endDate === undefined) continue;
      intervals.push({ start: stretch.startDate, end: stretch.endDate, value });
    }
    return intervals;
  }

  async readings(type: TrackCoreHealthType, from: Date, to: Date): Promise<HealthReading[]> {
    const { identifier, unit } = quantityOf(type);
    const samples = await queryQuantitySamples<QuantityTypeIdentifier>(identifier, {
      filter: { date: { startDate: from, endDate: to } },
      // Zero is HealthKit's "no limit".
      limit: 0,
      ascending: true,
      unit,
    });
    return samples.map((sample) => ({
      id: sample.uuid,
      at: sample.startDate,
      value: sample.quantity,
      sourceApp: sourceApp(sample),
      device: device(sample),
    }));
  }

  async workouts(from: Date, to: Date): Promise<HealthWorkoutReading[]> {
    const workouts = await queryWorkoutSamples({
      filter: { date: { startDate: from, endDate: to } },
      limit: 0,
      ascending: true,
    });
    return workouts.map((workout) => ({
      id: workout.uuid,
      start: workout.startDate,
      end: workout.endDate,
      activity: WorkoutActivityType[workout.workoutActivityType] ?? "other",
      // The library reports these two in kilocalories and metres.
      energyKcal: workout.totalEnergyBurned?.quantity,
      distanceM: workout.totalDistance?.quantity,
      sourceApp: sourceApp(workout),
      device: device(workout),
    }));
  }

  async sleepSegments(from: Date, to: Date): Promise<HealthSleepSegment[]> {
    const samples = await queryCategorySamples(SLEEP, {
      filter: { date: { startDate: from, endDate: to } },
      limit: 0,
      ascending: true,
    });
    const segments: HealthSleepSegment[] = [];
    for (const sample of samples) {
      const stage = SLEEP_STAGES[sample.value];
      if (stage === undefined) continue;
      segments.push({
        stage,
        start: sample.startDate,
        end: sample.endDate,
        sourceApp: sourceApp(sample),
        device: device(sample),
      });
    }
    return segments;
  }
}
