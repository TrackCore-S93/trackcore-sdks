import {
  activitySlug,
  decimalOf,
  intervalRecords,
  onFoot,
  onFootDistance,
  quarterHourFloor,
  readingRecords,
  sleepRecords,
  sleepSessions,
  workoutRecords,
} from "../src/mapping";
import type { HealthSleepSegment } from "../src/store";

const utc = (day: number, hour: number, minute = 0): Date => new Date(Date.UTC(2026, 10, day, hour, minute));

describe("quarter-hour stretches", () => {
  it("starts a stretch on the quarter-hour in UTC, wherever the phone is", () => {
    expect(quarterHourFloor(new Date(Date.UTC(2026, 10, 11, 8, 44, 59)))).toEqual(utc(11, 8, 30));
    expect(quarterHourFloor(utc(11, 8))).toEqual(utc(11, 8));
    // Midnight in Kathmandu is 18:15 UTC, and a quarter-hour starts on it.
    expect(quarterHourFloor(utc(11, 18, 15))).toEqual(utc(11, 18, 15));
  });

  it("sends a total as one record per stretch, under the id that lets it be corrected", () => {
    const records = intervalRecords("steps", [
      { start: utc(11, 8), end: utc(11, 8, 15), value: 412 },
      // HealthKit splits a sample that crosses a boundary, so a total of
      // steps can carry a fraction. A count is whole.
      { start: utc(11, 8, 15), end: utc(11, 8, 30), value: 96.6 },
    ]);
    expect(records).toEqual([
      { type: "steps", value: "412", startAt: "2026-11-11T08:00:00.000Z", endAt: "2026-11-11T08:15:00.000Z", recordId: "q15" },
      { type: "steps", value: "97", startAt: "2026-11-11T08:15:00.000Z", endAt: "2026-11-11T08:30:00.000Z", recordId: "q15" },
    ]);
  });

  it("leaves out a stretch that is not on the quarter-hour, and a figure that is not one", () => {
    const records = intervalRecords("steps", [
      { start: utc(11, 8, 7), end: utc(11, 8, 22), value: 100 },
      { start: utc(11, 8, 15), end: utc(11, 8, 30), value: 50 },
      { start: utc(11, 8, 30), end: utc(11, 8, 45), value: Number.NaN },
      { start: utc(11, 8, 45), end: utc(11, 9), value: -3 },
    ]);
    expect(records.map((record) => record.value)).toEqual(["50"]);
  });

  it("keeps each type to the precision it is measured to", () => {
    const only = (type: Parameters<typeof intervalRecords>[0], value: number): string | undefined =>
      intervalRecords(type, [{ start: utc(11, 8), end: utc(11, 8, 15), value }])[0]?.value;
    expect(only("water", 250.0)).toBe("250");
    expect(only("active_energy_burned", 12.3456)).toBe("12.35");
    expect(only("heart_rate", 71.449)).toBe("71.4");
    expect(only("distance_walking_running", 0.004)).toBe("0");
    expect(decimalOf(-0.0001, 2)).toBe("0");
  });
});

it("sends a reading under the store's own id with where it came from", () => {
  const records = readingRecords("body_mass", [
    { id: "A1B2", at: utc(11, 7), value: 82.4000001, sourceApp: "com.withings.wiScaleNG", device: "" },
  ]);
  expect(records).toEqual([
    {
      type: "body_mass",
      value: "82.4",
      startAt: "2026-11-11T07:00:00.000Z",
      recordId: "A1B2",
      source: { native_type: "body_mass", device: null, source_app: "com.withings.wiScaleNG" },
    },
  ]);
});

describe("walking and running distance on Android", () => {
  const quarter = (hour: number, minute: number, value: number) => ({
    start: utc(11, hour, minute),
    end: new Date(utc(11, hour, minute).getTime() + 900_000),
    value,
  });
  const workout = (activity: string, start: Date, end: Date, distanceM?: number) => ({ id: activity, start, end, activity, distanceM });

  it("knows which activities are done on foot, by either store's name", () => {
    for (const name of ["RUNNING", "running", "WALKING", "HIKING", "RUNNING_TREADMILL", "FOOTBALL_AMERICAN", "tennis", "other"]) {
      expect(`${name} ${onFoot(name)}`).toBe(`${name} true`);
    }
    for (const name of ["BIKING", "BIKING_STATIONARY", "cycling", "SWIMMING_POOL", "SWIMMING_OPEN_WATER", "swimming", "ROWING_MACHINE", "SKIING", "crossCountrySkiing", "WHEELCHAIR", "ELLIPTICAL", "paddleSports"]) {
      expect(`${name} ${onFoot(name)}`).toBe(`${name} false`);
    }
  });

  it("takes a bike ride's distance out of the stretches it ran over", () => {
    // A 12 km ride from 09:05 to 09:35, and 300 m walked in each quarter-hour.
    const ride = workout("BIKING", utc(11, 9, 5), utc(11, 9, 35), 12_000);
    const out = onFootDistance(
      [quarter(9, 0, 4300), quarter(9, 15, 6300), quarter(9, 30, 2300), quarter(9, 45, 300)],
      [ride],
    );
    expect(out.map((each) => Math.round(each.value))).toEqual([300, 300, 300, 300]);
    expect(out[0]?.start).toEqual(utc(11, 9, 0));
  });

  it("leaves a run in, as Apple Health does, and a ride with no distance alone", () => {
    const intervals = [quarter(18, 0, 1700), quarter(18, 15, 1700), quarter(18, 30, 1600)];
    expect(onFootDistance(intervals, [workout("RUNNING", utc(11, 18), utc(11, 18, 45), 5000)])).toEqual(intervals);
    expect(onFootDistance(intervals, [workout("BIKING", utc(11, 18), utc(11, 18, 45))])).toEqual(intervals);
    expect(onFootDistance(intervals, [])).toEqual(intervals);
  });

  it("leaves out a stretch that held nothing but the ride, and never goes below nothing", () => {
    // The ride's app counted 9 km; the total holds a little less of it.
    const ride = workout("cycling", utc(11, 7, 0), utc(11, 7, 30), 9000);
    const out = onFootDistance([quarter(7, 0, 4500), quarter(7, 15, 4400), quarter(7, 30, 120)], [ride]);
    expect(out).toEqual([quarter(7, 30, 120)]);
  });
});

describe("workouts", () => {
  it("turns either store's name for an activity into the same slug", () => {
    expect(activitySlug("running")).toBe("running");
    expect(activitySlug("RUNNING")).toBe("running");
    expect(activitySlug("cycling")).toBe("cycling");
    expect(activitySlug("BIKING")).toBe("cycling");
    expect(activitySlug("highIntensityIntervalTraining")).toBe("hiit");
    expect(activitySlug("HIGH_INTENSITY_INTERVAL_TRAINING")).toBe("hiit");
    expect(activitySlug("traditionalStrengthTraining")).toBe("strength_training");
    expect(activitySlug("STRENGTH_TRAINING")).toBe("strength_training");
    expect(activitySlug("functionalStrengthTraining")).toBe("functional_strength_training");
    expect(activitySlug("OTHER_WORKOUT")).toBe("other");
    expect(activitySlug("other")).toBe("other");
    expect(activitySlug("")).toBe("other");
    expect(activitySlug("Trail Run!")).toBe("other");
  });

  it("carries what was done, and only the figures the store has", () => {
    const records = workoutRecords([
      { id: "W1", start: utc(11, 18), end: utc(11, 18, 45), activity: "running", energyKcal: 412, distanceM: 7200, sourceApp: "com.apple.health", device: "Watch" },
      { id: "W2", start: utc(11, 7), end: utc(11, 7, 30), activity: "yoga" },
      // No length: nothing to store.
      { id: "W3", start: utc(11, 9), end: utc(11, 9), activity: "walking" },
    ]);
    expect(records).toHaveLength(2);
    expect(records[0]).toEqual({
      type: "workout",
      startAt: "2026-11-11T18:00:00.000Z",
      endAt: "2026-11-11T18:45:00.000Z",
      recordId: "W1",
      workout: { activity: "running", energyKcal: "412", distanceM: "7200" },
      source: { native_type: "workout", device: "Watch", source_app: "com.apple.health" },
    });
    expect(records[1]?.workout).toEqual({ activity: "yoga" });
    expect(records[0]).not.toHaveProperty("value");
  });
});

describe("sleep", () => {
  const from = (device: string) => (stage: string, start: Date, end: Date): HealthSleepSegment => ({
    stage,
    start,
    end,
    sourceApp: "com.apple.health",
    device,
  });
  const watch = from("Watch");
  const phone = from("iPhone");

  it("makes one sleep of a run of stages from one source", () => {
    const sessions = sleepSessions([
      watch("deep", utc(12, 1), utc(12, 2, 30)),
      watch("light", utc(11, 23, 20), utc(12, 1)),
      watch("awake", utc(11, 23), utc(11, 23, 20)),
      watch("rem", utc(12, 2, 30), utc(12, 6, 40)),
    ]);
    expect(sessions).toHaveLength(1);
    expect(sessions[0]?.start).toEqual(utc(11, 23));
    expect(sessions[0]?.end).toEqual(utc(12, 6, 40));
    expect(sessions[0]?.segments.map((segment) => segment.stage)).toEqual(["awake", "light", "deep", "rem"]);
  });

  it("keeps a phone and a watch describing one night as two sleeps", () => {
    const sessions = sleepSessions([
      watch("light", utc(11, 23, 20), utc(12, 6, 40)),
      phone("in_bed", utc(11, 23), utc(12, 7)),
    ]);
    expect(sessions.map((session) => session.device)).toEqual(["iPhone", "Watch"]);
  });

  it("makes a nap hours later its own sleep, and drops a stretch with no length", () => {
    const sessions = sleepSessions([
      watch("light", utc(11, 23), utc(12, 6)),
      watch("awake", utc(12, 6, 30), utc(12, 6, 30)),
      watch("asleep", utc(12, 14), utc(12, 14, 40)),
    ]);
    expect(sessions).toHaveLength(2);
    expect(sessions[1]?.start).toEqual(utc(12, 14));
  });

  it("does not let stretches that never stop become one endless sleep", () => {
    const hour = 3_600_000;
    const sessions = sleepSessions(
      Array.from({ length: 40 }, (_, i) =>
        watch("awake", new Date(utc(11, 0).getTime() + i * hour), new Date(utc(11, 0).getTime() + (i + 1) * hour)),
      ),
    );
    expect(sessions.length).toBeGreaterThan(1);
    for (const session of sessions) {
      expect(session.end.getTime() - session.start.getTime()).toBeLessThanOrEqual(24 * hour);
    }
  });

  it("leaves a sleep that began before the window for the sync that covered it", () => {
    const sessions = sleepSessions([
      watch("light", utc(10, 23), utc(11, 6)),
      watch("light", utc(11, 23), utc(12, 6)),
    ]);
    expect(sleepRecords(sessions, utc(11, 12))).toEqual([
      {
        type: "sleep",
        startAt: "2026-11-11T23:00:00.000Z",
        endAt: "2026-11-12T06:00:00.000Z",
        recordId: "sleep|com.apple.health|Watch",
        sleep: { stages: [{ stage: "light", startAt: "2026-11-11T23:00:00.000Z", endAt: "2026-11-12T06:00:00.000Z" }] },
        source: { native_type: "sleep", device: "Watch", source_app: "com.apple.health" },
      },
    ]);
  });
});
