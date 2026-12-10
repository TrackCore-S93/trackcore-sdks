/**
 * Reads the phone's health store and sends what it finds to TrackCore.
 */

import { InMemoryHealthSyncCursorStore, type HealthSyncCursorStore } from "./cursors";
import {
  HEALTH_STEP_MINUTES,
  MAX_SLEEP_MS,
  intervalRecords,
  onFootDistance,
  quarterHourFloor,
  readingRecords,
  sleepRecords,
  sleepSessions,
  workoutRecords,
} from "./mapping";
import { platformHealthStore } from "./platformStore";
import type { HealthAvailability, HealthStore, HealthWorkoutReading } from "./store";
import {
  HEALTH_TYPES,
  healthKind,
  type HealthRecordInput,
  type HealthRejection,
  type HealthUploader,
  type TrackCoreHealthType,
} from "./types";

const DAY_MS = 24 * 3_600_000;

/** What a sync did for one type. */
export interface HealthTypeSync {
  readonly type: TrackCoreHealthType;
  /** Records sent to TrackCore. */
  readonly sent: number;
  /** Records stored or corrected. */
  readonly accepted: number;
  /** Records TrackCore already had, unchanged. */
  readonly duplicatesIgnored: number;
  /** Records TrackCore refused. `index` is the record's place in its batch. */
  readonly rejections: readonly HealthRejection[];
  /**
   * What stopped this type, or null when it synced. A type the user has not
   * allowed, or one this phone does not have, ends here; the others still sync.
   */
  readonly error: unknown;
  readonly ok: boolean;
}

/** What one sync did. */
export interface HealthSyncResult {
  /** One entry per type the sync got to. */
  readonly types: Readonly<Partial<Record<TrackCoreHealthType, HealthTypeSync>>>;
  /**
   * What stopped the whole sync, or null. TrackCore refusing an upload stops
   * it, because every type after would be refused the same way: no health
   * entitlement, no agreement on file, no signed-in user, no network.
   */
  readonly stoppedBy: unknown;
  /** True when every type asked for was read and sent. */
  readonly ok: boolean;
  /** Records stored or corrected, over every type. */
  readonly accepted: number;
  /** Records sent, over every type. */
  readonly sent: number;
}

/** The TrackCore client a sync sends through. `TrackCore.instance` is one. */
export interface HealthSyncClient {
  readonly healthData: HealthUploader;
  readonly externalId?: string | null;
}

export interface TrackCoreHealthSyncOptions {
  /** `TrackCore.instance`, or a client you built and set a user on. */
  readonly client: HealthSyncClient;
  /** The signed-in user, when `client` does not carry one. It keys the sync's memory. */
  readonly externalId?: string | undefined;
  /** The health store to read. The phone's own by default. */
  readonly store?: HealthStore | undefined;
  /** Where the time of the last sync is kept. In memory by default. */
  readonly cursors?: HealthSyncCursorStore | undefined;
  /**
   * How many days back the first sync reads, 30 by default. Health Connect
   * itself hands over no more than 30 days from before access was allowed.
   */
  readonly lookbackDays?: number | undefined;
  /**
   * How many days before the last sync each sync reads again, 1 by default.
   * Data that reached the phone late is picked up by it.
   */
  readonly overlapDays?: number | undefined;
  readonly clock?: (() => Date) | undefined;
}

/**
 * Syncs Apple Health and Health Connect into TrackCore.
 *
 * ```ts
 * const health = new TrackCoreHealthSync({ client: TrackCore.instance });
 * if ((await health.availability()) === "available") {
 *   await health.requestAccess();
 *   const result = await health.sync({ timezone: "Europe/London" });
 * }
 * ```
 *
 * Call `sync` when the app opens and whenever it comes back to the front: it
 * reads only what is new since the last one, plus a day before it, because a
 * watch can hand the phone data hours late.
 */
export class TrackCoreHealthSync {
  /** The most records one upload carries. TrackCore takes a thousand. */
  static readonly batchSize = 500;
  /** The most sleeps one upload carries. A sleep holds its stages. */
  static readonly sleepBatchSize = 50;

  private readonly client: HealthSyncClient;
  private readonly externalId: string | undefined;
  private readonly store: HealthStore;
  private readonly cursors: HealthSyncCursorStore;
  private readonly lookbackMs: number;
  private readonly overlapMs: number;
  private readonly clock: () => Date;

  constructor(options: TrackCoreHealthSyncOptions) {
    this.client = options.client;
    this.externalId = options.externalId;
    this.store = options.store ?? platformHealthStore();
    this.cursors = options.cursors ?? new InMemoryHealthSyncCursorStore();
    this.lookbackMs = (options.lookbackDays ?? 30) * DAY_MS;
    this.overlapMs = (options.overlapDays ?? 1) * DAY_MS;
    this.clock = options.clock ?? (() => new Date());
  }

  /** Whether the health store can be read on this phone. */
  availability(): Promise<HealthAvailability> {
    return this.store.availability();
  }

  /** Android only: opens the page where Health Connect is installed or updated. */
  openHealthConnectInstall(): Promise<void> {
    return this.store.openInstall();
  }

  /**
   * Shows the system's permission screen for `types`, every type by default.
   *
   * True when the user went through it. On an iPhone that does not mean they
   * allowed anything: Apple never tells an app which types were refused, and
   * a refused type simply reads as empty.
   */
  requestAccess(types: readonly TrackCoreHealthType[] = HEALTH_TYPES): Promise<boolean> {
    return this.store.requestAccess(types);
  }

  /** Whether `types` can be read. Null on an iPhone, where Apple does not say. */
  hasAccess(types: readonly TrackCoreHealthType[] = HEALTH_TYPES): Promise<boolean | null> {
    return this.store.hasAccess(types);
  }

  /**
   * Reads what is new in the health store and sends it to TrackCore.
   *
   * `timezone` is the phone's IANA zone, such as `Europe/London`. It decides
   * which day each value counts towards.
   *
   * A type that cannot be read does not stop the others: its entry in the
   * result carries the error. TrackCore refusing an upload stops the sync,
   * and the result says what refused it. Neither makes this reject.
   *
   * Safe to call as often as you like. A record is stored once however many
   * times it is sent.
   */
  async sync(params: {
    readonly timezone: string;
    readonly types?: readonly TrackCoreHealthType[] | undefined;
  }): Promise<HealthSyncResult> {
    const wanted = HEALTH_TYPES.filter((type) => params.types === undefined || params.types.includes(type));
    const now = this.clock();
    const earliest = new Date(now.getTime() - this.lookbackMs);
    const done: Partial<Record<TrackCoreHealthType, HealthTypeSync>> = {};
    const workouts = new WorkoutMemo(this.store);

    for (const type of wanted) {
      let user = "";
      let records: HealthRecordInput[];
      try {
        user = this.externalId ?? this.client.externalId ?? "";
        const cursor = await this.cursors.read(user, type);
        let from = cursor === null ? earliest : new Date(cursor.getTime() - this.overlapMs);
        if (from.getTime() < earliest.getTime()) from = earliest;
        records = await this.read(type, from, now, workouts);
      } catch (error) {
        done[type] = { type, sent: 0, accepted: 0, duplicatesIgnored: 0, rejections: [], error, ok: false };
        continue;
      }

      let accepted = 0;
      let duplicatesIgnored = 0;
      const rejections: HealthRejection[] = [];
      const size = type === "sleep" ? TrackCoreHealthSync.sleepBatchSize : TrackCoreHealthSync.batchSize;
      try {
        for (let at = 0; at < records.length; at += size) {
          const result = await this.client.healthData.log({
            records: records.slice(at, at + size),
            platform: this.store.platform,
            timezone: params.timezone,
          });
          accepted += result.accepted;
          duplicatesIgnored += result.duplicates_ignored;
          rejections.push(...result.rejections);
        }
      } catch (error) {
        done[type] = { type, sent: records.length, accepted, duplicatesIgnored, rejections, error, ok: false };
        return summary(done, error);
      }

      // Only now is the time remembered: a sync that failed part way reads
      // the same stretch again next time.
      await this.cursors.write(user, type, now);
      done[type] = { type, sent: records.length, accepted, duplicatesIgnored, rejections, error: null, ok: true };
    }
    return summary(done, null);
  }

  private async read(
    type: TrackCoreHealthType,
    from: Date,
    to: Date,
    workouts: WorkoutMemo,
  ): Promise<HealthRecordInput[]> {
    switch (healthKind(type)) {
      case "total":
      case "average": {
        const start = quarterHourFloor(from);
        let intervals = await this.store.intervals(type, start, to, HEALTH_STEP_MINUTES);
        if (type === "distance_walking_running" && this.store.platform === "health_connect" && intervals.length > 0) {
          // A workout that began before the stretch can still run into it.
          intervals = onFootDistance(intervals, await workouts.quietly(new Date(start.getTime() - MAX_WORKOUT_MS), to));
        }
        return intervalRecords(type, intervals);
      }
      case "reading":
        return readingRecords(type, await this.store.readings(type, from, to));
      case "workout":
        return workoutRecords(await workouts.read(from, to));
      case "sleep":
        return sleepRecords(
          sleepSessions(await this.store.sleepSegments(new Date(from.getTime() - MAX_SLEEP_MS), to)),
          from,
        );
    }
  }
}

/** The longest a workout may run, the same as the server's bound. */
const MAX_WORKOUT_MS = 48 * 3_600_000;

/**
 * One sync's workouts, read from the store once.
 *
 * Android's distance needs them as well as the workouts themselves do, and
 * every read of the store counts against the app's allowance.
 */
class WorkoutMemo {
  private from: Date | null = null;
  private list: HealthWorkoutReading[] = [];

  constructor(private readonly store: HealthStore) {}

  /** Workouts from `from` to `to`. `to` is the sync's own time, the same at every call. */
  async read(from: Date, to: Date): Promise<HealthWorkoutReading[]> {
    if (this.from === null || from.getTime() < this.from.getTime()) {
      this.list = await this.store.workouts(from, to);
      this.from = from;
      return this.list;
    }
    // Read from further back than this call asks: only what reaches into it.
    return this.list.filter((workout) => workout.end.getTime() > from.getTime());
  }

  /** The same, with none when they cannot be read: workouts may be refused where distance is allowed. */
  async quietly(from: Date, to: Date): Promise<HealthWorkoutReading[]> {
    try {
      return await this.read(from, to);
    } catch {
      return [];
    }
  }
}

function summary(types: Partial<Record<TrackCoreHealthType, HealthTypeSync>>, stoppedBy: unknown): HealthSyncResult {
  const all = Object.values(types);
  return {
    types,
    stoppedBy,
    ok: stoppedBy === null && all.every((type) => type.ok),
    accepted: all.reduce((sum, type) => sum + type.accepted, 0),
    sent: all.reduce((sum, type) => sum + type.sent, 0),
  };
}
