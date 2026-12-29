/**
 * A photo or a recording given as bytes, on a runtime that cannot make a
 * Blob from bytes. React Native is that runtime: `new Blob([arrayBuffer])`
 * throws there, so the form is written by the SDK and sent as bytes.
 */

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { TrackCore } from "../src/client.js";
import { fileForm } from "../src/form.js";
import type { FetchLike } from "../src/transport.js";

const SECRET = `tc_sk_live_${"7kQ2mF4xT9bR3vN8pL5wC1yH6zJ0dG7sA4eU2iO9kM3"}`;
const PHOTO = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0x0d, 0x0a, 0x2d, 0x2d, 0x00, 0xff, 0xd9]);

const LABEL = '{"status":"ok","is_product_label":true,"food":{"food_type":"custom_food","servings":[]}}';
const SCAN = '{"status":"ok","result_kind":"plated_portions","items":[]}';
const NLP = '{"text":"an apple","transcript":"an apple","results":[],"items":[]}';

const RealBlob = globalThis.Blob;
// Node loads its fetch classes on first use and they remember the Blob class
// they saw then. Use them once here, before any test swaps Blob.
void new FormData();
void new Response();

/** React Native's Blob: parts may be strings and Blobs, never bytes. */
class NoBytesBlob extends RealBlob {
  constructor(parts?: BlobPart[], options?: BlobPropertyBag) {
    if ((parts ?? []).some((part) => part instanceof ArrayBuffer || ArrayBuffer.isView(part))) {
      throw new Error("Creating blobs from 'ArrayBuffer' and 'ArrayBufferView' are not supported");
    }
    super(parts, options);
  }
}

interface Sent {
  path: string;
  body: unknown;
  contentType: string | null;
}

function client(answer: string): { client: TrackCore; sent: Sent[] } {
  const sent: Sent[] = [];
  const fetchImpl: FetchLike = async (input, init) => {
    sent.push({
      path: new URL(String(input)).pathname,
      body: init.body,
      contentType: new Headers(init.headers as Record<string, string>).get("Content-Type"),
    });
    return {
      status: 200,
      headers: new Headers({ "Content-Type": "application/json", "X-Request-Id": "req_test" }),
      text: async () => answer,
    } as unknown as Response;
  };
  return { client: new TrackCore({ apiKey: SECRET, fetch: fetchImpl, retry: { maxAttempts: 1 } }), sent };
}

/** Reads the form back the way a server would. */
async function formOf(call: Sent | undefined): Promise<FormData> {
  expect(call?.body).toBeInstanceOf(Uint8Array);
  expect(call?.contentType).toMatch(/^multipart\/form-data; boundary=trackcore-form-[0-9a-f]{16}$/);
  return new Response(call?.body as Uint8Array<ArrayBuffer>, { headers: { "Content-Type": call?.contentType as string } }).formData();
}

async function fileOf(form: FormData, field: string): Promise<{ bytes: number[]; type: string; name: string }> {
  const file = form.get(field) as File;
  return { bytes: [...new Uint8Array(await file.arrayBuffer())], type: file.type, name: file.name };
}

describe("where a Blob cannot be made from bytes", () => {
  beforeEach(() => vi.stubGlobal("Blob", NoBytesBlob));
  afterEach(() => vi.unstubAllGlobals());

  it("the runtime in this test really refuses bytes", () => {
    expect(() => new Blob([PHOTO.buffer as ArrayBuffer])).toThrow(/not supported/);
  });

  it("label.extract sends the photo's bytes in a form it wrote itself", async () => {
    const { client: tc, sent } = client(LABEL);
    await tc.label.extract({ bytes: PHOTO, contentType: "image/png", filename: "label.png" });
    expect(sent[0]?.path).toBe("/v1/label");
    const form = await formOf(sent[0]);
    expect(await fileOf(form, "image")).toEqual({ bytes: [...PHOTO], type: "image/png", name: "label.png" });
  });

  it("image.food sends the photo and the note, and the note keeps its characters", async () => {
    const { client: tc, sent } = client(SCAN);
    await tc.image.food({ bytes: PHOTO }, { description: "crème brûlée, 150 g 🍮" });
    expect(sent[0]?.path).toBe("/v1/image/food");
    const form = await formOf(sent[0]);
    expect(await fileOf(form, "image")).toEqual({ bytes: [...PHOTO], type: "image/jpeg", name: "food.jpg" });
    expect(form.get("description")).toBe("crème brûlée, 150 g 🍮");
  });

  it("image.fridge with no note sends the photo alone", async () => {
    const { client: tc, sent } = client(SCAN);
    await tc.image.fridge({ bytes: PHOTO });
    const form = await formOf(sent[0]);
    expect(form.has("image")).toBe(true);
    expect(form.has("description")).toBe(false);
  });

  it("nlp.fromSpeech sends the recording and the context", async () => {
    const { client: tc, sent } = client(NLP);
    await tc.nlp.fromSpeech({ bytes: PHOTO, contentType: "audio/m4a", filename: 'my "voice".m4a' }, { context: "an apple" });
    expect(sent[0]?.path).toBe("/v1/nlp");
    const form = await formOf(sent[0]);
    expect(await fileOf(form, "audio")).toEqual({ bytes: [...PHOTO], type: "audio/m4a", name: "my voice.m4a" });
    expect(form.get("context")).toBe("an apple");
  });

  it("sends only the file's bytes when they are a view on a larger buffer", async () => {
    const { client: tc, sent } = client(LABEL);
    const larger = new Uint8Array([7, 7, 7, ...PHOTO, 7, 7]);
    await tc.label.extract({ bytes: larger.subarray(3, 3 + PHOTO.length) });
    expect((await fileOf(await formOf(sent[0]), "image")).bytes).toEqual([...PHOTO]);
  });

  it("a Blob the runtime made itself still goes in a FormData", () => {
    const form = fileForm({ field: "image", file: new Blob(["x"]), contentType: "image/jpeg", filename: "a.jpg" });
    expect(form.rawBody).toBeInstanceOf(FormData);
    expect(form.headers).toBeUndefined();
  });
});

describe("where a Blob can be made from bytes", () => {
  it("bytes go in a FormData, and fetch writes the form", () => {
    const form = fileForm({ field: "image", file: { bytes: PHOTO }, contentType: "image/jpeg", filename: "a.jpg" }, [["description", "x"]]);
    expect(form.rawBody).toBeInstanceOf(FormData);
    expect(form.headers).toBeUndefined();
    expect((form.rawBody as FormData).get("description")).toBe("x");
  });
});
