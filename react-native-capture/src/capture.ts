/**
 * A photo from the camera or the gallery, or several from the gallery, sent
 * through the core client.
 *
 * This package owns the picker. The core `@trackcore/react-native` package
 * takes bytes and opens nothing, so an app that never photographs a label
 * links no picker; this package is where the camera and the photo library
 * come in. It mirrors `trackcore_label` on Flutter: the same three calls, the
 * same `null` on cancel, the same refusal of a meal photo that is neither
 * JPEG nor PNG before anything is sent.
 *
 * Declare the permissions in the host app. This package cannot write the
 * usage strings, because those strings are the app's:
 *
 * iOS `Info.plist`: `NSCameraUsageDescription` and
 * `NSPhotoLibraryUsageDescription`.
 * Android: `android.permission.CAMERA` for the camera; the gallery needs no
 * permission on Android 13 and later, and `READ_EXTERNAL_STORAGE` before it.
 */

/** Where the photo comes from. */
export type CaptureSource = "camera" | "gallery";

/** One photo ready to send. */
export interface CapturedPhoto {
  readonly bytes: Uint8Array;
  /** The file name sent with the upload. */
  readonly filename: string;
  /** `image/jpeg`, `image/png`, `image/webp` or `image/heic`. */
  readonly contentType: string;
}

/** What a picker is asked for. */
export interface PickOptions {
  /** The long side is resized down to this. */
  readonly maxWidth: number;
  /** 0 to 1. A value below 1 makes the picker write JPEG. */
  readonly quality: number;
}

/** Something that can produce one photo. */
export interface PhotoPicker {
  /** Opens `source` and resolves the photo, or `null` if the user cancels. */
  pick(source: CaptureSource, options: PickOptions): Promise<CapturedPhoto | null>;
  /**
   * Opens the gallery for up to `limit` photos and resolves them in the
   * order the user chose, or `null` if the user cancels. Optional: a custom
   * picker without it cannot be used with the several-photo calls.
   */
  pickMany?(options: PickOptions, limit: number): Promise<CapturedPhoto[] | null>;
}

/**
 * A denied or unavailable camera or photo library.
 *
 * `code` is the picker's own code: `permission`, `camera_unavailable` or
 * `others`. It is not a TrackCore HTTP error code.
 */
export class TrackCorePhotoPermissionError extends Error {
  readonly code: string;

  constructor(code: string, message: string) {
    super(message === "" ? `The picker failed: ${code}` : message);
    this.name = "TrackCorePhotoPermissionError";
    this.code = code;
  }
}

/** A meal or fridge photo that is neither JPEG nor PNG, refused before sending. */
export class TrackCorePhotoFormatError extends Error {
  readonly code = "unsupported_image_format";

  constructor() {
    super("Only image/jpeg and image/png are accepted for a meal or fridge photo.");
    this.name = "TrackCorePhotoFormatError";
  }
}

/** The part of the core client these functions use. `TrackCoreClient` satisfies it. */
export interface CaptureClient {
  readonly label: {
    extract(image: CapturedPhoto, options?: { readonly filename?: string; readonly contentType?: string }): Promise<unknown>;
  };
  readonly image: {
    food(image: CapturedPhoto, options?: RecognizeOptions): Promise<unknown>;
    fridge(image: CapturedPhoto, options?: RecognizeOptions): Promise<unknown>;
    /** `@trackcore/react-native` 0.8.0 and later. */
    foodPhotos?(images: readonly CapturedPhoto[], options?: RecognizeOptions): Promise<unknown>;
    /** `@trackcore/react-native` 0.8.0 and later. */
    fridgePhotos?(images: readonly CapturedPhoto[], options?: RecognizeOptions): Promise<unknown>;
  };
}

interface RecognizeOptions {
  readonly region?: string | undefined;
  readonly language?: string | undefined;
  readonly description?: string | undefined;
  readonly filename?: string | undefined;
  readonly contentType?: string | undefined;
}

// ---------------------------------------------------------------------------
// react-native-image-picker
// ---------------------------------------------------------------------------

/** The subset of `react-native-image-picker`'s response this package reads. */
export interface PickerResponse {
  readonly didCancel?: boolean | undefined;
  readonly errorCode?: string | undefined;
  readonly errorMessage?: string | undefined;
  readonly assets?: ReadonlyArray<PickerAsset> | undefined;
}

export interface PickerAsset {
  readonly base64?: string | undefined;
  readonly fileName?: string | undefined;
  readonly type?: string | undefined;
}

/** The options this package sends to `launchCamera` and `launchImageLibrary`. */
export interface PickerLaunchOptions {
  readonly mediaType: "photo";
  readonly maxWidth: number;
  readonly maxHeight: number;
  readonly quality: number;
  readonly includeBase64: true;
  /** 1 for a single photo; the caller's limit for a several-photo pick. */
  readonly selectionLimit: number;
}

export type PickerLaunch = (options: PickerLaunchOptions) => Promise<PickerResponse>;

/**
 * The default picker: camera or gallery, via `react-native-image-picker`.
 *
 * The two launch functions are injectable so the mapping can be tested
 * without a device. The bytes come back base64-encoded from the picker and
 * are decoded here, so the file is never read a second time.
 */
export class ImagePickerPhotos implements PhotoPicker {
  private readonly launchCamera: PickerLaunch;
  private readonly launchLibrary: PickerLaunch;

  constructor(launchers?: { readonly launchCamera: PickerLaunch; readonly launchImageLibrary: PickerLaunch }) {
    if (launchers) {
      this.launchCamera = launchers.launchCamera;
      this.launchLibrary = launchers.launchImageLibrary;
    } else {
      // Resolved lazily so the package can be imported, and its pure parts
      // tested, where the native module is not linked.
      // eslint-disable-next-line @typescript-eslint/no-require-imports
      const picker = require("react-native-image-picker") as {
        launchCamera: PickerLaunch;
        launchImageLibrary: PickerLaunch;
      };
      this.launchCamera = picker.launchCamera;
      this.launchLibrary = picker.launchImageLibrary;
    }
  }

  async pick(source: CaptureSource, options: PickOptions): Promise<CapturedPhoto | null> {
    const launch = source === "camera" ? this.launchCamera : this.launchLibrary;
    const response = await launch({
      mediaType: "photo",
      maxWidth: options.maxWidth,
      maxHeight: options.maxWidth,
      quality: options.quality,
      includeBase64: true,
      selectionLimit: 1,
    });
    return photoFromResponse(response);
  }

  async pickMany(options: PickOptions, limit: number): Promise<CapturedPhoto[] | null> {
    const response = await this.launchLibrary({
      mediaType: "photo",
      maxWidth: options.maxWidth,
      maxHeight: options.maxWidth,
      quality: options.quality,
      includeBase64: true,
      selectionLimit: limit,
    });
    return photosFromResponse(response);
  }
}

/** Reads a picker response into a photo, `null` on cancel, or throws on a picker error. */
export function photoFromResponse(response: PickerResponse): CapturedPhoto | null {
  if (response.didCancel) return null;
  if (response.errorCode !== undefined) {
    throw new TrackCorePhotoPermissionError(response.errorCode, response.errorMessage ?? "");
  }
  const asset = response.assets?.[0];
  if (asset === undefined) return null;
  return photoFromAsset(asset);
}

/** Reads every photo of a several-photo pick, in order; `null` on cancel or an empty selection. */
export function photosFromResponse(response: PickerResponse): CapturedPhoto[] | null {
  if (response.didCancel) return null;
  if (response.errorCode !== undefined) {
    throw new TrackCorePhotoPermissionError(response.errorCode, response.errorMessage ?? "");
  }
  const assets = response.assets ?? [];
  if (assets.length === 0) return null;
  return assets.map(photoFromAsset);
}

function photoFromAsset(asset: PickerAsset): CapturedPhoto {
  if (asset.base64 === undefined || asset.base64 === "") {
    throw new TrackCorePhotoPermissionError("others", "The picker returned a photo without its bytes.");
  }
  const filename = cleanFilename(asset.fileName, "label.jpg");
  return {
    bytes: decodeBase64(asset.base64),
    filename,
    contentType: contentTypeFor({ mimeType: asset.type, filename }),
  };
}

/**
 * The content type sent for a picked file.
 *
 * A declared image type is kept. Anything else is chosen from the file name,
 * and a name with no known extension is sent as JPEG.
 */
export function contentTypeFor({ mimeType, filename }: { readonly mimeType?: string | undefined; readonly filename: string }): string {
  switch (mimeType?.toLowerCase()) {
    case "image/jpeg":
    case "image/png":
    case "image/webp":
    case "image/heic":
      return mimeType!.toLowerCase();
    case "image/jpg":
      return "image/jpeg";
    case "image/heif":
      return "image/heic";
  }
  const lower = filename.toLowerCase();
  if (lower.endsWith(".png")) return "image/png";
  if (lower.endsWith(".webp")) return "image/webp";
  if (lower.endsWith(".heic") || lower.endsWith(".heif")) return "image/heic";
  return "image/jpeg";
}

function cleanFilename(name: string | undefined, fallback: string): string {
  const cleaned = (name ?? "").replace(/[\r\n"]/g, "").trim();
  return cleaned === "" ? fallback : cleaned;
}

const BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const LOOKUP = new Uint8Array(256);
for (let i = 0; i < BASE64.length; i++) LOOKUP[BASE64.charCodeAt(i)] = i;
LOOKUP["-".charCodeAt(0)] = 62;
LOOKUP["_".charCodeAt(0)] = 63;

/**
 * Decodes base64, standard or URL-safe, with or without padding.
 *
 * Written here rather than taken from a global because `atob` is absent on
 * older Hermes and `Buffer` is Node's, and a picker result must decode on
 * every engine the core SDK supports.
 */
export function decodeBase64(text: string): Uint8Array {
  const clean = text.replace(/[^A-Za-z0-9+/\-_]/g, "");
  const out = new Uint8Array(Math.floor((clean.length * 3) / 4));
  let o = 0;
  for (let i = 0; i + 1 < clean.length; i += 4) {
    const a = LOOKUP[clean.charCodeAt(i)]!;
    const b = LOOKUP[clean.charCodeAt(i + 1)]!;
    const c = i + 2 < clean.length ? LOOKUP[clean.charCodeAt(i + 2)]! : 0;
    const d = i + 3 < clean.length ? LOOKUP[clean.charCodeAt(i + 3)]! : 0;
    out[o++] = (a << 2) | (b >> 4);
    if (i + 2 < clean.length) out[o++] = ((b & 15) << 4) | (c >> 2);
    if (i + 3 < clean.length) out[o++] = ((c & 3) << 6) | d;
  }
  return out.subarray(0, o);
}

// ---------------------------------------------------------------------------
// The three calls
// ---------------------------------------------------------------------------

export interface CaptureOptions {
  readonly client: CaptureClient;
  readonly source: CaptureSource;
  /** Defaults to `react-native-image-picker`. */
  readonly picker?: PhotoPicker | undefined;
}

export interface RecognizeCaptureOptions extends CaptureOptions {
  /** Two-letter region. Checked by the server, and otherwise has no effect. */
  readonly region?: string | undefined;
  /** Checked by the server, and otherwise has no effect. */
  readonly language?: string | undefined;
  /**
   * The user's own note about the photo, such as "turkey burger, about
   * 150 g of fries". Optional, and a hint only: it is used where it fits
   * what the photo shows. Only the first 500 characters are used. Needs
   * a core client that sends it; an older one leaves it out.
   */
  readonly description?: string | undefined;
}

/** The label photo is kept large: the scanner reads digits, and wants about 1200 pixels across the label. */
const LABEL_PICK: PickOptions = { maxWidth: 2000, quality: 0.9 };
/** A meal photo is kept near 512 pixels on the long side, which fits the recognition provider's limit. */
const MEAL_PICK: PickOptions = { maxWidth: 512, quality: 0.85 };

/**
 * Takes or picks a nutrition label photo and sends it to Label AI.
 *
 * Resolves with the scanner's reading, or `null` when the user cancels.
 * A denied permission rejects with {@link TrackCorePhotoPermissionError}.
 */
export async function captureLabel({ client, source, picker }: CaptureOptions): Promise<unknown | null> {
  const photo = await (picker ?? new ImagePickerPhotos()).pick(source, LABEL_PICK);
  if (photo === null) return null;
  return client.label.extract(photo, { filename: photo.filename, contentType: photo.contentType });
}

/**
 * Takes or picks a meal photo and sends it to Food Scan.
 *
 * Resolves with the recognition, or `null` when the user cancels. A photo
 * that is neither JPEG nor PNG rejects with {@link TrackCorePhotoFormatError}
 * before anything is sent.
 */
export async function captureFood({ client, source, picker, region, language, description }: RecognizeCaptureOptions): Promise<unknown | null> {
  const photo = await (picker ?? new ImagePickerPhotos()).pick(source, MEAL_PICK);
  if (photo === null) return null;
  const typed = jpegOrPng(photo, "food.jpg");
  return client.image.food(typed, { filename: typed.filename, contentType: typed.contentType, region, language, description });
}

/** Takes or picks a fridge photo and sends it to FridgeAI. Same capture as {@link captureFood}. */
export async function captureFridge({ client, source, picker, region, language, description }: RecognizeCaptureOptions): Promise<unknown | null> {
  const photo = await (picker ?? new ImagePickerPhotos()).pick(source, MEAL_PICK);
  if (photo === null) return null;
  const typed = jpegOrPng(photo, "fridge.jpg");
  return client.image.fridge(typed, { filename: typed.filename, contentType: typed.contentType, region, language, description });
}

/** The most photos one several-photo call picks and sends. The core client takes no more. */
export const MAX_PHOTOS = 10;

export interface RecognizeManyCaptureOptions {
  readonly client: CaptureClient;
  /** How many photos the user may choose, 1 to 10. Default 10. */
  readonly limit?: number | undefined;
  /** Defaults to `react-native-image-picker`. */
  readonly picker?: PhotoPicker | undefined;
  /** Two-letter region. Checked by the server, and otherwise has no effect. */
  readonly region?: string | undefined;
  /** Checked by the server, and otherwise has no effect. */
  readonly language?: string | undefined;
  /**
   * The user's own note about the photo, such as "turkey burger, about
   * 150 g of fries". Optional, and a hint only: it is used where it fits
   * what the photo shows. Only the first 500 characters are used. Needs
   * a core client that sends it; an older one leaves it out.
   */
  readonly description?: string | undefined;
}

/**
 * Lets the user choose several meal photos from the gallery and scans them
 * as one meal.
 *
 * Resolves with the core client's `image.foodPhotos` result, or `null` when
 * the user cancels. Each photo is its own metered scan. The gallery is the
 * only source: a camera takes one photo at a time, so an app that shoots
 * several collects them itself and calls `client.image.foodPhotos`.
 */
export function captureFoodPhotos(options: RecognizeManyCaptureOptions): Promise<unknown | null> {
  return captureMany(options, "food");
}

/** Several fridge photos from the gallery, scanned as one fridge. Same behaviour as {@link captureFoodPhotos}. */
export function captureFridgePhotos(options: RecognizeManyCaptureOptions): Promise<unknown | null> {
  return captureMany(options, "fridge");
}

async function captureMany(
  { client, limit = MAX_PHOTOS, picker, region, language, description }: RecognizeManyCaptureOptions,
  kind: "food" | "fridge",
): Promise<unknown | null> {
  if (!Number.isInteger(limit) || limit < 1 || limit > MAX_PHOTOS) {
    throw new RangeError(`limit must be a whole number from 1 to ${MAX_PHOTOS}.`);
  }
  const send = kind === "food" ? client.image.foodPhotos : client.image.fridgePhotos;
  if (send === undefined) {
    throw new Error("Scanning several photos needs @trackcore/react-native 0.8.0 or later.");
  }
  const chosen = picker ?? new ImagePickerPhotos();
  if (chosen.pickMany === undefined) {
    throw new Error("This picker cannot choose several photos: it has no pickMany.");
  }
  const photos = await chosen.pickMany(MEAL_PICK, limit);
  if (photos === null) return null;
  // Some galleries ignore the limit. Nothing past it is sent.
  const typed = photos.slice(0, limit).map((photo, at) => jpegOrPng(photo, `${kind}-${at + 1}.jpg`));
  return send.call(client.image, typed, { region, language, description });
}

/** Keeps a JPEG or PNG and names it; refuses anything else by its magic bytes, not its declared type. */
export function jpegOrPng(photo: CapturedPhoto, fallbackName: string): CapturedPhoto {
  const b = photo.bytes;
  const jpeg = b.length >= 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff;
  const png = b.length >= 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47;
  if (jpeg) return { bytes: b, filename: fallbackName, contentType: "image/jpeg" };
  if (png) return { bytes: b, filename: fallbackName.replace(/\.jpg$/, ".png"), contentType: "image/png" };
  throw new TrackCorePhotoFormatError();
}
