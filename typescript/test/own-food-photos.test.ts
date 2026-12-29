import { describe, expect, it } from "vitest";
import { TrackCore } from "../src/client.js";
import { ValidationError, isErrorOfReason } from "../src/errors.js";
import { MAX_FOOD_IMAGE_BYTES } from "../src/index.js";
import type { FetchLike } from "../src/transport.js";

const SECRET = `tc_sk_live_${"7kQ2mF4xT9bR3vN8pL5wC1yH6zJ0dG7sA4eU2iO9kM3"}`;

interface Call {
  method: string;
  path: string;
  json: Record<string, unknown> | null;
  raw: Blob | Uint8Array | null;
  contentType: string | null;
}

interface Answer {
  status?: number;
  body: string;
}

/** A client answered by `answers` in order (the last one repeats), and every call it made. */
function scripted(...answers: Answer[]): { client: TrackCore; calls: Call[] } {
  const calls: Call[] = [];
  const fetchImpl: FetchLike = async (input, init) => {
    const body = init?.body;
    const headers = new Headers(init?.headers as Record<string, string>);
    calls.push({
      method: String(init?.method ?? "GET"),
      path: new URL(String(input)).pathname,
      json: typeof body === "string" ? (JSON.parse(body) as Record<string, unknown>) : null,
      raw: body instanceof Blob || body instanceof Uint8Array ? body : null,
      contentType: headers.get("Content-Type"),
    });
    const answer = answers[Math.min(calls.length - 1, answers.length - 1)] as Answer;
    return {
      status: answer.status ?? 200,
      headers: new Headers({ "Content-Type": "application/json", "X-Request-Id": "req_test" }),
      text: async () => answer.body,
    } as unknown as Response;
  };
  const client = new TrackCore({ apiKey: SECRET, fetch: fetchImpl, retry: { maxAttempts: 1 } });
  client.setUser("user_1");
  return { client, calls };
}

function food(kind: "custom_food" | "recipe", photo: string | null, small: string | null, name = "Protein bar"): string {
  return (
    `{"food_id":"tc_food_1","food_type":"${kind}","name":"${name}","brand":null,` +
    `"image_url":${JSON.stringify(photo)},"image_small_url":${JSON.stringify(small)},` +
    '"servings":[{"serving_id":"tc_srv_1_0","serving_id_version":1,"description":"1 bar","household_unit":null,' +
    '"base_quantity":1,"metric_amount":null,"metric_unit":null,"gram_weight_per_household_unit":null,' +
    '"is_metric_default":false,"is_synthesised":false,"nutrition":{"energy":{"value":200,"unit":"kcal"}}}],' +
    '"default_serving_id":"tc_srv_1_0","measurements":[],' +
    '"package_quantity":null,"package_unit":null,"servings_per_container":null,' +
    '"data_quality":"ok","ingredients":null,"directions":null,"recipe_servings":null,' +
    '"energy_reconciliation":null,"tolerance_version":null,' +
    '"provenance":{"source":"end_user","upstream_id":null,"upstream_version":null,"fields":{}},' +
    '"updated_at":"2026-12-28T10:00:00Z","etag":"W/\\"abc\\""}'
  );
}

const LARGE = "https://files.example.com/my-foods/0123456789abcdef0123456789abcdef.jpg";
const SMALL = "https://files.example.com/my-foods/0123456789abcdef0123456789abcdef_512.jpg";
const BARE = food("custom_food", null, null);
const PICTURED = food("custom_food", LARGE, SMALL);
const error = (status: number, code: string, reason: string | null, extra = ""): Answer => ({
  status,
  body:
    `{"error":{"code":"${code}","message":"x","request_id":"req_1","docs_url":"https://docs.trackcore.dev/errors/${code}",` +
    `"retry_after_seconds":null,"domain":"foods"${reason === null ? "" : `,"reason":"${reason}"`}${extra}}}`,
});

const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]);
const SERVINGS = [{ description: "1 bar", baseQuantity: 1, nutrition: { energy: { value: 200, unit: "kcal" } } }];

/** The photo a call carried as its body, and what the call said it was. */
async function sentPhoto(call: Call | undefined): Promise<{ bytes: Uint8Array; type: string | null }> {
  const raw = call?.raw;
  expect(raw).not.toBeNull();
  const bytes = raw instanceof Blob ? new Uint8Array(await raw.arrayBuffer()) : (raw as Uint8Array);
  return { bytes, type: call?.contentType ?? null };
}

describe("a photo for one of the end user's own foods", () => {
  it("uploadImage sends the file as the request body and returns both links", async () => {
    const { client, calls } = scripted({ body: PICTURED });
    const result = await client.foods.custom.uploadImage("tc_food_1", { bytes: JPEG });
    expect(calls).toHaveLength(1);
    expect(calls[0]?.method).toBe("PUT");
    expect(calls[0]?.path).toBe("/v1/foods/custom/tc_food_1/image");
    // Bytes, not a Blob and not a form: React Native cannot make a Blob from bytes.
    expect(calls[0]?.raw).toBeInstanceOf(Uint8Array);
    const photo = await sentPhoto(calls[0]);
    expect([...photo.bytes]).toEqual([...JPEG]);
    expect(photo.type).toBe("application/octet-stream");
    expect(result.image_url).toBe(LARGE);
    expect(result.image_small_url).toBe(SMALL);
  });

  it("uploadImage takes a Blob as it is, and says what the file is", async () => {
    const { client, calls } = scripted({ body: PICTURED });
    const blob = new Blob([JPEG], { type: "image/webp" });
    await client.foods.custom.uploadImage("tc_food_1", blob);
    expect(calls[0]?.raw).toBe(blob);
    const fromBlob = await sentPhoto(calls[0]);
    expect([...fromBlob.bytes]).toEqual([...JPEG]);
    expect(fromBlob.type).toBe("image/webp");
    await client.foods.custom.uploadImage("tc_food_1", { bytes: JPEG, contentType: "image/png", filename: "bar.png" });
    expect((await sentPhoto(calls[1])).type).toBe("image/png");
    await client.foods.custom.uploadImage("tc_food_1", new Blob([JPEG]), { contentType: "image/gif" });
    expect((await sentPhoto(calls[2])).type).toBe("image/gif");
    await client.foods.custom.uploadImage("tc_food_1", new Blob([JPEG]));
    expect((await sentPhoto(calls[3])).type).toBe("application/octet-stream");
  });

  it("uploadImage sends only the photo's bytes when they are a view on a larger buffer", async () => {
    const { client, calls } = scripted({ body: PICTURED });
    const larger = new Uint8Array([9, 9, ...JPEG, 9, 9]);
    await client.foods.custom.uploadImage("tc_food_1", { bytes: larger.subarray(2, 2 + JPEG.length) });
    expect([...(await sentPhoto(calls[0])).bytes]).toEqual([...JPEG]);
  });

  it("uploadImage refuses no food id, an empty photo and something that is not a photo, before sending", async () => {
    const { client, calls } = scripted({ body: PICTURED });
    await expect(client.foods.custom.uploadImage("", { bytes: JPEG })).rejects.toBeInstanceOf(ValidationError);
    await expect(client.foods.custom.uploadImage("tc_food_1", { bytes: new Uint8Array() })).rejects.toThrow(/empty/);
    await expect(client.foods.custom.uploadImage("tc_food_1", "file:///photo.jpg" as never)).rejects.toThrow(/Blob/);
    expect(calls).toHaveLength(0);
  });

  it("the server's refusals arrive with their reason", async () => {
    for (const [answer, reason] of [
      [error(415, "unsupported_image_format", "food_image_format_unsupported"), "food_image_format_unsupported"],
      [error(400, "invalid_request", "food_image_unreadable", ',"parameter":"image"'), "food_image_unreadable"],
      [error(400, "invalid_request", "food_image_required", ',"parameter":"image"'), "food_image_required"],
      [error(413, "image_too_large", "image_too_many_pixels", ',"measured_bytes":1,"limit_bytes":2'), "image_too_many_pixels"],
    ] as const) {
      const { client } = scripted(answer);
      const failure = await client.foods.custom.uploadImage("tc_food_1", { bytes: JPEG }).catch((e: unknown) => e);
      expect(isErrorOfReason(failure, reason), reason).toBe(true);
    }
    const { client } = scripted(error(413, "image_too_large", null, `,"measured_bytes":11000000,"limit_bytes":${MAX_FOOD_IMAGE_BYTES}`));
    const tooBig = (await client.foods.custom.uploadImage("tc_food_1", { bytes: JPEG }).catch((e: unknown) => e)) as {
      code: string;
      fields: Record<string, unknown>;
    };
    expect(tooBig.code).toBe("image_too_large");
    expect(Number(tooBig.fields["limit_bytes"])).toBe(10 * 1024 * 1024);
  });

  it("removeImage sends image_url null", async () => {
    const { client, calls } = scripted({ body: BARE });
    const result = await client.foods.custom.removeImage("tc_food_1");
    expect(calls[0]?.method).toBe("PATCH");
    expect(calls[0]?.path).toBe("/v1/foods/custom/tc_food_1");
    expect(calls[0]?.json).toEqual({ image_url: null });
    expect(result.image_url).toBeNull();
    expect(result.image_small_url).toBeNull();
    await expect(client.foods.custom.removeImage("")).rejects.toBeInstanceOf(ValidationError);
  });
});

describe("a photo given when a food is created", () => {
  it("create makes the food, then uploads the photo to it", async () => {
    const { client, calls } = scripted({ status: 201, body: BARE }, { body: PICTURED });
    const result = await client.foods.custom.create({ name: "Protein bar", image: { bytes: JPEG }, servings: SERVINGS });
    expect(calls.map((c) => `${c.method} ${c.path}`)).toEqual([
      "POST /v1/foods/custom",
      "PUT /v1/foods/custom/tc_food_1/image",
    ]);
    expect(calls[0]?.json?.["image_url"]).toBeNull();
    expect([...(await sentPhoto(calls[1])).bytes]).toEqual([...JPEG]);
    expect(result.image_url).toBe(LARGE);
    expect(result.image_small_url).toBe(SMALL);
  });

  it("create with no photo is one call, as before", async () => {
    const { client, calls } = scripted({ status: 201, body: BARE });
    await client.foods.custom.create({ name: "Protein bar", servings: SERVINGS });
    expect(calls).toHaveLength(1);
  });

  it("a photo that cannot be stored removes the food again and throws the upload's error", async () => {
    const { client, calls } = scripted(
      { status: 201, body: BARE },
      error(415, "unsupported_image_format", "food_image_format_unsupported"),
      { body: '{"deleted":true,"food_id":"tc_food_1"}' },
    );
    const failure = await client.foods.custom
      .create({ name: "Protein bar", image: { bytes: JPEG }, servings: SERVINGS })
      .catch((e: unknown) => e);
    expect(isErrorOfReason(failure, "food_image_format_unsupported")).toBe(true);
    expect(calls.map((c) => `${c.method} ${c.path}`)).toEqual([
      "POST /v1/foods/custom",
      "PUT /v1/foods/custom/tc_food_1/image",
      "DELETE /v1/foods/custom/tc_food_1",
    ]);
  });

  it("the upload's error is thrown even when the food could not be removed", async () => {
    const { client } = scripted(
      { status: 201, body: BARE },
      error(502, "upstream_unavailable", null, ',"upstream":"storage"'),
      error(500, "internal_error", null),
    );
    const failure = (await client.foods.custom
      .create({ name: "Protein bar", image: { bytes: JPEG }, servings: SERVINGS })
      .catch((e: unknown) => e)) as { code: string; fields: Record<string, unknown> };
    expect(failure.code).toBe("upstream_unavailable");
    expect(failure.fields["upstream"]).toBe("storage");
  });

  it("an image and an imageUrl together are refused before anything is sent", async () => {
    const { client, calls } = scripted({ body: BARE });
    await expect(
      client.foods.custom.create({ name: "x", image: { bytes: JPEG }, imageUrl: "https://cdn.example.com/1.jpg", servings: SERVINGS }),
    ).rejects.toThrow(/not both/);
    await expect(
      client.foods.custom.update("tc_food_1", { image: { bytes: JPEG }, imageUrl: "https://cdn.example.com/1.jpg" }),
    ).rejects.toThrow(/not both/);
    await expect(
      client.foods.recipes.update("tc_food_1", { image: { bytes: JPEG }, imageUrl: "https://cdn.example.com/1.jpg" }),
    ).rejects.toThrow(/not both/);
    expect(calls).toHaveLength(0);
  });
});

describe("a photo given when a food is edited", () => {
  it("update with only a photo is the upload alone", async () => {
    const { client, calls } = scripted({ body: PICTURED });
    const result = await client.foods.custom.update("tc_food_1", { image: { bytes: JPEG } });
    expect(calls.map((c) => `${c.method} ${c.path}`)).toEqual(["PUT /v1/foods/custom/tc_food_1/image"]);
    expect(result.image_small_url).toBe(SMALL);
  });

  it("update with other changes applies them first, then uploads, and returns the food with its photo", async () => {
    const { client, calls } = scripted({ body: food("custom_food", null, null, "Renamed") }, { body: food("custom_food", LARGE, SMALL, "Renamed") });
    const result = await client.foods.custom.update("tc_food_1", { name: "Renamed", image: { bytes: JPEG } });
    expect(calls.map((c) => `${c.method} ${c.path}`)).toEqual([
      "PATCH /v1/foods/custom/tc_food_1",
      "PUT /v1/foods/custom/tc_food_1/image",
    ]);
    expect(calls[0]?.json).toEqual({ name: "Renamed" });
    expect(result.name).toBe("Renamed");
    expect(result.image_url).toBe(LARGE);
  });

  it("a refused edit sends no photo", async () => {
    const { client, calls } = scripted(error(400, "invalid_request", "recipe_not_editable", ',"parameter":"servings"'));
    await expect(client.foods.custom.update("tc_food_1", { servings: [], image: { bytes: JPEG } })).rejects.toThrow();
    expect(calls).toHaveLength(1);
  });
});

describe("a recipe's photo", () => {
  const RECIPE = food("recipe", null, null, "Monday breakfast");
  const INGREDIENTS = [{ foodId: "tc_food_2", servingId: "tc_srv_2_0", quantity: 1 }];

  it("create sends a link when one is given and none when it is not", async () => {
    const { client, calls } = scripted({ status: 201, body: food("recipe", "https://cdn.example.com/meal.jpg", null) });
    const made = await client.foods.recipes.create({
      name: "Monday breakfast",
      imageUrl: "https://cdn.example.com/meal.jpg",
      recipeServings: 2,
      ingredients: INGREDIENTS,
    });
    expect(calls[0]?.json?.["image_url"]).toBe("https://cdn.example.com/meal.jpg");
    expect(made.image_url).toBe("https://cdn.example.com/meal.jpg");
    await client.foods.recipes.create({ name: "Monday breakfast", recipeServings: 2, ingredients: INGREDIENTS });
    expect(calls[1]?.json && "image_url" in calls[1].json).toBe(false);
  });

  it("create with a photo file makes the recipe, then uploads", async () => {
    const { client, calls } = scripted({ status: 201, body: RECIPE }, { body: food("recipe", LARGE, SMALL) });
    const made = await client.foods.recipes.create({
      name: "Monday breakfast",
      image: { bytes: JPEG },
      recipeServings: 2,
      ingredients: INGREDIENTS,
    });
    expect(calls.map((c) => `${c.method} ${c.path}`)).toEqual([
      "POST /v1/foods/recipes",
      "PUT /v1/foods/custom/tc_food_1/image",
    ]);
    expect(made.food_type).toBe("recipe");
    expect(made.image_small_url).toBe(SMALL);
  });

  it("update changes the link, removes the photo, or uploads a file", async () => {
    const { client, calls } = scripted({ body: RECIPE });
    await client.foods.recipes.update("tc_food_1", { imageUrl: "https://cdn.example.com/other.jpg" });
    expect(calls[0]?.json).toEqual({ image_url: "https://cdn.example.com/other.jpg" });
    await client.foods.recipes.update("tc_food_1", { imageUrl: null });
    expect(calls[1]?.json).toEqual({ image_url: null });
    await client.foods.recipes.update("tc_food_1", { image: { bytes: JPEG } });
    expect(`${calls[2]?.method} ${calls[2]?.path}`).toBe("PUT /v1/foods/custom/tc_food_1/image");
    await client.foods.recipes.uploadImage("tc_food_1", { bytes: JPEG });
    expect(`${calls[3]?.method} ${calls[3]?.path}`).toBe("PUT /v1/foods/custom/tc_food_1/image");
    await client.foods.recipes.removeImage("tc_food_1");
    expect(calls[4]?.json).toEqual({ image_url: null });
    await expect(client.foods.recipes.update("tc_food_1", {})).rejects.toThrow(/nothing to change/);
  });
});

describe("the photo links on reads", () => {
  it("a search result of the end user's own foods carries both links", async () => {
    const { client } = scripted({
      body:
        '{"external_id":"user_1","query":"bar","results":[{"food_id":"tc_food_1","food_type":"custom_food","name":"Protein bar",' +
        `"brand":null,"image_url":"${LARGE}","image_small_url":"${SMALL}","default_serving_id":"tc_srv_1_0",` +
        '"updated_at":"2026-12-28T10:00:00Z"}],"environment":"test"}',
    });
    const found = await client.diary.searchOwnFoods({ q: "bar" });
    expect(found.results[0]?.image_url).toBe(LARGE);
    expect(found.results[0]?.image_small_url).toBe(SMALL);
  });

  it("a catalogue food has the key, and it is null", async () => {
    const { client } = scripted({ body: food("custom_food", "https://files.example.com/food-images/1/apple.jpg", null) });
    const read = await client.foods.get("tc_food_1");
    expect(read.image_small_url).toBeNull();
  });
});
