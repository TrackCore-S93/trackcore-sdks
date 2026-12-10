/**
 * The Apple Health reader against a stand-in for the library. The shapes are
 * the library's own: `tsc` checks this package's calls against its types.
 */

const calls: Record<string, unknown[][]> = {};
const answers: Record<string, unknown> = {};
const stub = (name: string) => (...args: unknown[]) => {
  (calls[name] ??= []).push(args);
  return Promise.resolve(answers[name]);
};

jest.mock("@kingstinct/react-native-healthkit", () => ({
  CategoryValueSleepAnalysis: { inBed: 0, asleepUnspecified: 1, asleep: 1, awake: 2, asleepCore: 3, asleepDeep: 4, asleepREM: 5 },
  WorkoutActivityType: { 13: "cycling", 37: "running", 50: "traditionalStrengthTraining", cycling: 13, running: 37 },
  isHealthDataAvailableAsync: stub("isHealthDataAvailableAsync"),
  requestAuthorization: stub("requestAuthorization"),
  queryStatisticsCollectionForQuantity: stub("queryStatisticsCollectionForQuantity"),
  queryQuantitySamples: stub("queryQuantitySamples"),
  queryWorkoutSamples: stub("queryWorkoutSamples"),
  queryCategorySamples: stub("queryCategorySamples"),
}));

import { HealthKitStore } from "../src/healthkit";

const utc = (day: number, hour: number, minute = 0): Date => new Date(Date.UTC(2026, 10, day, hour, minute));
const watch = { sourceRevision: { source: { name: "Health", bundleIdentifier: "com.apple.health" }, productType: "Watch7,1" }, device: { name: "Apple Watch" } };

describe("HealthKitStore", () => {
  const store = new HealthKitStore();

  beforeEach(() => {
    for (const name of Object.keys(calls)) delete calls[name];
  });

  it("says whether Apple Health is there, and never what it may read", async () => {
    answers["isHealthDataAvailableAsync"] = true;
    expect(await store.availability()).toBe("available");
    answers["isHealthDataAvailableAsync"] = false;
    expect(await store.availability()).toBe("unavailable");
    expect(await store.hasAccess()).toBeNull();
    expect(store.platform).toBe("healthkit");
  });

  it("asks to read each type by HealthKit's name for it", async () => {
    answers["requestAuthorization"] = true;
    expect(await store.requestAccess(["steps", "heart_rate", "workout", "sleep"])).toBe(true);
    expect(calls["requestAuthorization"]?.[0]?.[0]).toEqual({
      toRead: [
        "HKQuantityTypeIdentifierStepCount",
        "HKQuantityTypeIdentifierHeartRate",
        "HKWorkoutTypeIdentifier",
        "HKCategoryTypeIdentifierSleepAnalysis",
      ],
    });
  });

  it("reads steps as sums over stretches counted from the start", async () => {
    answers["queryStatisticsCollectionForQuantity"] = [
      { startDate: utc(11, 8), endDate: utc(11, 8, 15), sumQuantity: { unit: "count", quantity: 412 }, sources: [] },
      // A stretch HealthKit hands back with nothing in it.
      { startDate: utc(11, 8, 15), endDate: utc(11, 8, 30), sources: [] },
    ];
    const intervals = await store.intervals("steps", utc(11, 8), utc(11, 9), 15);
    expect(intervals).toEqual([{ start: utc(11, 8), end: utc(11, 8, 15), value: 412 }]);
    expect(calls["queryStatisticsCollectionForQuantity"]?.[0]).toEqual([
      "HKQuantityTypeIdentifierStepCount",
      ["cumulativeSum"],
      utc(11, 8),
      { minute: 15 },
      { filter: { date: { startDate: utc(11, 8), endDate: utc(11, 9) } }, unit: "count" },
    ]);
  });

  it("reads heart rate as averages in beats a minute, and water in millilitres", async () => {
    answers["queryStatisticsCollectionForQuantity"] = [
      { startDate: utc(11, 8), endDate: utc(11, 8, 15), averageQuantity: { unit: "count/min", quantity: 71.4 }, sources: [] },
    ];
    expect((await store.intervals("heart_rate", utc(11, 8), utc(11, 9), 15))[0]?.value).toBe(71.4);
    await store.intervals("water", utc(11, 8), utc(11, 9), 15);
    const [heart, water] = calls["queryStatisticsCollectionForQuantity"] ?? [];
    expect(heart?.[1]).toEqual(["discreteAverage"]);
    expect((heart?.[4] as { unit: string }).unit).toBe("count/min");
    expect(water?.[0]).toBe("HKQuantityTypeIdentifierDietaryWater");
    expect((water?.[4] as { unit: string }).unit).toBe("mL");
  });

  it("reads a weight with its id and where it came from, with no limit", async () => {
    answers["queryQuantitySamples"] = [{ uuid: "A1", startDate: utc(11, 7), endDate: utc(11, 7), quantity: 82.4, ...watch }];
    expect(await store.readings("body_mass", utc(10, 0), utc(12, 0))).toEqual([
      { id: "A1", at: utc(11, 7), value: 82.4, sourceApp: "com.apple.health", device: "Apple Watch" },
    ]);
    expect(calls["queryQuantitySamples"]?.[0]).toEqual([
      "HKQuantityTypeIdentifierBodyMass",
      { filter: { date: { startDate: utc(10, 0), endDate: utc(12, 0) } }, limit: 0, ascending: true, unit: "kg" },
    ]);
    await expect(store.readings("sleep", utc(10, 0), utc(12, 0))).rejects.toThrow("not a quantity");
  });

  it("reads a workout with its activity by name", async () => {
    answers["queryWorkoutSamples"] = [
      {
        uuid: "W1",
        startDate: utc(11, 18),
        endDate: utc(11, 18, 45),
        workoutActivityType: 37,
        totalEnergyBurned: { unit: "kcal", quantity: 412 },
        totalDistance: { unit: "meters", quantity: 7200 },
        ...watch,
      },
      { uuid: "W2", startDate: utc(11, 7), endDate: utc(11, 7, 30), workoutActivityType: 9999, sourceRevision: { source: {}, productType: "iPhone17,1" } },
    ];
    expect(await store.workouts(utc(11, 0), utc(12, 0))).toEqual([
      { id: "W1", start: utc(11, 18), end: utc(11, 18, 45), activity: "running", energyKcal: 412, distanceM: 7200, sourceApp: "com.apple.health", device: "Apple Watch" },
      { id: "W2", start: utc(11, 7), end: utc(11, 7, 30), activity: "other", energyKcal: undefined, distanceM: undefined, sourceApp: undefined, device: "iPhone17,1" },
    ]);
  });

  it("reads sleep as a stretch per stage", async () => {
    answers["queryCategorySamples"] = [
      { uuid: "1", startDate: utc(11, 23), endDate: utc(12, 7), value: 0, ...watch },
      { uuid: "2", startDate: utc(11, 23, 20), endDate: utc(12, 1), value: 3, ...watch },
      { uuid: "3", startDate: utc(12, 1), endDate: utc(12, 2, 30), value: 4, ...watch },
      { uuid: "4", startDate: utc(12, 2, 30), endDate: utc(12, 6), value: 5, ...watch },
      { uuid: "5", startDate: utc(12, 6), endDate: utc(12, 6, 20), value: 2, ...watch },
      { uuid: "6", startDate: utc(12, 6, 20), endDate: utc(12, 7), value: 1, ...watch },
      { uuid: "7", startDate: utc(12, 7), endDate: utc(12, 8), value: 42, ...watch },
    ];
    const segments = await store.sleepSegments(utc(11, 12), utc(12, 12));
    expect(segments.map((segment) => segment.stage)).toEqual(["in_bed", "light", "deep", "rem", "awake", "asleep"]);
    expect(segments[0]).toEqual({ stage: "in_bed", start: utc(11, 23), end: utc(12, 7), sourceApp: "com.apple.health", device: "Apple Watch" });
    expect(calls["queryCategorySamples"]?.[0]?.[0]).toBe("HKCategoryTypeIdentifierSleepAnalysis");
  });
});
