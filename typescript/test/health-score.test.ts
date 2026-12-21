/**
 * A meal's health score: `diary.meals` hands it over as the contract gives
 * it, with `score` a plain number and never a `Decimal`.
 */

import { describe, expect, it } from "vitest";

import { TrackCore } from "../src/client.js";
import type { FetchLike } from "../src/transport.js";

const SECRET = `tc_sk_live_${"7kQ2mF4xT9bR3vN8pL5wC1yH6zJ0dG7sA4eU2iO9kM3"}`;

function server(reply: string): TrackCore {
  const fetchImpl: FetchLike = async () =>
    ({
      status: 200,
      headers: new Headers({ "Content-Type": "application/json", "X-Request-Id": "req_test" }),
      text: async () => reply,
    }) as unknown as Response;
  const client = new TrackCore({ apiKey: SECRET, fetch: fetchImpl });
  client.setUser("user_123");
  return client;
}

const meal = (name: string, score: string): string =>
  `{"meal_id":"tc_meal_${name}","meal_name":"${name}","eaten_at":"2026-12-14T19:00:00Z",` +
  '"flags":{"eaten":true,"custom":false,"treat":false,"social":false},"entries":[],' +
  `"nutrition_total":{"energy":{"value":600,"unit":"kcal"}},"partial_sum":false,"health_score":${score}}`;

const MEALS =
  '{"app_user":"user_123","local_date":"2026-12-14","timezone":"Europe/London","meals":[' +
  meal("Dinner", '{"score":9,"version":"hs-1.0","positives":["High protein","High fibre"],"negatives":[],"complete":true}') +
  "," +
  meal("Snack", '{"score":3,"version":"hs-1.0","positives":[],"negatives":["High sugar","High saturated fat"],"complete":true}') +
  "," +
  meal("Late", '{"score":null,"version":"hs-1.0","positives":[],"negatives":[],"complete":false}') +
  '],"environment":"live"}';

describe("a meal's health score", () => {
  it("is on every meal, with the score a number", async () => {
    const { meals } = await server(MEALS).diary.meals({ date: "2026-12-14", timezone: "Europe/London" });
    expect(meals).toHaveLength(3);

    const dinner = meals[0]!.health_score!;
    expect(dinner.score).toBe(9);
    expect(typeof dinner.score).toBe("number");
    expect(dinner.version).toBe("hs-1.0");
    expect(dinner.positives).toEqual(["High protein", "High fibre"]);
    expect(dinner.negatives).toEqual([]);
    expect(dinner.complete).toBe(true);

    expect(meals[1]!.health_score).toEqual({
      score: 3,
      version: "hs-1.0",
      positives: [],
      negatives: ["High sugar", "High saturated fat"],
      complete: true,
    });
  });

  it("is null, and says not complete, when there is not enough to go on", async () => {
    const { meals } = await server(MEALS).diary.meals({ date: "2026-12-14", timezone: "Europe/London" });
    const late = meals[2]!.health_score!;
    expect(late.score).toBeNull();
    expect(late.complete).toBe(false);
    expect(late.positives).toEqual([]);
    expect(late.negatives).toEqual([]);
  });

  it("leaves the meal's own total a Decimal", async () => {
    const { meals } = await server(MEALS).diary.meals({ date: "2026-12-14", timezone: "Europe/London" });
    const energy = meals[0]!.nutrition_total!["energy"]!;
    expect(typeof energy.value).not.toBe("number");
    expect(String(energy.value)).toBe("600");
  });

  it("is absent on a meal from a build that does not send it", async () => {
    const old = MEALS.replace(/,"health_score":\{[^}]*\}/g, "");
    const { meals } = await server(old).diary.meals({ date: "2026-12-14", timezone: "Europe/London" });
    expect(meals[0]!.health_score).toBeUndefined();
  });
});
