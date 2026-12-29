import type { Decimal } from "../decimal.js";
import { decodeDeletionReceipt, decodeFood } from "../decode.js";
import { ValidationError } from "../errors.js";
import type { HasTransport } from "./foods";
import type { LabelImage } from "./label.js";
import type { Food, DeletionReceipt } from "../models";

/**
 * The end user's own foods: custom foods and recipes.
 *
 * # These come back in the same shape as a provider food
 *
 * DM-F6: all four `food_type` values return the same JSON shape, so the type
 * here is `Food` — the same one `foods.get` returns. That is the point of the
 * criterion: one parser, whether the food came from the provider, a barcode, a
 * label scan or the end user's own kitchen.
 *
 * # Nutrition you send is held to the same standard as the provider's
 *
 * A nutrient value must be a JSON **number**. `"243"` is refused, the same way
 * it is refused from the provider — that is the whole product promise, and it
 * does not get an exception because the string came from the customer.
 *
 * Scale is kept exactly: send `12.400` and `12.400` comes back, because you may
 * have meant three decimal places. A nutrient sent as `null` stays null and
 * never becomes `0`; one you omit is absent, which means "not modelled here".
 *
 * # Photos
 *
 * Pass the photo file as `image` and TrackCore keeps it: no storage of your
 * own. The food comes back with `image_url` (long side at most 1024 px) and
 * `image_small_url` (at most 512 px, to show first or in a list). Or pass
 * `imageUrl`, a link to a photo you host. Never both.
 */

/**
 * A photo of one of the end user's own foods: a `Blob` or `File` from a
 * picker, or the bytes of the file.
 *
 * JPEG, PNG, WebP, GIF, BMP or TIFF, up to {@link MAX_FOOD_IMAGE_BYTES}. A
 * HEIC or AVIF file is refused by the server (`415`, reason
 * `food_image_format_unsupported`): have the picker give you a JPEG. The
 * server resizes the photo, so it does not need to be made smaller first.
 */
export type FoodImage = LabelImage;

/** The largest photo the server accepts for a food: 10 MiB. */
export const MAX_FOOD_IMAGE_BYTES = 10 * 1024 * 1024;

export interface UploadFoodImageOptions {
  readonly signal?: AbortSignal | undefined;
  /** Per-attempt budget. A photo is slower to send than JSON. Default 30s. */
  readonly timeoutMs?: number | undefined;
  /**
   * What the file is, such as `"image/png"`. A label only: the server reads
   * the format from the file itself.
   */
  readonly contentType?: string | undefined;
}

/**
 * `PUT /v1/foods/custom/{food_id}/image` — upload the photo of a custom food
 * or a recipe. Returns the food with `image_url` and `image_small_url` set.
 *
 * Uploading again replaces the photo; the old one is deleted by the server.
 * The links are public and never change what they show, so cache them freely:
 * a new photo gets new links.
 *
 * What the server answers when it cannot take the photo, by `reason`:
 * `food_image_format_unsupported` (`415`, a HEIC or AVIF file),
 * `food_image_unreadable` (`400`, not a picture), `image_too_many_pixels`
 * (`413`), or `413 image_too_large` with no reason for a file over
 * {@link MAX_FOOD_IMAGE_BYTES}. `502 upstream_unavailable` with
 * `fields.upstream` `"storage"` means the photo could not be stored and the
 * same call can be made again; the food is unchanged.
 *
 * The photo is the request body, as it is. Not a form: React Native cannot
 * make a `Blob` from bytes, so a form built from `{ bytes }` cannot be sent
 * there, and a body of bytes can be sent everywhere.
 */
export async function uploadFoodImage(
  client: HasTransport,
  foodId: string,
  image: FoodImage,
  options: UploadFoodImageOptions = {},
): Promise<Food> {
  if (foodId === "") {
    throw new ValidationError("foodId", "uploadFoodImage: a food id is required");
  }
  const photo = foodImageBody(image, options);
  if (photo.size === 0) {
    throw new ValidationError("image", "uploadFoodImage: the photo is empty");
  }
  const response = await client.transport.request({
    method: "PUT",
    path: `/v1/foods/custom/${encodeURIComponent(foodId)}/image`,
    rawBody: photo.body,
    headers: { "Content-Type": photo.contentType },
    timeoutMs: options.timeoutMs ?? 30_000,
    signal: options.signal,
  });
  return decodeFood(response.body);
}

/**
 * Removes the photo of a custom food or a recipe: `PATCH
 * /v1/foods/custom/{food_id}` with `image_url: null`. A photo TrackCore
 * stored is deleted; a link you host is only forgotten.
 */
export async function removeFoodImage(
  client: HasTransport,
  foodId: string,
  options?: { readonly signal?: AbortSignal | undefined },
): Promise<Food> {
  if (foodId === "") {
    throw new ValidationError("foodId", "removeFoodImage: a food id is required");
  }
  const response = await client.transport.request({
    method: "PATCH",
    path: `/v1/foods/custom/${encodeURIComponent(foodId)}`,
    body: { image_url: null },
    signal: options?.signal,
  });
  return decodeFood(response.body);
}

/** The photo as a request body: the Blob itself, or the bytes. */
function foodImageBody(
  image: FoodImage,
  options: UploadFoodImageOptions,
): { body: Blob | Uint8Array<ArrayBuffer>; size: number; contentType: string } {
  if (image instanceof Blob) {
    const type = options.contentType ?? (image.type !== "" ? image.type : undefined);
    return { body: image, size: image.size, contentType: type ?? "application/octet-stream" };
  }
  if (image === null || typeof image !== "object" || !(image.bytes instanceof Uint8Array)) {
    throw new ValidationError("image", "a photo is a Blob, or { bytes: Uint8Array }");
  }
  // A copy: exactly the photo's bytes, whatever larger buffer the view sat on.
  const bytes = image.bytes.slice();
  return {
    body: bytes,
    size: bytes.byteLength,
    contentType: options.contentType ?? image.contentType ?? "application/octet-stream",
  };
}

/** `image` and `imageUrl` are two ways to say the same thing; one call takes one. */
function onePhoto(call: string, image: FoodImage | undefined, imageUrl: string | null | undefined): void {
  if (image !== undefined && imageUrl !== undefined && imageUrl !== null) {
    throw new ValidationError("image", `${call}: pass an image or an imageUrl, not both`);
  }
}

/**
 * Puts a photo on a food that was just created. If the photo cannot be
 * stored the food is removed again, so a create either gives the food with
 * its photo or nothing, and trying again cannot leave two of them.
 */
async function withFirstPhoto(
  client: HasTransport,
  created: Food,
  image: FoodImage,
  signal: AbortSignal | undefined,
): Promise<Food> {
  try {
    return await uploadFoodImage(client, created.food_id, image, { signal });
  } catch (error) {
    try {
      // Not on the caller's signal: an aborted call must still clean up.
      await deleteCustomFood(client, created.food_id);
    } catch {
      // The upload's error is the one the caller needs.
    }
    throw error;
  }
}

export interface CustomServing {
  /**
   * **For an edit only.** In `foods.custom.update` it says which of the food's
   * servings this one replaces, and that serving keeps its id. Leave it out
   * for a serving that is new. `foods.custom.create` ignores it.
   */
  readonly servingId?: string | undefined;
  readonly description: string;
  /** How many of this serving the `nutrition` below describes. Usually 1. */
  readonly baseQuantity: number | string;
  readonly householdUnit?: string | undefined;
  readonly metricAmount?: number | string | undefined;
  /** `g` or `ml`. Required when `metricAmount` is set. */
  readonly metricUnit?: "g" | "ml" | undefined;
  readonly gramWeightPerHouseholdUnit?: number | string | undefined;
  readonly isMetricDefault?: boolean | undefined;
  /** `total` or `net`. Defaults to `total`; never derived from fibre. */
  readonly carbohydrateBasis?: "total" | "net" | undefined;
  /** `{"energy":{"value":243,"unit":"kcal"}, …}`. Numbers, never strings. */
  readonly nutrition: Readonly<Record<string, unknown>>;
}

export interface CreateCustomFoodParams {
  readonly name: string;
  readonly brand?: string | null | undefined;
  /**
   * The photo file. TrackCore stores it and the food comes back with
   * `image_url` and `image_small_url`. The food is created first and the
   * photo is sent second; if the photo cannot be stored the food is removed
   * again and the error is thrown. See {@link uploadFoodImage} for the errors.
   */
  readonly image?: FoodImage | undefined;
  /**
   * An `https` link to a photo of the food, hosted by you, in place of
   * `image`. TrackCore keeps the link and returns it as `food.image_url`; it
   * never fetches it. Anything else is `400 food_image_url_invalid`.
   */
  readonly imageUrl?: string | null | undefined;
  readonly servings: readonly CustomServing[];
  /**
   * Leave this out on a create: the first serving is the default. A new
   * food's servings get their ids when it is created, so there is no id to
   * name yet, and one that matches no serving is `422 serving_not_found`. To
   * choose another default, pass it to {@link updateCustomFood} with an id
   * from the food that came back.
   */
  readonly defaultServingId?: string | undefined;
  readonly signal?: AbortSignal | undefined;
}

/** `POST /v1/foods/custom` — define a food of your end user's own. */
export async function createCustomFood(
  client: HasTransport,
  params: CreateCustomFoodParams,
): Promise<Food> {
  onePhoto("createCustomFood", params.image, params.imageUrl);
  const response = await client.transport.request({
    method: "POST",
    path: "/v1/foods/custom",
    body: {
      name: params.name,
      brand: params.brand ?? null,
      image_url: params.imageUrl ?? null,
      default_serving_id: params.defaultServingId,
      servings: params.servings.map(servingBody),
    },
    signal: params.signal,
  });
  const food = decodeFood(response.body);
  if (params.image === undefined) return food;
  return withFirstPhoto(client, food, params.image, params.signal);
}

/** One serving as the API reads it. A key left `undefined` is not sent. */
function servingBody(serving: CustomServing): Record<string, unknown> {
  return {
    serving_id: serving.servingId,
    description: serving.description,
    base_quantity: serving.baseQuantity,
    household_unit: serving.householdUnit,
    metric_amount: serving.metricAmount,
    metric_unit: serving.metricUnit,
    gram_weight_per_household_unit: serving.gramWeightPerHouseholdUnit,
    is_metric_default: serving.isMetricDefault,
    carbohydrate_basis: serving.carbohydrateBasis,
    nutrition: serving.nutrition,
  };
}

export interface UpdateCustomFoodParams {
  readonly name?: string | undefined;
  /** `null` removes the brand. Left out, the brand is not touched. */
  readonly brand?: string | null | undefined;
  /**
   * A new photo file. TrackCore stores it and deletes the one it replaces.
   * Any other change in the same call is applied first; the photo is sent
   * second.
   */
  readonly image?: FoodImage | undefined;
  /**
   * A link to a photo you host, in place of `image`. `null` removes the
   * photo. Left out, the photo is not touched.
   */
  readonly imageUrl?: string | null | undefined;
  /**
   * **The whole list, in the order to show it.** It replaces the list the food
   * has. Give a serving the `servingId` it already has and it keeps that id; a
   * serving with none is new; a serving the food had that is not in the list
   * is removed.
   */
  readonly servings?: readonly CustomServing[] | undefined;
  /** Must be one of the servings the food has once this edit is applied. */
  readonly defaultServingId?: string | undefined;
  readonly signal?: AbortSignal | undefined;
}

/**
 * `PATCH /v1/foods/custom/{food_id}` — change a custom food after it was saved.
 *
 * **Only what you pass changes.** `{ name: "Protein bar" }` moves the name and
 * nothing else. Leaving a key out is not the same as passing `null`:
 * `brand: null` removes the brand.
 *
 * Diary entries already logged keep the numbers they were logged with: an
 * entry stores a copy of the food (P-002). A recipe that uses the food keeps
 * the nutrition it was computed with.
 *
 * Given a recipe's id it changes the recipe's `name`, `brand` and photo, and
 * the recipe keeps its id, its ingredients and its nutrition. `servings` and
 * `defaultServingId` are refused for a recipe (`400 recipe_not_editable`,
 * with `parameter` naming the one refused), and nothing in that call is
 * applied. {@link updateRecipe} is the same call with only the keys a recipe
 * takes.
 */
export async function updateCustomFood(
  client: HasTransport,
  foodId: string,
  params: UpdateCustomFoodParams,
): Promise<Food> {
  if (foodId === "") {
    throw new ValidationError("foodId", "updateCustomFood: a food id is required");
  }
  onePhoto("updateCustomFood", params.image, params.imageUrl);
  // Built key by key, so a key that was not passed is not in the body at all.
  // `undefined` would be dropped by the encoder anyway; `null` must survive,
  // because it is how a brand or a photo is removed.
  const body: Record<string, unknown> = {};
  if (params.name !== undefined) body["name"] = params.name;
  if (params.brand !== undefined) body["brand"] = params.brand;
  if (params.imageUrl !== undefined) body["image_url"] = params.imageUrl;
  if (params.servings !== undefined) body["servings"] = params.servings.map(servingBody);
  if (params.defaultServingId !== undefined) body["default_serving_id"] = params.defaultServingId;
  return editOwnFood(client, "updateCustomFood", foodId, body, params.image, params.signal,
    "Pass a name, a brand, an image, an imageUrl, servings or a defaultServingId.");
}

/** The edit both kinds of own food share: the JSON changes first, then the photo. */
async function editOwnFood(
  client: HasTransport,
  call: string,
  foodId: string,
  body: Record<string, unknown>,
  image: FoodImage | undefined,
  signal: AbortSignal | undefined,
  whatToPass: string,
): Promise<Food> {
  const changes = Object.keys(body).length > 0;
  if (!changes && image === undefined) {
    // Caught here so it fails at the call site and not after a round trip.
    // The server's `400 custom_food_edit_empty` remains the authority.
    throw new ValidationError("params", `${call}: nothing to change. ${whatToPass}`);
  }
  let food: Food | undefined;
  if (changes) {
    const response = await client.transport.request({
      method: "PATCH",
      path: `/v1/foods/custom/${encodeURIComponent(foodId)}`,
      body,
      signal,
    });
    food = decodeFood(response.body);
  }
  if (image !== undefined) return uploadFoodImage(client, foodId, image, { signal });
  return food as Food;
}

export interface UpdateRecipeParams {
  readonly name?: string | undefined;
  /** `null` removes the brand. Left out, the brand is not touched. */
  readonly brand?: string | null | undefined;
  /** A new photo file. TrackCore stores it and deletes the one it replaces. */
  readonly image?: FoodImage | undefined;
  /**
   * A link to a photo you host, in place of `image`. `null` removes the
   * photo. Left out, the photo is not touched.
   */
  readonly imageUrl?: string | null | undefined;
  readonly signal?: AbortSignal | undefined;
}

/**
 * `PATCH /v1/foods/custom/{food_id}` with a recipe's id — rename a recipe or
 * change its photo.
 *
 * The recipe is renamed in place. Its `food_id` does not change, its
 * ingredients and nutrition are not touched or recomputed, and a favourite or
 * a diary entry that names it still finds it. So a saved meal is renamed with
 * this one call, not by creating a new recipe and deleting the old one.
 *
 * Only `name`, `brand` and the photo can be changed. A recipe's servings are
 * computed from its ingredients.
 */
export async function updateRecipe(
  client: HasTransport,
  foodId: string,
  params: UpdateRecipeParams,
): Promise<Food> {
  if (foodId === "") {
    throw new ValidationError("foodId", "updateRecipe: a food id is required");
  }
  onePhoto("updateRecipe", params.image, params.imageUrl);
  const body: Record<string, unknown> = {};
  if (params.name !== undefined) body["name"] = params.name;
  if (params.brand !== undefined) body["brand"] = params.brand;
  if (params.imageUrl !== undefined) body["image_url"] = params.imageUrl;
  return editOwnFood(client, "updateRecipe", foodId, body, params.image, params.signal,
    "Pass a name, a brand, an image or an imageUrl.");
}

/**
 * `DELETE /v1/foods/custom/{food_id}` — remove one.
 *
 * Past diary entries that used it keep working: an entry stores a copy of the
 * food, not a reference (P-002). Deleting only stops it being logged again.
 * A photo TrackCore stored for the food is deleted with it.
 */
export async function deleteCustomFood(
  client: HasTransport,
  foodId: string,
  options?: { readonly signal?: AbortSignal | undefined },
): Promise<DeletionReceipt> {
  const response = await client.transport.request({
    method: "DELETE",
    path: `/v1/foods/custom/${encodeURIComponent(foodId)}`,
    signal: options?.signal,
  });
  return decodeDeletionReceipt(response.body);
}

export interface RecipeIngredient {
  readonly foodId: string;
  readonly servingId: string;
  /** How many of that serving goes into the recipe. */
  readonly quantity: number | string | Decimal;
  readonly note?: string | undefined;
}

export interface CreateRecipeParams {
  readonly name: string;
  readonly brand?: string | null | undefined;
  /**
   * The photo file. TrackCore stores it and the recipe comes back with
   * `image_url` and `image_small_url`. The recipe is created first and the
   * photo is sent second; if the photo cannot be stored the recipe is removed
   * again and the error is thrown.
   */
  readonly image?: FoodImage | undefined;
  /**
   * An `https` link to a photo you host, in place of `image`. One that is
   * not an `https` link is left out by the server, and the recipe is created
   * with no photo.
   */
  readonly imageUrl?: string | null | undefined;
  /** The yield: "this makes 4". Per-serving nutrition is the total over this. */
  readonly recipeServings: number | string;
  readonly directions?: readonly string[] | undefined;
  readonly ingredients: readonly RecipeIngredient[];
  readonly signal?: AbortSignal | undefined;
}

/**
 * `POST /v1/foods/recipes` — a food computed from other foods.
 *
 * Ingredients may be provider foods, the end user's own custom foods, or other
 * recipes. The nutrition is summed server-side across **every** nutrient any
 * ingredient models — a recipe of a 6-nutrient food and a 17-nutrient food
 * carries 17, not 6.
 *
 * `data_quality` comes back `partial` when some ingredient did not model a
 * nutrient the others did, which is the honest signal that a figure in the
 * total counted fewer foods than the recipe has.
 */
export async function createRecipe(client: HasTransport, params: CreateRecipeParams): Promise<Food> {
  onePhoto("createRecipe", params.image, params.imageUrl);
  const response = await client.transport.request({
    method: "POST",
    path: "/v1/foods/recipes",
    body: {
      name: params.name,
      brand: params.brand ?? null,
      image_url: params.imageUrl ?? undefined,
      recipe_servings: params.recipeServings,
      directions: params.directions,
      ingredients: params.ingredients.map((ingredient) => ({
        food_id: ingredient.foodId,
        serving_id: ingredient.servingId,
        quantity: ingredient.quantity,
        note: ingredient.note,
      })),
    },
    signal: params.signal,
  });
  const recipe = decodeFood(response.body);
  if (params.image === undefined) return recipe;
  return withFirstPhoto(client, recipe, params.image, params.signal);
}
