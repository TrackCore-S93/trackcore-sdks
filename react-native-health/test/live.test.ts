/**
 * End to end against a running TrackCore gateway, over a real socket.
 *
 * Skipped unless `TRACKCORE_BASE_URL`, `TRACKCORE_SECRET_KEY` and
 * `TRACKCORE_SDK_PATH` (a built `@trackcore/sdk`, such as
 * `../typescript/dist/index.cjs`) are set, so `npm test` stays hermetic. The
 * key's customer needs the `health.sync` entitlement and a Data Processing
 * Agreement on file.
 *
 * The health store is a fake, because a test run has no phone. Everything
 * after it is real: the mapping, the batches, the SDK's request, the server's
 * validation and encryption, and the read back.
 */

import type { HealthInterval, HealthStore } from "../src/store";
import { TrackCoreHealthSync, type HealthSyncClient } from "../src/sync";
import type { TrackCoreHealthType } from "../src/types";

const baseUrl = process.env["TRACKCORE_BASE_URL"];
const secret = process.env["TRACKCORE_SECRET_KEY"];
const sdkPath = process.env["TRACKCORE_SDK_PATH"];
const live = baseUrl !== undefined && secret !== undefined && sdkPath !== undefined;

/** Yesterday, so every instant is in the past and inside the window. */
const day = new Date(Math.floor(Date.now() / 86_400_000) * 86_400_000 - 86_400_000);
const at = (hour: number, minute = 0): Date => new Date(day.getTime() + hour * 3_600_000 + minute * 60_000);
const within = <T extends { start: Date }>(from: Date, to: Date, all: T[]): T[] =>
  all.filter((one) => one.start.getTime() >= from.getTime() && one.start.getTime() < to.getTime());

function phone(steps: HealthInterval[]): HealthStore {
  const watch = { sourceApp: "com.apple.health", device: "Watch" };
  return {
    platform: "healthkit",
    availability: async () => "available",
    openInstall: async () => {},
    requestAccess: async () => true,
    hasAccess: async () => null,
    intervals: async (type: TrackCoreHealthType, from, to) =>
      within(
        from,
        to,
        type === "steps"
          ? steps
          : type === "heart_rate"
            ? [{ start: at(8), end: at(8, 15), value: 62.04 }]
            : type === "water"
              ? [{ start: at(8), end: at(8, 15), value: 250 }]
              : [],
      ),
    readings: async (type) =>
      type === "body_mass"
        ? [{ id: "HK-W-1", at: at(7), value: 82.4, sourceApp: "com.withings.wiScaleNG" }]
        : type === "resting_heart_rate"
          ? [
              { id: "HK-R-1", at: at(6), value: 54, device: "Watch" },
              // A broken reading: the server refuses it and keeps the rest.
              { id: "HK-R-2", at: at(6, 30), value: 2, device: "Watch" },
            ]
          : [],
    workouts: async () => [
      { id: "HK-RUN-1", start: at(10), end: at(10, 45), activity: "running", energyKcal: 412, distanceM: 7200, ...watch },
    ],
    sleepSegments: async (from, to) =>
      within(from, to, [
        { stage: "awake", start: at(-1), end: at(-1, 20), ...watch },
        { stage: "light", start: at(-1, 20), end: at(1), ...watch },
        { stage: "deep", start: at(1), end: at(2, 30), ...watch },
        { stage: "rem", start: at(2, 30), end: at(5, 40), ...watch },
      ]),
  };
}

(live ? it : it.skip)("a phone's health data reaches TrackCore and reads back", async () => {
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const sdk = require(sdkPath as string) as { TrackCore: new (options: { apiKey: string; baseUrl: string }) => any };
  const client = new sdk.TrackCore({ apiKey: secret as string, baseUrl: baseUrl as string });
  const user = `health_rn_live_${Date.now()}`;
  client.setUser(user);
  const through: HealthSyncClient = { healthData: client.healthData, externalId: user };

  const steps: HealthInterval[] = [
    { start: at(8), end: at(8, 15), value: 412.4 },
    { start: at(8, 15), end: at(8, 30), value: 96 },
    { start: at(9), end: at(9, 15), value: 1500 },
  ];
  // Each sync reads three days again, so the second one meets everything
  // the first one stored.
  const health = new TrackCoreHealthSync({ client: through, store: phone(steps), overlapDays: 3 });

  const first = await health.sync({ timezone: "UTC" });
  expect(first.stoppedBy).toBeNull();
  expect(first.ok).toBe(true);
  expect(first.types.steps?.accepted).toBe(3);
  expect(first.types.heart_rate?.accepted).toBe(1);
  expect(first.types.water?.accepted).toBe(1);
  expect(first.types.body_mass?.accepted).toBe(1);
  expect(first.types.workout?.accepted).toBe(1);
  expect(first.types.sleep?.accepted).toBe(1);
  expect(first.types.resting_heart_rate?.accepted).toBe(1);
  expect(first.types.resting_heart_rate?.rejections[0]?.code).toBe("out_of_range");

  // The same phone again: nothing new, nothing stored twice.
  const second = await health.sync({ timezone: "UTC" });
  expect(second.ok).toBe(true);
  expect(second.accepted).toBe(0);
  expect(second.types.steps?.duplicatesIgnored).toBe(3);
  expect(second.types.sleep?.duplicatesIgnored).toBe(1);
  expect(second.types.workout?.duplicatesIgnored).toBe(1);

  const date = day.toISOString().slice(0, 10);
  const daily = await client.healthData.daily({ from: date, to: date });
  const values = daily.days[0].values;
  expect(String(values.steps.value)).toBe("2008");
  expect(String(values.water.value)).toBe("250");
  expect(String(values.body_mass.value)).toBe("82.4");
  expect(String(values.workout.value)).toBe("45");
  expect(values.workout.unit).toBe("min");
  // 100 + 90 + 190 minutes asleep, on the day the night ended.
  expect(String(values.sleep.value)).toBe("380");
  expect(values.sleep.unit).toBe("min");

  const page = await client.healthData.records({ types: ["workout", "sleep"] });
  const run = page.records.find((record: { type: string }) => record.type === "workout");
  expect(run.record_id).toBe("HK-RUN-1");
  expect(run.source.platform).toBe("healthkit");
  expect(run.source.device).toBe("Watch");
  expect(run.workout.activity).toBe("running");
  expect(String(run.workout.energy_kcal)).toBe("412");
  expect(String(run.workout.distance_m)).toBe("7200");
  const night = page.records.find((record: { type: string }) => record.type === "sleep");
  expect(night.local_date).toBe(date);
  expect(night.sleep.stages.map((stage: { stage: string }) => stage.stage)).toEqual(["awake", "light", "deep", "rem"]);
  expect(night.workout).toBeUndefined();

  // A watch that synced late: one stretch has more steps now.
  steps[1] = { start: at(8, 15), end: at(8, 30), value: 296 };
  const third = await health.sync({ timezone: "UTC", types: ["steps"] });
  expect(third.types.steps?.accepted).toBe(1);
  expect(third.types.steps?.duplicatesIgnored).toBe(2);
  const corrected = await client.healthData.daily({ from: date, to: date, types: ["steps"] });
  expect(String(corrected.days[0].values.steps.value)).toBe("2208");
  expect(corrected.days[0].values.steps.records).toBe(3);
});
