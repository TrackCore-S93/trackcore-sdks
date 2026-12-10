/**
 * The phone's health store, as a sync reads it.
 *
 * Apple Health and Health Connect each have an implementation. A test hands
 * in a fake.
 */

import type { TrackCoreHealthType } from "./types";

export type HealthStorePlatform = "healthkit" | "health_connect";

/**
 * - `available`: the store can be read.
 * - `needs_install`: Android only. Health Connect is missing or out of date.
 * - `unavailable`: this device has no health store.
 */
export type HealthAvailability = "available" | "needs_install" | "unavailable";

/** A total or an average over one stretch. */
export interface HealthInterval {
  readonly start: Date;
  readonly end: Date;
  readonly value: number;
}

/** One measurement at one moment, in TrackCore's unit for its type. */
export interface HealthReading {
  readonly id: string;
  readonly at: Date;
  readonly value: number;
  readonly sourceApp?: string | undefined;
  readonly device?: string | undefined;
}

export interface HealthWorkoutReading {
  readonly id: string;
  readonly start: Date;
  readonly end: Date;
  /** The store's own name for the activity: `running`, `BIKING`, `traditionalStrengthTraining`. */
  readonly activity: string;
  readonly energyKcal?: number | undefined;
  readonly distanceM?: number | undefined;
  readonly sourceApp?: string | undefined;
  readonly device?: string | undefined;
}

/** One stretch of a night in one stage. */
export interface HealthSleepSegment {
  /** `in_bed`, `awake`, `asleep`, `light`, `deep`, `rem`, `out_of_bed` or `unknown`. */
  readonly stage: string;
  readonly start: Date;
  readonly end: Date;
  readonly sourceApp?: string | undefined;
  readonly device?: string | undefined;
}

export interface HealthStore {
  readonly platform: HealthStorePlatform;
  availability(): Promise<HealthAvailability>;
  /** Android only: opens the page where Health Connect is installed. */
  openInstall(): Promise<void>;
  /** Shows the system's permission screen. */
  requestAccess(types: readonly TrackCoreHealthType[]): Promise<boolean>;
  /** Whether the types can be read. Null where the system does not say. */
  hasAccess(types: readonly TrackCoreHealthType[]): Promise<boolean | null>;
  /** Totals or averages over stretches of `stepMinutes`, counted from `from`. */
  intervals(type: TrackCoreHealthType, from: Date, to: Date, stepMinutes: number): Promise<HealthInterval[]>;
  readings(type: TrackCoreHealthType, from: Date, to: Date): Promise<HealthReading[]>;
  workouts(from: Date, to: Date): Promise<HealthWorkoutReading[]>;
  sleepSegments(from: Date, to: Date): Promise<HealthSleepSegment[]>;
}
