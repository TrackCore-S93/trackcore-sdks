/**
 * The health store of the platform the app runs on.
 *
 * This file is the one used where there is neither: the web, a test. On an
 * iPhone the bundler takes `platformStore.ios.ts` and on Android
 * `platformStore.android.ts`, so an app links only its own platform's
 * library.
 */

import { AbsentHealthStore } from "./absentStore";
import type { HealthStore } from "./store";

export function platformHealthStore(): HealthStore {
  return new AbsentHealthStore("healthkit");
}
