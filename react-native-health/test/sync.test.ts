import { InMemoryHealthSyncCursorStore } from "../src/cursors";
import type {
  HealthAvailability,
  HealthInterval,
  HealthReading,
  HealthSleepSegment,
  HealthStore,
  HealthWorkoutReading,
} from "../src/store";
import { TrackCoreHealthSync } from "../src/sync";
import { HEALTH_TYPES, type HealthRecordInput, type HealthUploadCounts, type TrackCoreHealthType } from "../src/types";

const utc = (day: number, hour: number, minute = 0): Date => new Date(Date.UTC(2026, 10, day, hour, minute));

/** A health store that answers from lists and remembers what it was asked. */
class FakeStore implements HealthStore {
  platform: "healthkit" | "health_connect" = "healthkit";
  totals: Partial<Record<TrackCoreHealthType, HealthInterval[]>> = {};
  values: Partial<Record<TrackCoreHealthType, HealthReading[]>> = {};
  exercise: HealthWorkoutReading[] = [];
  nights: HealthSleepSegment[] = [];
  refused = new Set<TrackCoreHealthType>();
  asked: string[] = [];
  accessAskedFor: readonly TrackCoreHealthType[] | null = null;

  async availability(): Promise<HealthAvailability> {
    return "available";
  }
  async openInstall(): Promise<void> {}
  async requestAccess(types: readonly TrackCoreHealthType[]): Promise<boolean> {
    this.accessAskedFor = types;
    return true;
  }
  async hasAccess(): Promise<null> {
    return null;
  }
  async intervals(type: TrackCoreHealthType, from: Date, _to: Date, stepMinutes: number): Promise<HealthInterval[]> {
    this.asked.push(`${type} ${from.toISOString()} ${stepMinutes}`);
    if (this.refused.has(type)) throw new Error("not allowed");
    return this.totals[type] ?? [];
  }
  async readings(type: TrackCoreHealthType, from: Date): Promise<HealthReading[]> {
    this.asked.push(`${type} ${from.toISOString()}`);
    return this.values[type] ?? [];
  }
  async workouts(from: Date): Promise<HealthWorkoutReading[]> {
    this.asked.push(`workout ${from.toISOString()}`);
    return this.exercise;
  }
  async sleepSegments(from: Date): Promise<HealthSleepSegment[]> {
    this.asked.push(`sleep ${from.toISOString()}`);
    return this.nights;
  }
}

interface Upload {
  readonly records: readonly HealthRecordInput[];
  readonly platform: string;
  readonly timezone: string;
}

const counts = (accepted: number, more: Partial<HealthUploadCounts> = {}): HealthUploadCounts => ({
  accepted,
  duplicates_ignored: 0,
  rejections: [],
  ...more,
});

describe("TrackCoreHealthSync", () => {
  let store: FakeStore;
  let uploads: Upload[];
  let cursors: InMemoryHealthSyncCursorStore;
  let now: Date;

  const build = (log?: (upload: Upload) => Promise<HealthUploadCounts>, externalId = "user_1"): TrackCoreHealthSync =>
    new TrackCoreHealthSync({
      client: {
        externalId,
        healthData: {
          log:
            log ??
            (async (upload) => {
              uploads.push(upload);
              return counts(upload.records.length);
            }),
        },
      },
      store,
      cursors,
      clock: () => now,
    });

  beforeEach(() => {
    store = new FakeStore();
    uploads = [];
    cursors = new InMemoryHealthSyncCursorStore();
    now = utc(12, 9, 7);
  });

  it("reads and sends every kind of value, with the platform and the zone", async () => {
    store.totals.steps = [{ start: utc(12, 8), end: utc(12, 8, 15), value: 300 }];
    store.values.body_mass = [{ id: "w", at: utc(12, 7), value: 82.4 }];
    store.exercise = [{ id: "r", start: utc(11, 18), end: utc(11, 18, 45), activity: "running" }];
    store.nights = [{ stage: "light", start: utc(11, 23), end: utc(12, 6), sourceApp: "a", device: "Watch" }];

    const result = await build().sync({ timezone: "Europe/London" });

    expect(result.ok).toBe(true);
    expect(result.stoppedBy).toBeNull();
    expect(Object.keys(result.types)).toEqual([...HEALTH_TYPES]);
    expect(result.sent).toBe(4);
    expect(result.accepted).toBe(4);
    expect(uploads.map((upload) => upload.records[0]?.type)).toEqual(["steps", "body_mass", "workout", "sleep"]);
    expect(uploads.every((upload) => upload.platform === "healthkit" && upload.timezone === "Europe/London")).toBe(true);
    // A type with nothing new sends nothing at all.
    expect(result.types.water?.sent).toBe(0);
  });

  it("reads the look-back window on the first sync, from a quarter-hour", async () => {
    await build().sync({ timezone: "UTC", types: ["steps", "sleep"] });
    // 30 days before 09:07 on the 12th, floored to the quarter-hour.
    expect(store.asked[0]).toBe("steps 2026-10-13T09:00:00.000Z 15");
    // Sleep is read from a day earlier still, so a night is seen whole.
    expect(store.asked[1]).toBe("sleep 2026-10-12T09:07:00.000Z");
  });

  it("reads from a day before the last sync on the next one", async () => {
    const health = build();
    await health.sync({ timezone: "UTC", types: ["steps"] });
    now = utc(14, 20, 31);
    await health.sync({ timezone: "UTC", types: ["steps"] });
    expect(store.asked[1]).toBe("steps 2026-11-11T09:00:00.000Z 15");
    expect(await cursors.read("user_1", "steps")).toEqual(utc(14, 20, 31));
  });

  it("starts another user on the same phone from the beginning", async () => {
    await build().sync({ timezone: "UTC", types: ["steps"] });
    await build(undefined, "user_2").sync({ timezone: "UTC", types: ["steps"] });
    expect(store.asked[1]).toBe(store.asked[0]);
  });

  it("sends a long history in batches", async () => {
    const quarter = 15 * 60_000;
    store.totals.steps = Array.from({ length: 1201 }, (_, i) => ({
      start: new Date(utc(1, 0).getTime() + i * quarter),
      end: new Date(utc(1, 0).getTime() + (i + 1) * quarter),
      value: i,
    }));
    const result = await build().sync({ timezone: "UTC", types: ["steps"] });
    expect(uploads.map((upload) => upload.records.length)).toEqual([500, 500, 201]);
    expect(result.types.steps?.sent).toBe(1201);
    expect(result.accepted).toBe(1201);
  });

  it("does not let a type that cannot be read stop the others, and tries it again", async () => {
    store.refused.add("steps");
    store.totals.water = [{ start: utc(12, 8), end: utc(12, 8, 15), value: 250 }];

    const result = await build().sync({ timezone: "UTC", types: ["steps", "water"] });

    expect(result.ok).toBe(false);
    expect(result.stoppedBy).toBeNull();
    expect(result.types.steps?.error).toBeInstanceOf(Error);
    expect(result.types.water?.accepted).toBe(1);
    expect(await cursors.read("user_1", "steps")).toBeNull();
    expect(await cursors.read("user_1", "water")).toEqual(now);
  });

  it("stops when an upload is refused and leaves the time where it was", async () => {
    store.totals.steps = [{ start: utc(12, 8), end: utc(12, 8, 15), value: 300 }];
    let calls = 0;
    const health = build(async () => {
      calls += 1;
      throw new Error("dpa_required");
    });

    const result = await health.sync({ timezone: "UTC" });

    expect(calls).toBe(1);
    expect(result.ok).toBe(false);
    expect(result.stoppedBy).toBeInstanceOf(Error);
    expect(Object.keys(result.types)).toEqual(["steps"]);
    expect(result.types.steps?.sent).toBe(1);
    expect(await cursors.read("user_1", "steps")).toBeNull();
  });

  it("reports duplicates and rejections without holding the sync back", async () => {
    store.values.resting_heart_rate = [
      { id: "a", at: utc(12, 6), value: 58 },
      { id: "b", at: utc(12, 7), value: 2 },
    ];
    const health = build(async () =>
      counts(0, { duplicates_ignored: 1, rejections: [{ index: 1, code: "out_of_range", parameter: "value" }] }),
    );
    const result = await health.sync({ timezone: "UTC", types: ["resting_heart_rate"] });
    const resting = result.types.resting_heart_rate;
    expect(resting?.ok).toBe(true);
    expect(resting?.duplicatesIgnored).toBe(1);
    expect(resting?.rejections[0]?.code).toBe("out_of_range");
    expect(await cursors.read("user_1", "resting_heart_rate")).toEqual(now);
  });

  it("takes a bike ride out of Android's walking distance, and reads the workouts once", async () => {
    store.platform = "health_connect";
    const quarter = (minute: number, value: number): HealthInterval => ({ start: utc(12, 9, minute), end: utc(12, 9, minute + 15), value });
    store.totals.distance_walking_running = [quarter(0, 6200), quarter(15, 6200), quarter(30, 200)];
    store.exercise = [
      { id: "ride", start: utc(12, 9, 0), end: utc(12, 9, 30), activity: "BIKING", distanceM: 12_000 },
      { id: "run", start: utc(12, 9, 30), end: utc(12, 9, 45), activity: "RUNNING", distanceM: 200 },
    ];
    const result = await build().sync({ timezone: "UTC", types: ["distance_walking_running", "workout"] });
    expect(result.ok).toBe(true);
    expect(uploads[0]?.records.map((record) => `${record.startAt} ${record.value}`)).toEqual([
      "2026-11-12T09:00:00.000Z 200",
      "2026-11-12T09:15:00.000Z 200",
      "2026-11-12T09:30:00.000Z 200",
    ]);
    // Both workouts are still sent as workouts, the ride's distance with it.
    expect(uploads[1]?.records.map((record) => `${record.recordId} ${record.workout?.distanceM}`)).toEqual(["ride 12000", "run 200"]);
    expect(store.asked.filter((each) => each.startsWith("workout")).length).toBe(1);

    // On an iPhone the distance is already walking and running only.
    store.platform = "healthkit";
    uploads.length = 0;
    cursors = new InMemoryHealthSyncCursorStore();
    await build().sync({ timezone: "UTC", types: ["distance_walking_running"] });
    expect(uploads[0]?.records.map((record) => record.value)).toEqual(["6200", "6200", "200"]);
  });

  it("still syncs Android's distance when workouts cannot be read", async () => {
    store.platform = "health_connect";
    store.totals.distance_walking_running = [{ start: utc(12, 9, 0), end: utc(12, 9, 15), value: 640 }];
    store.workouts = async () => {
      throw new Error("not allowed");
    };
    const result = await build().sync({ timezone: "UTC", types: ["distance_walking_running"] });
    expect(result.ok).toBe(true);
    expect(uploads[0]?.records.map((record) => record.value)).toEqual(["640"]);
  });

  it("asks for access to every type unless some are named", async () => {
    const health = build();
    await health.requestAccess();
    expect(store.accessAskedFor).toEqual(HEALTH_TYPES);
    await health.requestAccess(["sleep"]);
    expect(store.accessAskedFor).toEqual(["sleep"]);
    expect(await health.hasAccess()).toBeNull();
  });

  it("has no health store where the platform has none", async () => {
    const health = new TrackCoreHealthSync({ client: { healthData: { log: async () => counts(0) } } });
    expect(await health.availability()).toBe("unavailable");
    const result = await health.sync({ timezone: "UTC", types: ["steps"] });
    expect(result.ok).toBe(false);
    expect(result.types.steps?.error).toBeInstanceOf(Error);
  });
});
