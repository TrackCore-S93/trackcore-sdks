/**
 * Health sync on `TrackCore.instance`: importing the package puts each store
 * there under its own name. The core SDK is a stand-in here; the properties
 * are added to its real class the same way.
 */

jest.mock("react-native", () => ({ Platform: { OS: "ios" }, Linking: { openURL: async () => {} } }));
jest.mock("@trackcore/react-native", () => {
  class TrackCoreInstance {
    externalId: string | null = "user_1";
    sent: unknown[] = [];
    healthData = {
      log: async (params: { records: unknown[] }) => {
        this.sent.push(params);
        return { accepted: params.records.length, duplicates_ignored: 0, rejections: [] };
      },
    };
  }
  const instance = new TrackCoreInstance();
  return { TrackCoreInstance, TrackCore: { instance } };
});

import { TrackCore } from "@trackcore/react-native";

import { InMemoryHealthSyncCursorStore, TrackCoreHealthSync } from "../src/index";
import type { HealthStore, HealthStorePlatform } from "../src/store";

function phone(platform: HealthStorePlatform): HealthStore {
  return {
    platform,
    availability: async () => "available",
    openInstall: async () => {},
    requestAccess: async () => true,
    hasAccess: async () => (platform === "healthkit" ? null : true),
    intervals: async () => [],
    readings: async (type) => (type === "body_mass" ? [{ id: "w1", at: new Date("2026-11-12T07:00:00Z"), value: 82.4 }] : []),
    workouts: async () => [],
    sleepSegments: async () => [],
  };
}

const sent = () => (TrackCore.instance as unknown as { sent: { platform: string; records: { value: string }[] }[] }).sent;
const clock = () => new Date("2026-11-12T09:00:00Z");

describe("TrackCore.instance.healthKit and TrackCore.instance.healthConnect", () => {
  beforeEach(() => {
    sent().length = 0;
  });

  it("are on the instance once the package is imported, one object each", () => {
    TrackCore.instance.configureHealthSync({});
    const kit = TrackCore.instance.healthKit;
    const connect = TrackCore.instance.healthConnect;
    expect(kit).toBeInstanceOf(TrackCoreHealthSync);
    expect(connect).toBeInstanceOf(TrackCoreHealthSync);
    expect(TrackCore.instance.healthKit).toBe(kit);
    expect(TrackCore.instance.healthConnect).toBe(connect);
    expect(kit).not.toBe(connect);
  });

  it("on an iPhone, healthKit asks, checks and syncs through the instance it sits on", async () => {
    const cursors = new InMemoryHealthSyncCursorStore();
    TrackCore.instance.configureHealthSync({ store: phone("healthkit"), cursors, clock });
    const kit = TrackCore.instance.healthKit;
    expect(await kit.availability()).toBe("available");
    expect(await kit.requestAccess()).toBe(true);
    expect(await kit.hasAccess()).toBeNull();
    const result = await kit.sync({ timezone: "UTC", types: ["body_mass"] });
    expect(result.ok).toBe(true);
    expect(result.accepted).toBe(1);
    expect(sent()[0]?.platform).toBe("healthkit");
    expect(sent()[0]?.records[0]?.value).toBe("82.4");
    expect(await cursors.read("user_1", "body_mass")).toEqual(clock());
  });

  it("on an iPhone, healthConnect is there and says it is not available", async () => {
    TrackCore.instance.configureHealthSync({ store: phone("healthkit"), clock });
    const connect = TrackCore.instance.healthConnect;
    expect(await connect.availability()).toBe("unavailable");
    expect(await connect.requestAccess()).toBe(false);
    expect(await connect.hasAccess()).toBe(false);
    const result = await connect.sync({ timezone: "UTC", types: ["body_mass"] });
    expect(result.ok).toBe(false);
    expect(sent()).toHaveLength(0);
    expect(String(result.types.body_mass?.error)).toContain("Use TrackCore.instance.healthKit");
  });

  it("on Android it is the other way round", async () => {
    TrackCore.instance.configureHealthSync({ store: phone("health_connect"), clock });
    expect(await TrackCore.instance.healthConnect.hasAccess()).toBe(true);
    const result = await TrackCore.instance.healthConnect.sync({ timezone: "UTC", types: ["body_mass"] });
    expect(result.accepted).toBe(1);
    expect(sent()[0]?.platform).toBe("health_connect");
    expect(await TrackCore.instance.healthKit.availability()).toBe("unavailable");
    expect(await TrackCore.instance.healthKit.hasAccess()).toBe(false);
  });

  it("where there is no health store at all, both say so", async () => {
    TrackCore.instance.configureHealthSync({});
    expect(await TrackCore.instance.healthKit.availability()).toBe("unavailable");
    expect(await TrackCore.instance.healthConnect.availability()).toBe("unavailable");
  });

  it("new settings give a new pair", () => {
    const first = TrackCore.instance.healthKit;
    TrackCore.instance.configureHealthSync({ lookbackDays: 7 });
    expect(TrackCore.instance.healthKit).not.toBe(first);
  });
});
