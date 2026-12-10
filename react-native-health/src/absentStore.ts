/**
 * A health store that is not on this phone: Apple Health on Android, Health
 * Connect on an iPhone, either on the web. It says it is unavailable, gives
 * no access, and refuses every read.
 */

import type { HealthStore, HealthStorePlatform } from "./store";

export class AbsentHealthStore implements HealthStore {
  constructor(readonly platform: HealthStorePlatform) {}

  private absent(): Error {
    return new Error(
      this.platform === "healthkit"
        ? "TrackCore health: Apple Health is not on this phone. Use TrackCore.instance.healthConnect on Android."
        : "TrackCore health: Health Connect is not on this phone. Use TrackCore.instance.healthKit on an iPhone.",
    );
  }

  async availability(): Promise<"unavailable"> {
    return "unavailable";
  }
  async openInstall(): Promise<void> {}
  async requestAccess(): Promise<boolean> {
    return false;
  }
  async hasAccess(): Promise<boolean> {
    return false;
  }
  async intervals(): Promise<never> {
    throw this.absent();
  }
  async readings(): Promise<never> {
    throw this.absent();
  }
  async workouts(): Promise<never> {
    throw this.absent();
  }
  async sleepSegments(): Promise<never> {
    throw this.absent();
  }
}
