/**
 * Real-world scenarios against a running TrackCore gateway.
 *
 * Skipped unless `TRACKCORE_BASE_URL`, `TRACKCORE_SECRET_KEY` and
 * `TRACKCORE_SDK_PATH` are set. Optional, for the refusal scenarios:
 * `TRACKCORE_NO_DPA_KEY` (a customer with `health.sync` and no agreement) and
 * `TRACKCORE_NO_ENTITLEMENT_KEY` (a customer without `health.sync`). Optional,
 * for the side-by-side scenario: `TRACKCORE_OLD_BASE_URL`, a previous build of
 * the gateway on the same database.
 *
 * The phone is a fake that holds what a health store would hold and can be
 * changed between syncs. Everything after it is real.
 */

import { InMemoryHealthSyncCursorStore } from "../src/cursors";
import type {
  HealthInterval,
  HealthReading,
  HealthSleepSegment,
  HealthStore,
  HealthWorkoutReading,
} from "../src/store";
import { TrackCoreHealthSync, type HealthSyncResult } from "../src/sync";
import type { TrackCoreHealthType } from "../src/types";

const env = (name: string): string | undefined => process.env[name];
const baseUrl = env("TRACKCORE_BASE_URL");
const secret = env("TRACKCORE_SECRET_KEY");
const sdkPath = env("TRACKCORE_SDK_PATH");
const live = baseUrl !== undefined && secret !== undefined && sdkPath !== undefined;
const scenario = live ? it : it.skip;
const given = (value: string | undefined) => (live && value !== undefined ? it : it.skip);

const HOUR = 3_600_000;
const DAY = 24 * HOUR;
const QUARTER = HOUR / 4;
/** Midnight UTC, `ago` days back. */
const day = (ago: number): Date => new Date(Math.floor(Date.now() / DAY) * DAY - ago * DAY);
const at = (ago: number, hour: number, minute = 0): Date => new Date(day(ago).getTime() + hour * HOUR + minute * 60_000);
const date = (when: Date): string => when.toISOString().slice(0, 10);
const quarter = (start: Date, value: number): HealthInterval => ({ start, end: new Date(start.getTime() + QUARTER), value });

/** A phone's health store, held in lists a scenario can change. */
class Phone implements HealthStore {
  platform: "healthkit" | "health_connect" = "healthkit";
  totals: Partial<Record<TrackCoreHealthType, HealthInterval[]>> = {};
  values: Partial<Record<TrackCoreHealthType, HealthReading[]>> = {};
  exercise: HealthWorkoutReading[] = [];
  nights: HealthSleepSegment[] = [];
  denied = new Set<TrackCoreHealthType>();

  private within<T>(all: T[], when: (one: T) => Date, from: Date, to: Date): T[] {
    return all.filter((one) => when(one).getTime() >= from.getTime() && when(one).getTime() < to.getTime());
  }
  private check(type: TrackCoreHealthType): void {
    if (this.denied.has(type)) throw new Error(`permission for ${type} was not granted`);
  }
  async availability(): Promise<"available"> {
    return "available";
  }
  async openInstall(): Promise<void> {}
  async requestAccess(): Promise<boolean> {
    return true;
  }
  async hasAccess(): Promise<null> {
    return null;
  }
  async intervals(type: TrackCoreHealthType, from: Date, to: Date): Promise<HealthInterval[]> {
    this.check(type);
    return this.within(this.totals[type] ?? [], (one) => one.start, from, to);
  }
  async readings(type: TrackCoreHealthType, from: Date, to: Date): Promise<HealthReading[]> {
    this.check(type);
    return this.within(this.values[type] ?? [], (one) => one.at, from, to);
  }
  async workouts(from: Date, to: Date): Promise<HealthWorkoutReading[]> {
    this.check("workout");
    return this.within(this.exercise, (one) => one.start, from, to);
  }
  async sleepSegments(from: Date, to: Date): Promise<HealthSleepSegment[]> {
    this.check("sleep");
    return this.within(this.nights, (one) => one.start, from, to);
  }
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
type Sdk = any;
let users = 0;

function connect(key = secret, url = baseUrl, user = `scn_${Date.now()}_${++users}`): { client: Sdk; user: string } {
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const sdk = require(sdkPath as string);
  const client = new sdk.TrackCore({ apiKey: key as string, baseUrl: url as string, maxRetries: 0 });
  client.setUser(user);
  return { client, user };
}

interface Rig {
  client: Sdk;
  user: string;
  phone: Phone;
  cursors: InMemoryHealthSyncCursorStore;
  health: TrackCoreHealthSync;
  sync(timezone?: string, types?: TrackCoreHealthType[]): Promise<HealthSyncResult>;
  dayOf(when: string, types?: string[]): Promise<Record<string, { value: unknown; unit: string; records: number; sources: number }>>;
}

function rig(options: { key?: string | undefined; url?: string | undefined; lookbackDays?: number; overlapDays?: number; user?: string } = {}): Rig {
  const { client, user } = connect(options.key ?? secret, options.url ?? baseUrl, options.user);
  const phone = new Phone();
  const cursors = new InMemoryHealthSyncCursorStore();
  const health = new TrackCoreHealthSync({
    client: { healthData: client.healthData, externalId: user },
    store: phone,
    cursors,
    lookbackDays: options.lookbackDays,
    overlapDays: options.overlapDays ?? 35,
  });
  return {
    client,
    user,
    phone,
    cursors,
    health,
    sync: (timezone = "UTC", types) => health.sync({ timezone, types }),
    dayOf: async (when, types) => {
      const daily = await client.healthData.daily({ from: when, to: when, ...(types === undefined ? {} : { types }) });
      return daily.days[0]?.values ?? {};
    },
  };
}

const text = (value: unknown): string => String(value);
const watch = { sourceApp: "com.apple.health.watch", device: "Apple Watch" };
const iphone = { sourceApp: "com.apple.health.phone", device: "iPhone" };
const seg = (stage: string, start: Date, end: Date, from = watch): HealthSleepSegment => ({ stage, start, end, ...from });

jest.setTimeout(120_000);

describe("a month of history", () => {
  scenario("the first sync sends 28 days of steps in batches and every day adds up", async () => {
    const r = rig();
    const steps: HealthInterval[] = [];
    for (let ago = 1; ago <= 28; ago++) {
      for (let q = 0; q < 48; q++) steps.push(quarter(new Date(at(ago, 8).getTime() + q * QUARTER), 100 + ago));
    }
    r.phone.totals.steps = steps;
    const first = await r.sync("UTC", ["steps"]);
    expect(first.ok).toBe(true);
    expect(first.types.steps?.sent).toBe(28 * 48);
    expect(first.types.steps?.accepted).toBe(28 * 48);

    const daily = await r.client.healthData.daily({ from: date(day(28)), to: date(day(1)), types: ["steps"] });
    expect(daily.days).toHaveLength(28);
    for (const one of daily.days) {
      const ago = Math.round((day(0).getTime() - new Date(`${one.local_date}T00:00:00Z`).getTime()) / DAY);
      expect(text(one.values.steps.value)).toBe(String(48 * (100 + ago)));
      expect(one.values.steps.records).toBe(48);
    }

    const again = await r.sync("UTC", ["steps"]);
    expect(again.types.steps?.accepted).toBe(0);
    expect(again.types.steps?.duplicatesIgnored).toBe(28 * 48);
  });
});

describe("the same data, seen again", () => {
  scenario("a quarter-hour that grew is corrected, one that shrank too", async () => {
    const r = rig();
    r.phone.totals.steps = [quarter(at(1, 8), 400), quarter(at(1, 8, 15), 100), quarter(at(1, 9), 1500)];
    await r.sync("UTC", ["steps"]);
    r.phone.totals.steps[1] = quarter(at(1, 8, 15), 300);
    r.phone.totals.steps[2] = quarter(at(1, 9), 1200);
    const second = await r.sync("UTC", ["steps"]);
    expect(second.types.steps?.accepted).toBe(2);
    expect(second.types.steps?.duplicatesIgnored).toBe(1);
    const values = await r.dayOf(date(day(1)), ["steps"]);
    expect(text(values["steps"]?.value)).toBe("1900");
    expect(values["steps"]?.records).toBe(3);
  });

  scenario("a quarter-hour deleted on the phone stays on the server (known limit)", async () => {
    const r = rig();
    r.phone.totals.steps = [quarter(at(1, 8), 400), quarter(at(1, 8, 15), 100)];
    await r.sync("UTC", ["steps"]);
    r.phone.totals.steps = [quarter(at(1, 8), 400)];
    const second = await r.sync("UTC", ["steps"]);
    expect(second.types.steps?.accepted).toBe(0);
    expect(text((await r.dayOf(date(day(1)), ["steps"]))["steps"]?.value)).toBe("500");
  });

  scenario("two syncs at the same moment store everything once", async () => {
    const r = rig();
    r.phone.totals.steps = Array.from({ length: 96 }, (_, q) => quarter(new Date(at(1, 0).getTime() + q * QUARTER), 10));
    r.phone.values.body_mass = [{ id: "w1", at: at(1, 7), value: 80 }];
    r.phone.exercise = [{ id: "run", start: at(1, 18), end: at(1, 18, 30), activity: "running" }];
    const twin = new TrackCoreHealthSync({ client: { healthData: r.client.healthData, externalId: r.user }, store: r.phone, overlapDays: 35 });
    const [a, b] = await Promise.all([r.sync(), twin.sync({ timezone: "UTC" })]);
    expect(a.stoppedBy).toBeNull();
    expect(b.stoppedBy).toBeNull();
    expect((a.types.steps?.accepted ?? 0) + (b.types.steps?.accepted ?? 0)).toBe(96);
    const values = await r.dayOf(date(day(1)));
    expect(text(values["steps"]?.value)).toBe("960");
    expect(values["steps"]?.records).toBe(96);
    expect(values["workout"]?.records).toBe(1);
    expect(values["body_mass"]?.records).toBe(1);
  });
});

describe("which day a value belongs to", () => {
  scenario("steps either side of local midnight land on their own days, at +5 and at +5:45", async () => {
    for (const [zone, before, after] of [
      ["Asia/Karachi", at(2, 18, 45), at(2, 19)],
      ["Asia/Kathmandu", at(2, 18), at(2, 18, 15)],
      ["America/Los_Angeles", at(2, 7, 45), at(2, 8)],
    ] as const) {
      const r = rig();
      r.phone.totals.steps = [quarter(before, 111), quarter(after, 222)];
      expect((await r.sync(zone, ["steps"])).ok).toBe(true);
      const local = (when: Date): string => new Intl.DateTimeFormat("en-CA", { timeZone: zone }).format(when);
      expect(local(before)).not.toBe(local(after));
      expect(text((await r.dayOf(local(before), ["steps"]))["steps"]?.value)).toBe("111");
      expect(text((await r.dayOf(local(after), ["steps"]))["steps"]?.value)).toBe("222");
    }
  });

  scenario("the day the clocks go back holds 25 hours", async () => {
    // Europe/London left summer time on 2026-10-25: that local day runs from
    // 23:00 UTC on the 24th to 00:00 UTC on the 26th.
    const start = Date.UTC(2026, 9, 24, 23);
    if (Date.now() - start > 300 * DAY) return;
    const r = rig({ lookbackDays: Math.ceil((Date.now() - start) / DAY) + 2 });
    r.phone.totals.steps = Array.from({ length: 27 }, (_, h) => quarter(new Date(start - HOUR + h * HOUR), 100));
    expect((await r.sync("Europe/London", ["steps"])).ok).toBe(true);
    expect(text((await r.dayOf("2026-10-24", ["steps"]))["steps"]?.value)).toBe("100");
    expect(text((await r.dayOf("2026-10-25", ["steps"]))["steps"]?.value)).toBe("2500");
    expect(text((await r.dayOf("2026-10-26", ["steps"]))["steps"]?.value)).toBe("100");
  });

  scenario("data already stored keeps its day when the phone travels", async () => {
    const r = rig();
    r.phone.totals.steps = [quarter(at(2, 23), 500)];
    await r.sync("UTC", ["steps"]);
    // The same phone, now in Tokyo, where 23:00 UTC is already the next day.
    const second = await r.sync("Asia/Tokyo", ["steps"]);
    expect(second.types.steps?.duplicatesIgnored).toBe(1);
    expect(text((await r.dayOf(date(day(2)), ["steps"]))["steps"]?.value)).toBe("500");
    expect((await r.dayOf(date(day(1)), ["steps"]))["steps"]).toBeUndefined();
  });
});

describe("sleep", () => {
  scenario("a night counts towards the morning, and a nap adds to that day", async () => {
    const r = rig();
    r.phone.nights = [
      seg("awake", at(2, 23), at(2, 23, 20)),
      seg("light", at(2, 23, 20), at(1, 1)),
      seg("deep", at(1, 1), at(1, 2, 30)),
      seg("rem", at(1, 2, 30), at(1, 6, 40)),
      seg("asleep", at(1, 14), at(1, 14, 40)),
    ];
    const result = await r.sync("UTC", ["sleep"]);
    expect(result.types.sleep?.accepted).toBe(2);
    const values = await r.dayOf(date(day(1)), ["sleep"]);
    expect(text(values["sleep"]?.value)).toBe("480");
    expect(values["sleep"]?.unit).toBe("min");
    expect(values["sleep"]?.records).toBe(2);
    expect((await r.dayOf(date(day(2)), ["sleep"]))["sleep"]).toBeUndefined();
  });

  scenario("a night first seen half way through is one record, corrected when it ends", async () => {
    const r = rig();
    r.phone.nights = [seg("light", at(2, 23), at(1, 1)), seg("deep", at(1, 1), at(1, 3))];
    const early = await r.sync("UTC", ["sleep"]);
    expect(early.types.sleep?.accepted).toBe(1);
    r.phone.nights.push(seg("rem", at(1, 3), at(1, 7)));
    const late = await r.sync("UTC", ["sleep"]);
    expect(late.types.sleep?.accepted).toBe(1);
    const page = await r.client.healthData.records({ types: ["sleep"] });
    expect(page.records).toHaveLength(1);
    expect(text(page.records[0].value)).toBe("480");
    expect(page.records[0].end_at).toBe(at(1, 7).toISOString().replace(".000Z", "Z"));
    expect(text((await r.dayOf(date(day(1)), ["sleep"]))["sleep"]?.value)).toBe("480");
  });

  // A phone that only knows the time in bed (480) does not outrank a watch
  // that measured the sleep itself (420).
  scenario("a phone's time in bed beside a watch's measured sleep: the day is the measured sleep", async () => {
    const r = rig();
    r.phone.nights = [
      seg("in_bed", at(2, 23), at(1, 7), iphone),
      seg("light", at(2, 23, 20), at(1, 3)),
      seg("deep", at(1, 3), at(1, 4)),
      seg("awake", at(1, 4), at(1, 4, 20)),
      seg("rem", at(1, 4, 20), at(1, 6, 40)),
    ];
    await r.sync("UTC", ["sleep"]);
    // 220 + 60 + 140 minutes asleep by the watch; 480 in bed by the phone.
    const page = await r.client.healthData.records({ types: ["sleep"] });
    expect(page.records.map((one: { value: unknown }) => text(one.value)).sort()).toEqual(["420", "480"]);
    const night = (await r.dayOf(date(day(1)), ["sleep"]))["sleep"];
    // Both are kept as records. The day is what the watch measured.
    expect(text(night?.value)).toBe("420");
    expect(night?.sources).toBe(2);
  });

  scenario("a sleep with no stages counts as its length, and one without end is split", async () => {
    const r = rig();
    r.phone.platform = "health_connect";
    r.phone.nights = [seg("in_bed", at(3, 22), at(2, 6), { sourceApp: "com.sleep.app", device: "Pixel" })];
    for (let h = 0; h < 40; h++) r.phone.nights.push(seg("unknown", new Date(at(6, 0).getTime() + h * HOUR), new Date(at(6, 0).getTime() + (h + 1) * HOUR), { sourceApp: "com.broken.app", device: "Band" }));
    const result = await r.sync("UTC", ["sleep"]);
    expect(result.types.sleep?.rejections).toEqual([]);
    expect(result.types.sleep?.accepted).toBeGreaterThanOrEqual(3);
    expect(text((await r.dayOf(date(day(2)), ["sleep"]))["sleep"]?.value)).toBe("480");
  });
});

describe("workouts", () => {
  scenario("each workout is stored with what it was, and the day adds their minutes", async () => {
    const r = rig();
    r.phone.exercise = [
      { id: "W1", start: at(1, 7), end: at(1, 7, 45), activity: "traditionalStrengthTraining", ...watch },
      { id: "W2", start: at(1, 18), end: at(1, 18, 30, ), activity: "BIKING", energyKcal: 310.456, distanceM: 12000.4, ...watch },
      { id: "W3", start: at(1, 20), end: at(1, 20), activity: "walking", ...watch },
      { id: "W4", start: at(5, 0), end: at(2, 1), activity: "hiking", ...watch },
      { id: "W5", start: at(1, 21), end: at(1, 21, 0.5), activity: "Trail Run!", ...watch },
    ];
    const result = await r.sync("UTC", ["workout"]);
    // W3 has no length and never leaves the phone. W4 runs 73 hours.
    expect(result.types.workout?.sent).toBe(4);
    expect(result.types.workout?.accepted).toBe(3);
    expect(result.types.workout?.rejections.map((x) => `${x.code}:${x.parameter}`)).toEqual(["out_of_range:end_at"]);
    const page = await r.client.healthData.records({ types: ["workout"] });
    const byId = Object.fromEntries(page.records.map((one: { record_id: string }) => [one.record_id, one]));
    expect(byId["W1"].workout.activity).toBe("strength_training");
    expect(byId["W2"].workout.activity).toBe("cycling");
    expect(text(byId["W2"].workout.energy_kcal)).toBe("310.46");
    expect(text(byId["W2"].workout.distance_m)).toBe("12000.4");
    expect(byId["W5"].workout.activity).toBe("other");
    expect(text(byId["W5"].value)).toBe("0.5");
    const values = await r.dayOf(date(day(1)), ["workout"]);
    expect(text(values["workout"]?.value)).toBe("75.5");
    expect(values["workout"]?.records).toBe(3);
  });
});

describe("readings and averages", () => {
  scenario("the day's weight is the latest, heart rate is averaged, a broken reading is refused alone", async () => {
    const r = rig();
    r.phone.values.body_mass = [
      { id: "a", at: at(1, 7), value: 82.4 },
      { id: "b", at: at(1, 21), value: 81.9 },
      { id: "c", at: at(1, 12), value: 82.1 },
    ];
    r.phone.values.height = [{ id: "h", at: at(1, 7), value: 1.7812 }];
    r.phone.values.resting_heart_rate = [
      { id: "r1", at: at(1, 6), value: 54 },
      { id: "r2", at: at(1, 6, 30), value: 2 },
    ];
    r.phone.totals.heart_rate = [quarter(at(1, 8), 60), quarter(at(1, 8, 15), 120.04)];
    r.phone.totals.water = [quarter(at(1, 8), 250), quarter(at(1, 13), 500.4)];
    r.phone.totals.active_energy_burned = [quarter(at(1, 8), 12.345)];
    r.phone.totals.distance_walking_running = [quarter(at(1, 8), 840.126)];
    const result = await r.sync();
    expect(result.ok).toBe(true);
    expect(result.types.resting_heart_rate?.accepted).toBe(1);
    expect(result.types.resting_heart_rate?.rejections.map((x) => x.code)).toEqual(["out_of_range"]);
    const values = await r.dayOf(date(day(1)));
    expect(text(values["body_mass"]?.value)).toBe("81.9");
    expect(text(values["height"]?.value)).toBe("1.7812");
    expect(Number(text(values["resting_heart_rate"]?.value))).toBe(54);
    expect(Number(text(values["heart_rate"]?.value))).toBeCloseTo(90, 0);
    expect(text(values["water"]?.value)).toBe("750.4");
    expect(text(values["active_energy_burned"]?.value)).toBe("12.35");
    expect(text(values["distance_walking_running"]?.value)).toBe("840.13");
  });

  scenario("the diary's day shows the synced steps, water and weight", async () => {
    const r = rig();
    r.phone.totals.steps = [quarter(at(1, 8), 4000), quarter(at(1, 17), 3500)];
    r.phone.totals.water = [quarter(at(1, 8), 250)];
    r.phone.values.body_mass = [{ id: "a", at: at(1, 7), value: 82.4 }];
    await r.sync("Europe/London");
    const diary = await r.client.diary.day({ date: date(day(1)), timezone: "Europe/London" });
    expect(text(diary.steps.recorded)).toBe("7500");
    expect(text(diary.water.recorded)).toBe("250");
    expect(text(diary.weight_kg.value)).toBe("82.4");
    expect(diary.weight_kg.measured_on).toBe(date(day(1)));
  });
});

describe("people and permissions", () => {
  scenario("two people on one phone keep their own data and their own place", async () => {
    const a = rig();
    a.phone.totals.steps = [quarter(at(1, 8), 700)];
    await a.sync("UTC", ["steps"]);
    const b = rig();
    b.phone.totals.steps = [quarter(at(1, 8), 300)];
    await b.sync("UTC", ["steps"]);
    expect(text((await a.dayOf(date(day(1)), ["steps"]))["steps"]?.value)).toBe("700");
    expect(text((await b.dayOf(date(day(1)), ["steps"]))["steps"]?.value)).toBe("300");
  });

  scenario("a type the user refused is skipped, the rest sync, and it comes in once allowed", async () => {
    const r = rig();
    r.phone.totals.steps = [quarter(at(1, 8), 700)];
    r.phone.totals.water = [quarter(at(1, 8), 250)];
    r.phone.nights = [seg("asleep", at(2, 23), at(1, 6))];
    r.phone.denied.add("steps");
    r.phone.denied.add("sleep");
    const first = await r.sync();
    expect(first.ok).toBe(false);
    expect(first.stoppedBy).toBeNull();
    expect(first.types.steps?.ok).toBe(false);
    expect(first.types.sleep?.ok).toBe(false);
    expect(first.types.water?.accepted).toBe(1);
    r.phone.denied.clear();
    const second = await r.sync();
    expect(second.ok).toBe(true);
    expect(second.types.steps?.accepted).toBe(1);
    expect(second.types.sleep?.accepted).toBe(1);
    expect(second.types.water?.duplicatesIgnored).toBe(1);
  });

  scenario("an erased person's health data is gone", async () => {
    const r = rig();
    r.phone.totals.steps = [quarter(at(1, 8), 700)];
    r.phone.nights = [seg("asleep", at(2, 23), at(1, 6))];
    await r.sync();
    await r.client.users.delete(r.user);
    const fresh = connect(secret, baseUrl, r.user).client;
    expect((await fresh.healthData.records({})).records).toEqual([]);
    expect((await fresh.healthData.daily({ from: date(day(3)), to: date(day(0)) })).days).toEqual([]);
  });

  scenario("deleted records are gone from the day, and come back if the phone still has them", async () => {
    const r = rig();
    r.phone.totals.steps = [quarter(at(1, 8), 700)];
    r.phone.exercise = [{ id: "W", start: at(1, 18), end: at(1, 18, 30), activity: "running" }];
    await r.sync();
    await r.client.healthData.delete({ types: ["steps", "workout"], from: day(2).toISOString(), to: day(0).toISOString() });
    expect(await r.dayOf(date(day(1)), ["steps", "workout"])).toEqual({});
    const again = await r.sync();
    expect(again.types.steps?.accepted).toBe(1);
    expect(again.types.workout?.accepted).toBe(1);
  });
});

describe("when TrackCore says no", () => {
  given(env("TRACKCORE_NO_DPA_KEY"))("no agreement on file stops the sync, and nothing is lost", async () => {
    const r = rig({ key: env("TRACKCORE_NO_DPA_KEY") });
    r.phone.totals.steps = [quarter(at(1, 8), 700)];
    r.phone.totals.water = [quarter(at(1, 8), 250)];
    const result = await r.sync();
    expect(result.ok).toBe(false);
    expect((result.stoppedBy as { code?: string }).code).toBe("dpa_required");
    expect(Object.keys(result.types)).toEqual(["steps"]);
    expect(await r.cursors.read(r.user, "steps")).toBeNull();
  });

  given(env("TRACKCORE_NO_ENTITLEMENT_KEY"))("no health entitlement stops the sync", async () => {
    const r = rig({ key: env("TRACKCORE_NO_ENTITLEMENT_KEY") });
    r.phone.totals.steps = [quarter(at(1, 8), 700)];
    const result = await r.sync();
    expect(result.ok).toBe(false);
    const stopped = result.stoppedBy as { code?: string; status?: number };
    expect(stopped.status).toBe(403);
    console.log(`OBSERVED no entitlement: ${stopped.status} ${stopped.code}`);
  });

  scenario("a wrong key stops the sync", async () => {
    const r = rig({ key: `tc_sk_test_${"x".repeat(43)}` });
    r.phone.totals.steps = [quarter(at(1, 8), 700)];
    const result = await r.sync();
    const stopped = result.stoppedBy as { code?: string; status?: number };
    expect(stopped.status).toBe(401);
    console.log(`OBSERVED wrong key: ${stopped.status} ${stopped.code}`);
  });

  scenario("no network stops the sync, and the next one sends everything", async () => {
    const user = `scn_offline_${Date.now()}`;
    const phone = new Phone();
    phone.totals.steps = [quarter(at(1, 8), 700)];
    phone.exercise = [{ id: "W", start: at(1, 18), end: at(1, 18, 30), activity: "running" }];
    const cursors = new InMemoryHealthSyncCursorStore();
    const offline = connect(secret, "http://127.0.0.1:1", user).client;
    const down = await new TrackCoreHealthSync({ client: { healthData: offline.healthData, externalId: user }, store: phone, cursors }).sync({ timezone: "UTC" });
    expect(down.ok).toBe(false);
    expect((down.stoppedBy as Error).name).toBe("ConnectionError");
    expect(await cursors.read(user, "steps")).toBeNull();

    const online = connect(secret, baseUrl, user).client;
    const up = await new TrackCoreHealthSync({ client: { healthData: online.healthData, externalId: user }, store: phone, cursors }).sync({ timezone: "UTC" });
    expect(up.ok).toBe(true);
    expect(up.types.steps?.accepted).toBe(1);
    expect(up.types.workout?.accepted).toBe(1);
  });

  scenario("history older than the server keeps is refused record by record", async () => {
    const r = rig({ lookbackDays: 800 });
    r.phone.values.body_mass = [
      { id: "old", at: at(700, 7), value: 90 },
      { id: "recent", at: at(10, 7), value: 82 },
    ];
    const result = await r.sync("UTC", ["body_mass"]);
    expect(result.ok).toBe(true);
    expect(result.types.body_mass?.accepted).toBe(1);
    expect(result.types.body_mass?.rejections.map((x) => x.code)).toEqual(["outside_window"]);
  });

  scenario("a phone whose clock runs ahead", async () => {
    const r = rig();
    const ahead = new Date(Date.now() + 3 * DAY);
    const phone = r.phone;
    phone.values.body_mass = [{ id: "future", at: ahead, value: 82 }];
    const health = new TrackCoreHealthSync({ client: { healthData: r.client.healthData, externalId: r.user }, store: phone, clock: () => new Date(Date.now() + 4 * DAY) });
    const result = await health.sync({ timezone: "UTC", types: ["body_mass"] });
    const type = result.types.body_mass;
    console.log(`OBSERVED future reading: accepted=${type?.accepted} rejections=${JSON.stringify(type?.rejections)} stoppedBy=${String(result.stoppedBy)}`);
    expect(result.stoppedBy).toBeNull();
  });

  scenario("the server takes a thousand records in one upload and refuses one more", async () => {
    const { client } = connect();
    const records = (count: number) =>
      Array.from({ length: count }, (_, q) => ({ type: "steps", value: 1, startAt: new Date(at(20, 0).getTime() + q * QUARTER).toISOString(), endAt: new Date(at(20, 0).getTime() + (q + 1) * QUARTER).toISOString(), recordId: "q15" }));
    const full = await client.healthData.log({ records: records(1000), platform: "healthkit", timezone: "UTC" });
    expect(full.accepted).toBe(1000);
    await expect(client.healthData.log({ records: records(1001), platform: "healthkit", timezone: "UTC" })).rejects.toMatchObject({ status: 400 });
  });
});

describe("the previous build beside this one", () => {
  given(env("TRACKCORE_OLD_BASE_URL"))("the old build keeps working on a database the new build writes sessions into", async () => {
    const r = rig();
    r.phone.totals.steps = [quarter(at(1, 8), 700)];
    r.phone.values.body_mass = [{ id: "w", at: at(1, 7), value: 82.4 }];
    r.phone.exercise = [{ id: "W", start: at(1, 18), end: at(1, 18, 30), activity: "running", energyKcal: 200 }];
    r.phone.nights = [seg("light", at(2, 23), at(1, 6))];
    expect((await r.sync()).ok).toBe(true);

    const old = connect(secret, env("TRACKCORE_OLD_BASE_URL"), r.user).client;
    const types = (page: { records: { type: string }[] }): string[] => page.records.map((one) => one.type).sort();

    // Asked for everything, the old build answers with what it knows and
    // leaves the sessions out. It does not fail on them.
    expect(types(await old.healthData.records({}))).toEqual(["body_mass", "steps"]);
    const daily = await old.healthData.daily({ from: date(day(1)), to: date(day(1)) });
    expect(Object.keys(daily.days[0].values).sort()).toEqual(["body_mass", "steps"]);
    expect(text(daily.days[0].values.steps.value)).toBe("700");

    // Asked for a session type by name, it refuses as it does today.
    await expect(old.healthData.records({ types: ["workout"] })).rejects.toMatchObject({ status: 400, reason: "health_type_unknown" });
    await expect(old.healthData.daily({ from: date(day(1)), to: date(day(1)), types: ["sleep"] })).rejects.toMatchObject({ status: 400 });
    const refused = await old.healthData.log({ platform: "healthkit", timezone: "UTC", records: [{ type: "workout", startAt: at(1, 20).toISOString(), endAt: at(1, 20, 30).toISOString() }] });
    expect(refused.accepted).toBe(0);
    expect(refused.rejections.map((x: { code: string }) => x.code)).toEqual(["unsupported_type"]);

    // The old build takes more steps for the same day; the new one reads them.
    const more = await old.healthData.log({ platform: "healthkit", timezone: "UTC", records: [{ type: "steps", value: 300, startAt: at(1, 9).toISOString(), endAt: at(1, 9, 15).toISOString(), recordId: "q15" }] });
    expect(more.accepted).toBe(1);
    const values = await r.dayOf(date(day(1)));
    expect(text(values["steps"]?.value)).toBe("1000");
    expect(text(values["workout"]?.value)).toBe("30");
    expect(text(values["sleep"]?.value)).toBe("420");

    // A sync through the old build: the plain types land, the sessions are
    // refused record by record, and the sync is not stopped.
    const viaOld = new TrackCoreHealthSync({ client: { healthData: old.healthData, externalId: r.user }, store: r.phone, overlapDays: 35 });
    const mixed = await viaOld.sync({ timezone: "UTC" });
    expect(mixed.stoppedBy).toBeNull();
    expect(mixed.types.steps?.duplicatesIgnored).toBe(1);
    expect(mixed.types.workout?.rejections.map((x) => x.code)).toEqual(["unsupported_type"]);
    expect(mixed.types.sleep?.rejections.map((x) => x.code)).toEqual(["unsupported_type"]);

    // Erasing the person through the old build removes the sessions too.
    const receipt = await old.users.delete(r.user);
    expect(receipt.deleted.health_record).toBe(5);
    const fresh = connect(secret, baseUrl, r.user).client;
    expect((await fresh.healthData.records({})).records).toEqual([]);
  });
});
