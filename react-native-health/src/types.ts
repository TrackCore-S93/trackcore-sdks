/**
 * The health values this package reads, and how each one is read.
 */

/**
 * - `total`: summed over quarter-hours (steps, energy, distance, water).
 * - `average`: averaged over quarter-hours (heart rate).
 * - `reading`: one measurement at one moment (weight, height, resting heart rate).
 * - `workout` and `sleep`: a stretch of time with detail.
 */
export type HealthReadKind = "total" | "average" | "reading" | "workout" | "sleep";

/** TrackCore's code for each type, as the API names it. */
export type TrackCoreHealthType =
  | "steps"
  | "heart_rate"
  | "resting_heart_rate"
  | "active_energy_burned"
  | "distance_walking_running"
  | "body_mass"
  | "height"
  | "water"
  | "workout"
  | "sleep";

/** Every type, in the order a sync reads them. */
export const HEALTH_TYPES: readonly TrackCoreHealthType[] = [
  "steps",
  "heart_rate",
  "resting_heart_rate",
  "active_energy_burned",
  "distance_walking_running",
  "body_mass",
  "height",
  "water",
  "workout",
  "sleep",
];

const KINDS: Readonly<Record<TrackCoreHealthType, HealthReadKind>> = {
  steps: "total",
  heart_rate: "average",
  resting_heart_rate: "reading",
  active_energy_burned: "total",
  distance_walking_running: "total",
  body_mass: "reading",
  height: "reading",
  water: "total",
  workout: "workout",
  sleep: "sleep",
};

export function healthKind(type: TrackCoreHealthType): HealthReadKind {
  return KINDS[type];
}

/** Where a value came from, as TrackCore stores it. */
export interface HealthSource {
  readonly native_type?: string | null;
  readonly device?: string | null;
  readonly source_app?: string | null;
}

/** One record of an upload. The same shape `healthData.log` takes. */
export interface HealthRecordInput {
  readonly type: string;
  /** A decimal as text. Left out for a workout and a sleep. */
  readonly value?: string;
  readonly startAt: string;
  readonly endAt?: string;
  readonly recordId?: string;
  readonly source?: HealthSource;
  readonly workout?: {
    readonly activity: string;
    readonly energyKcal?: string;
    readonly distanceM?: string;
  };
  readonly sleep?: {
    readonly stages: readonly { readonly stage: string; readonly startAt: string; readonly endAt: string }[];
  };
}

/** One record TrackCore refused, by its place in the batch it was sent in. */
export interface HealthRejection {
  readonly index: number;
  readonly code: string;
  readonly parameter?: string;
}

/** The part of an upload's answer a sync reads. */
export interface HealthUploadCounts {
  readonly accepted: number;
  readonly duplicates_ignored: number;
  readonly rejections: readonly HealthRejection[];
}

/**
 * What a sync sends through. `client.healthData` of `@trackcore/react-native`
 * is one, and so is `TrackCore.instance.healthData`.
 */
export interface HealthUploader {
  log(params: {
    readonly records: readonly HealthRecordInput[];
    readonly platform: "healthkit" | "health_connect";
    readonly timezone: string;
  }): Promise<HealthUploadCounts>;
}
