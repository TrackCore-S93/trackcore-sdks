/**
 * The Health Connect reader against a stand-in for the library. The shapes
 * are the library's own: `tsc` checks this package's calls against its types.
 */

const calls: Record<string, unknown[][]> = {};
const answers: Record<string, (...args: never[]) => unknown> = {};
const stub = (name: string) => (...args: unknown[]) => {
  (calls[name] ??= []).push(args);
  const answer = answers[name];
  return Promise.resolve(answer === undefined ? undefined : (answer as (...a: unknown[]) => unknown)(...args));
};
const opened: string[] = [];

jest.mock("react-native", () => ({ Linking: { openURL: async (url: string) => void opened.push(url) } }));
jest.mock("react-native-health-connect", () => ({
  ExerciseType: { OTHER_WORKOUT: 0, BIKING: 8, RUNNING: 56, STRENGTH_TRAINING: 70 },
  SdkAvailabilityStatus: { SDK_UNAVAILABLE: 1, SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED: 2, SDK_AVAILABLE: 3 },
  SleepStageType: { UNKNOWN: 0, AWAKE: 1, SLEEPING: 2, OUT_OF_BED: 3, LIGHT: 4, DEEP: 5, REM: 6 },
  aggregateGroupByDuration: stub("aggregateGroupByDuration"),
  aggregateRecord: stub("aggregateRecord"),
  getGrantedPermissions: stub("getGrantedPermissions"),
  getSdkStatus: stub("getSdkStatus"),
  initialize: stub("initialize"),
  readRecords: stub("readRecords"),
  requestPermission: stub("requestPermission"),
}));

import { HealthConnectStore } from "../src/healthConnect";

const utc = (day: number, hour: number, minute = 0): Date => new Date(Date.UTC(2026, 10, day, hour, minute));
const iso = (day: number, hour: number, minute = 0): string => utc(day, hour, minute).toISOString();
const fitbit = { id: "r1", dataOrigin: "com.fitbit.FitbitMobile", device: { manufacturer: "Google", model: "Pixel Watch" } };

describe("HealthConnectStore", () => {
  let store: HealthConnectStore;

  beforeEach(() => {
    store = new HealthConnectStore();
    for (const name of Object.keys(calls)) delete calls[name];
    for (const name of Object.keys(answers)) delete answers[name];
    answers["initialize"] = () => true;
    opened.length = 0;
  });

  it("says when Health Connect is ready, missing or out of date", async () => {
    answers["getSdkStatus"] = () => 3;
    expect(await store.availability()).toBe("available");
    answers["getSdkStatus"] = () => 2;
    expect(await store.availability()).toBe("needs_install");
    answers["getSdkStatus"] = () => 1;
    expect(await store.availability()).toBe("unavailable");
    await store.openInstall();
    expect(opened).toEqual(["market://details?id=com.google.android.apps.healthdata"]);
    expect(store.platform).toBe("health_connect");
  });

  it("asks to read each record type once, and says whether all were allowed", async () => {
    answers["requestPermission"] = () => [{ accessType: "read", recordType: "Steps" }];
    expect(await store.requestAccess(["steps", "sleep"])).toBe(false);
    expect(calls["requestPermission"]?.[0]?.[0]).toEqual([
      { accessType: "read", recordType: "Steps" },
      { accessType: "read", recordType: "SleepSession" },
    ]);
    answers["getGrantedPermissions"] = () => [
      { accessType: "read", recordType: "Steps" },
      { accessType: "write", recordType: "SleepSession" },
    ];
    expect(await store.hasAccess(["steps"])).toBe(true);
    expect(await store.hasAccess(["steps", "sleep"])).toBe(false);
    // The library is started once, however many calls are made.
    expect(calls["initialize"]).toHaveLength(1);
  });

  it("reads steps as totals over quarter-hours", async () => {
    answers["aggregateGroupByDuration"] = () => [
      { startTime: iso(11, 8), endTime: iso(11, 8, 15), result: { COUNT_TOTAL: 412, dataOrigins: [] } },
      { startTime: iso(11, 8, 15), endTime: iso(11, 8, 30), result: { dataOrigins: [] } },
      // What a phone really answers for a stretch with no steps in it.
      { startTime: iso(11, 8, 30), endTime: iso(11, 8, 45), result: { COUNT_TOTAL: 0, dataOrigins: [] } },
    ];
    expect(await store.intervals("steps", utc(11, 8), utc(11, 9), 15)).toEqual([
      { start: utc(11, 8), end: utc(11, 8, 15), value: 412 },
    ]);
    expect(calls["aggregateGroupByDuration"]?.[0]?.[0]).toEqual({
      recordType: "Steps",
      timeRangeFilter: { operator: "between", startTime: iso(11, 8), endTime: iso(11, 9) },
      timeRangeSlicer: { duration: "MINUTES", length: 15 },
    });
  });

  it("reads each total in TrackCore's unit, and no average where nothing was measured", async () => {
    answers["aggregateGroupByDuration"] = (request: { recordType: string }) => {
      const result = {
        ActiveCaloriesBurned: { ACTIVE_CALORIES_TOTAL: { inKilocalories: 12.5, inCalories: 12500 } },
        Distance: { DISTANCE: { inMeters: 840, inKilometers: 0.84 } },
        Hydration: { VOLUME_TOTAL: { inMilliliters: 250, inLiters: 0.25 } },
        HeartRate: { BPM_AVG: 0, BPM_MAX: 0, BPM_MIN: 0, MEASUREMENTS_COUNT: 0 },
      }[request.recordType];
      return [{ startTime: iso(11, 8), endTime: iso(11, 8, 15), result }];
    };
    expect((await store.intervals("active_energy_burned", utc(11, 8), utc(11, 9), 15))[0]?.value).toBe(12.5);
    expect((await store.intervals("distance_walking_running", utc(11, 8), utc(11, 9), 15))[0]?.value).toBe(840);
    expect((await store.intervals("water", utc(11, 8), utc(11, 9), 15))[0]?.value).toBe(250);
    expect(await store.intervals("heart_rate", utc(11, 8), utc(11, 9), 15)).toEqual([]);
    await expect(store.intervals("body_mass", utc(11, 8), utc(11, 9), 15)).rejects.toThrow("not read in stretches");
  });

  it("reads every page of weights, in kilograms", async () => {
    answers["readRecords"] = (_type: string, options: { pageToken?: string }) =>
      options.pageToken === undefined
        ? { records: [{ time: iso(11, 7), weight: { inKilograms: 82.4 }, metadata: fitbit }], pageToken: "next" }
        : // The last page of a real phone carries a null token, not a missing one.
          { records: [{ time: iso(12, 7), weight: { inKilograms: 82.1 }, metadata: { id: "r2" } }], pageToken: null };
    expect(await store.readings("body_mass", utc(10, 0), utc(13, 0))).toEqual([
      { id: "r1", at: utc(11, 7), value: 82.4, sourceApp: "com.fitbit.FitbitMobile", device: "Google Pixel Watch" },
      { id: "r2", at: utc(12, 7), value: 82.1, sourceApp: undefined, device: undefined },
    ]);
    expect(calls["readRecords"]).toHaveLength(2);
    expect(calls["readRecords"]?.[0]).toEqual([
      "Weight",
      { timeRangeFilter: { operator: "between", startTime: iso(10, 0), endTime: iso(13, 0) }, ascendingOrder: true, pageSize: 1000 },
    ]);
    expect((calls["readRecords"]?.[1]?.[1] as { pageToken: string }).pageToken).toBe("next");
  });

  it("reads a workout with the energy and distance recorded over it by the same app", async () => {
    const records: Record<string, unknown[]> = {
      ExerciseSession: [
        { startTime: iso(11, 18), endTime: iso(11, 18, 45), exerciseType: 56, metadata: fitbit },
        // An app that recorded the total energy and no active energy.
        { startTime: iso(11, 12), endTime: iso(11, 12, 30), exerciseType: 8, metadata: { id: "r5", dataOrigin: "com.bike" } },
        { startTime: iso(11, 7), endTime: iso(11, 7, 30), exerciseType: 4242, metadata: { id: "r9" } },
      ],
      "ActiveCaloriesBurned/com.fitbit.FitbitMobile": [
        { energy: { inKilocalories: 200 } },
        { energy: { inKilocalories: 212 } },
      ],
      "TotalCaloriesBurned/com.fitbit.FitbitMobile": [{ energy: { inKilocalories: 470 } }],
      "Distance/com.fitbit.FitbitMobile": [{ distance: { inMeters: 7000 } }, { distance: { inMeters: 200 } }],
      "TotalCaloriesBurned/com.bike": [{ energy: { inKilocalories: 300 } }],
    };
    answers["readRecords"] = (recordType: string, options: { dataOriginFilter?: string[] }) => {
      if (recordType === "Distance" && options.dataOriginFilter?.[0] === "com.bike") throw new Error("no permission");
      const origin = options.dataOriginFilter?.[0];
      return { records: records[origin === undefined ? recordType : `${recordType}/${origin}`] ?? [], pageToken: null };
    };
    expect(await store.workouts(utc(11, 0), utc(12, 0))).toEqual([
      // Active energy where the app recorded it, as Apple Health gives.
      { id: "r1", start: utc(11, 18), end: utc(11, 18, 45), activity: "RUNNING", energyKcal: 412, distanceM: 7200, sourceApp: "com.fitbit.FitbitMobile", device: "Google Pixel Watch" },
      // The total where that is all there is. Reading the distance failed: the workout goes without it.
      { id: "r5", start: utc(11, 12), end: utc(11, 12, 30), activity: "BIKING", energyKcal: 300, distanceM: undefined, sourceApp: "com.bike", device: undefined },
      // No app named: nothing can be told apart as this workout's own.
      { id: "r9", start: utc(11, 7), end: utc(11, 7, 30), activity: "other", energyKcal: undefined, distanceM: undefined, sourceApp: undefined, device: undefined },
    ]);
    expect(calls["readRecords"]?.[1]).toEqual([
      "ActiveCaloriesBurned",
      {
        timeRangeFilter: { operator: "between", startTime: iso(11, 18), endTime: iso(11, 18, 45) },
        ascendingOrder: true,
        pageSize: 1000,
        dataOriginFilter: ["com.fitbit.FitbitMobile"],
      },
    ]);
    // No read without an app to keep it to.
    expect(calls["readRecords"]?.every(([type, options]) => type === "ExerciseSession" || (options as { dataOriginFilter?: string[] }).dataOriginFilter !== undefined)).toBe(true);
  });

  it("asks for a workout's energy and distance with it, and does not require them", async () => {
    answers["requestPermission"] = () => [{ accessType: "read", recordType: "ExerciseSession" }];
    expect(await store.requestAccess(["workout"])).toBe(true);
    expect((calls["requestPermission"]?.[0]?.[0] as { recordType: string }[]).map((each) => each.recordType)).toEqual([
      "ExerciseSession",
      "ActiveCaloriesBurned",
      "TotalCaloriesBurned",
      "Distance",
    ]);

    // Asked for once each, when the type is wanted for itself as well.
    delete calls["requestPermission"];
    await store.requestAccess(["workout", "active_energy_burned", "distance_walking_running"]);
    expect((calls["requestPermission"]?.[0]?.[0] as { recordType: string }[]).map((each) => each.recordType)).toEqual([
      "ExerciseSession",
      "ActiveCaloriesBurned",
      "Distance",
      "TotalCaloriesBurned",
    ]);

    // Not asked for at all without workouts.
    delete calls["requestPermission"];
    await store.requestAccess(["steps"]);
    expect(calls["requestPermission"]?.[0]?.[0]).toEqual([{ accessType: "read", recordType: "Steps" }]);

    // An app that cannot ask for the detail still asks for the workouts.
    delete calls["requestPermission"];
    let asked = 0;
    answers["requestPermission"] = (wanted: { recordType: string }[]) => {
      asked += 1;
      if (wanted.length > 1) throw new Error("permission not declared in the manifest");
      return [{ accessType: "read", recordType: "ExerciseSession" }];
    };
    expect(await store.requestAccess(["workout"])).toBe(true);
    expect(asked).toBe(2);

    // And being able to read workouts does not wait on the detail.
    answers["getGrantedPermissions"] = () => [{ accessType: "read", recordType: "ExerciseSession" }];
    expect(await store.hasAccess(["workout"])).toBe(true);
  });

  it("reads a sleep as the time in bed and its stages", async () => {
    answers["readRecords"] = () => ({
      records: [
        {
          startTime: iso(11, 23),
          endTime: iso(12, 7),
          metadata: fitbit,
          stages: [
            { startTime: iso(11, 23), endTime: iso(11, 23, 20), stage: 1 },
            { startTime: iso(11, 23, 20), endTime: iso(12, 1), stage: 4 },
            { startTime: iso(12, 1), endTime: iso(12, 2, 30), stage: 5 },
            { startTime: iso(12, 2, 30), endTime: iso(12, 6), stage: 6 },
            { startTime: iso(12, 6), endTime: iso(12, 6, 30), stage: 7 },
            { startTime: iso(12, 6, 30), endTime: iso(12, 7), stage: 99 },
          ],
        },
        // A sleep an app wrote with no stages.
        { startTime: iso(12, 14), endTime: iso(12, 14, 40), metadata: { id: "nap" } },
      ],
    });
    const segments = await store.sleepSegments(utc(11, 12), utc(12, 18));
    expect(segments.map((segment) => segment.stage)).toEqual(["in_bed", "awake", "light", "deep", "rem", "awake", "unknown", "in_bed"]);
    expect(segments[0]).toEqual({ stage: "in_bed", start: utc(11, 23), end: utc(12, 7), sourceApp: "com.fitbit.FitbitMobile", device: "Google Pixel Watch" });
    expect(calls["readRecords"]?.[0]?.[0]).toBe("SleepSession");
  });
});
