import { HealthKitStore } from "./healthkit";
import type { HealthStore } from "./store";

export function platformHealthStore(): HealthStore {
  return new HealthKitStore();
}
