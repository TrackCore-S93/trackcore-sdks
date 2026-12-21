/**
 * `features.list`: which features are on and off for the app, and why.
 */

import { describe, expect, it } from "vitest";

import { TrackCore } from "../src/client.js";
import { AuthorizationError, isErrorOfReason } from "../src/errors.js";
import { isFeatureOn } from "../src/features.js";
import type { FetchLike } from "../src/transport.js";

const SECRET = `tc_sk_live_${"7kQ2mF4xT9bR3vN8pL5wC1yH6zJ0dG7sA4eU2iO9kM3"}`;

function server(status: number, reply: string, seen: string[] = []): TrackCore {
  const fetchImpl: FetchLike = async (input) => {
    seen.push(String(input));
    return {
      status,
      headers: new Headers({ "Content-Type": "application/json", "X-Request-Id": "req_test" }),
      text: async () => reply,
    } as unknown as Response;
  };
  return new TrackCore({ apiKey: SECRET, fetch: fetchImpl, retry: { maxAttempts: 1 } });
}

const LIST =
  '{"environment":"live","features":[' +
  '{"code":"nutrition.search","name":"Food Search","enabled":true,"reason":null},' +
  '{"code":"ai.label","name":"Label AI","enabled":false,"reason":"feature_off_for_app"},' +
  '{"code":"ai.fridge","name":"FridgeAI","enabled":false,"reason":"not_in_plan"},' +
  '{"code":"health.sync","name":"Health sync","enabled":false,"reason":"dpa_required"},' +
  '{"code":"diary","name":"Diary","enabled":false,"reason":"a_reason_added_later"}]}';

describe("features.list", () => {
  it("reads every feature with on or off and the reason", async () => {
    const seen: string[] = [];
    const features = await server(200, LIST, seen).features.list();
    expect(seen).toHaveLength(1);
    expect(new URL(seen[0]!).pathname).toBe("/v1/features");

    expect(features.environment).toBe("live");
    expect(features.features).toHaveLength(5);
    expect(features.features[0]).toEqual({ code: "nutrition.search", name: "Food Search", enabled: true, reason: null });
    expect(features.features[1]!.reason).toBe("feature_off_for_app");
    expect(typeof features.features[0]!.enabled).toBe("boolean");
  });

  it("isFeatureOn answers for one code, and off for what it does not know", async () => {
    const features = await server(200, LIST).features.list();
    expect(isFeatureOn(features, "nutrition.search")).toBe(true);
    expect(isFeatureOn(features, "ai.label")).toBe(false);
    expect(isFeatureOn(features, "ai.fridge")).toBe(false);
    expect(isFeatureOn(features, "health.sync")).toBe(false);
    // A reason this SDK has not heard of is still off.
    expect(isFeatureOn(features, "diary")).toBe(false);
    // So is a feature the list does not carry.
    expect(isFeatureOn(features, "ai.coach")).toBe(false);
  });
});

describe("a call to a feature the app switched off", () => {
  it("is entitlement_required with the reason feature_off_for_app and the feature's code", async () => {
    const refusal =
      '{"error":{"code":"entitlement_required","message":"The ai.label feature is switched off for this app. Its owner can switch it on in the dashboard.",' +
      '"request_id":"req_1","docs_url":"https://docs.trackcore.dev/errors/entitlement_required","retry_after_seconds":null,' +
      '"domain":"label","reason":"feature_off_for_app","capability":"ai.label"}}';
    const thrown = await server(403, refusal)
      .foods.search({ q: "apple" })
      .then(
        () => null,
        (error: unknown) => error,
      );
    expect(thrown).toBeInstanceOf(AuthorizationError);
    const error = thrown as AuthorizationError;
    expect(isErrorOfReason(error, "feature_off_for_app")).toBe(true);
    expect(error.code).toBe("entitlement_required");
    expect(error.reason).toBe("feature_off_for_app");
    expect(error.fields["capability"]).toBe("ai.label");
  });
});
