/**
 * TrackCore health sync for React Native.
 *
 * Optional. `@trackcore/react-native` does not depend on this package, so an
 * app that does not sync health data links neither HealthKit nor Health
 * Connect.
 *
 * Importing it puts each health store on `TrackCore.instance`, under its own name:
 *
 * ```ts
 * import "@trackcore/react-native-health";
 *
 * // On an iPhone
 * await TrackCore.instance.healthKit.requestAccess();
 * await TrackCore.instance.healthKit.sync({ timezone: "Europe/London" });
 *
 * // On Android
 * await TrackCore.instance.healthConnect.requestAccess();
 * await TrackCore.instance.healthConnect.sync({ timezone: "Europe/London" });
 * ```
 */

import "./instance";

export type { HealthSyncSettings } from "./instance";
export { TrackCoreHealthSync } from "./sync";
export type { HealthSyncClient, HealthSyncResult, HealthTypeSync, TrackCoreHealthSyncOptions } from "./sync";
export { InMemoryHealthSyncCursorStore } from "./cursors";
export type { HealthSyncCursorStore } from "./cursors";
export { HEALTH_TYPES, healthKind } from "./types";
export type {
  HealthReadKind,
  HealthRecordInput,
  HealthRejection,
  HealthSource,
  HealthUploadCounts,
  HealthUploader,
  TrackCoreHealthType,
} from "./types";
export type {
  HealthAvailability,
  HealthInterval,
  HealthReading,
  HealthSleepSegment,
  HealthStore,
  HealthStorePlatform,
  HealthWorkoutReading,
} from "./store";
export {
  HEALTH_STEP_MINUTES,
  INTERVAL_RECORD_ID,
  activitySlug,
  decimalOf,
  intervalRecords,
  quarterHourFloor,
  readingRecords,
  sleepRecords,
  sleepSessions,
  workoutRecords,
} from "./mapping";
export type { SleepSession } from "./mapping";
