import type { FeatureList } from "./models.js";

/**
 * Whether a feature is on in a {@link FeatureList}. A code the list does not
 * carry is off.
 *
 * ```ts
 * const features = await trackcore.features.list();
 * if (isFeatureOn(features, "ai.label")) showLabelScanner();
 * ```
 */
export function isFeatureOn(list: FeatureList, code: string): boolean {
  return list.features.some((feature) => feature.code === code && feature.enabled);
}
