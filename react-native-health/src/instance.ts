/**
 * Health sync on `TrackCore.instance`.
 *
 * Importing this package once puts each health store on the instance the app
 * already uses for everything else, under its own name:
 *
 * ```ts
 * import "@trackcore/react-native-health";
 *
 * // On an iPhone
 * await TrackCore.instance.healthKit.requestAccess();
 * await TrackCore.instance.healthKit.sync({ timezone: "Europe/London" });
 *
 * // On Android
 * if ((await TrackCore.instance.healthConnect.hasAccess()) !== true) {
 *   await TrackCore.instance.healthConnect.requestAccess();
 * }
 * await TrackCore.instance.healthConnect.sync({ timezone: "Europe/London" });
 * ```
 *
 * The app holds no object of its own. Each is the same object wherever it is
 * called from, so it remembers how far the last sync read. The one that is
 * not on this phone is still there: it reports itself unavailable, gives no
 * access, and a sync through it sends nothing.
 */

import { TrackCoreInstance } from "@trackcore/react-native";

import { AbsentHealthStore } from "./absentStore";
import { platformHealthStore } from "./platformStore";
import type { HealthStore, HealthStorePlatform } from "./store";
import { TrackCoreHealthSync, type HealthSyncClient, type TrackCoreHealthSyncOptions } from "./sync";

/** What `configureHealthSync` takes: everything a sync can be told, but the client. */
export type HealthSyncSettings = Omit<TrackCoreHealthSyncOptions, "client">;

declare module "@trackcore/react-native" {
  interface TrackCoreInstance {
    /** Apple Health, on an iPhone. Sends through this instance, for the user it was initialized with. */
    readonly healthKit: TrackCoreHealthSync;
    /** Health Connect, on Android. Sends through this instance, for the user it was initialized with. */
    readonly healthConnect: TrackCoreHealthSync;
    /**
     * Sets how the health sync behaves. Optional, and called once, before the
     * first sync: after `configure` is a good place. `cursors` keeps the time
     * of the last sync across launches.
     */
    configureHealthSync(settings: HealthSyncSettings): void;
  }
}

interface Held {
  settings: HealthSyncSettings;
  healthkit?: TrackCoreHealthSync;
  health_connect?: TrackCoreHealthSync;
}

const held = new WeakMap<object, Held>();

function heldBy(instance: object): Held {
  let entry = held.get(instance);
  if (entry === undefined) {
    entry = { settings: {} };
    held.set(instance, entry);
  }
  return entry;
}

/**
 * The instance as the client a sync sends through. From 0.14, which this
 * package requires, its `healthData.log` takes workouts and sleep. An older
 * core's types do not say so, and the compiler is not asked to compare them.
 */
function clientOf(instance: TrackCoreInstance): HealthSyncClient {
  return instance as unknown as HealthSyncClient;
}

/** The phone's own store when it is the one asked for, and an absent one when it is not. */
function storeFor(platform: HealthStorePlatform, given: HealthStore | undefined): HealthStore {
  const own = given ?? platformHealthStore();
  return own.platform === platform ? own : new AbsentHealthStore(platform);
}

function syncFor(instance: TrackCoreInstance, platform: HealthStorePlatform): TrackCoreHealthSync {
  const entry = heldBy(instance);
  let sync = entry[platform];
  if (sync === undefined) {
    sync = new TrackCoreHealthSync({
      ...entry.settings,
      store: storeFor(platform, entry.settings.store),
      client: clientOf(instance),
    });
    entry[platform] = sync;
  }
  return sync;
}

Object.defineProperty(TrackCoreInstance.prototype, "healthKit", {
  configurable: true,
  get(this: TrackCoreInstance): TrackCoreHealthSync {
    return syncFor(this, "healthkit");
  },
});

Object.defineProperty(TrackCoreInstance.prototype, "healthConnect", {
  configurable: true,
  get(this: TrackCoreInstance): TrackCoreHealthSync {
    return syncFor(this, "health_connect");
  },
});

Object.defineProperty(TrackCoreInstance.prototype, "configureHealthSync", {
  configurable: true,
  writable: true,
  value(this: TrackCoreInstance, settings: HealthSyncSettings): void {
    held.set(this, { settings });
  },
});
