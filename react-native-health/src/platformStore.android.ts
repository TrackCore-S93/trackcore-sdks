import { HealthConnectStore } from "./healthConnect";
import type { HealthStore } from "./store";

export function platformHealthStore(): HealthStore {
  return new HealthConnectStore();
}
