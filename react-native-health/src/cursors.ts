/**
 * Where a sync remembers how far it got.
 *
 * The default keeps it in memory, so the first sync after the app starts
 * reads the whole look-back window again. That is correct, only slower: the
 * server stores a record once however often it is sent. Keep it on the phone
 * to make each start cheap:
 *
 * ```ts
 * const cursors: HealthSyncCursorStore = {
 *   read: async (user, type) => {
 *     const at = await AsyncStorage.getItem(`tc_health|${user}|${type}`);
 *     return at === null ? null : new Date(at);
 *   },
 *   write: (user, type, at) => AsyncStorage.setItem(`tc_health|${user}|${type}`, at.toISOString()),
 * };
 * ```
 */
export interface HealthSyncCursorStore {
  read(externalId: string, type: string): Promise<Date | null>;
  write(externalId: string, type: string, syncedTo: Date): Promise<void>;
}

export class InMemoryHealthSyncCursorStore implements HealthSyncCursorStore {
  private readonly times = new Map<string, Date>();

  async read(externalId: string, type: string): Promise<Date | null> {
    return this.times.get(`${externalId}|${type}`) ?? null;
  }

  async write(externalId: string, type: string, syncedTo: Date): Promise<void> {
    this.times.set(`${externalId}|${type}`, syncedTo);
  }
}
