import {
  ImagePickerPhotos,
  TrackCorePhotoFormatError,
  TrackCorePhotoPermissionError,
  captureFood,
  captureFridge,
  captureLabel,
  contentTypeFor,
  decodeBase64,
  photoFromResponse,
  type CaptureClient,
  type CapturedPhoto,
  type PhotoPicker,
  type PickerResponse,
} from "../src";

const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46]);
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00]);
const GIF = new Uint8Array([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);

function base64Of(bytes: Uint8Array): string {
  return Buffer.from(bytes).toString("base64");
}

function pickerOf(photo: CapturedPhoto | null): PhotoPicker & { calls: Array<{ source: string; maxWidth: number }> } {
  const calls: Array<{ source: string; maxWidth: number }> = [];
  return {
    calls,
    async pick(source, options) {
      calls.push({ source, maxWidth: options.maxWidth });
      return photo;
    },
  };
}

function clientSpy(): CaptureClient & { sent: Array<{ route: string; image: CapturedPhoto; options: unknown }> } {
  const sent: Array<{ route: string; image: CapturedPhoto; options: unknown }> = [];
  return {
    sent,
    label: {
      async extract(image, options) {
        sent.push({ route: "label", image, options });
        return { status: "ok", is_product_label: true, food: {} };
      },
    },
    image: {
      async food(image, options) {
        sent.push({ route: "food", image, options });
        return { status: "ok", result_kind: "food", items: [] };
      },
      async fridge(image, options) {
        sent.push({ route: "fridge", image, options });
        return { status: "ok", result_kind: "fridge", items: [] };
      },
    },
  };
}

describe("base64", () => {
  it("decodes standard, url-safe and unpadded input to the same bytes", () => {
    const bytes = new Uint8Array([0, 1, 2, 250, 251, 252, 253, 254, 255, 62, 63]);
    const standard = Buffer.from(bytes).toString("base64");
    expect(decodeBase64(standard)).toEqual(bytes);
    expect(decodeBase64(standard.replace(/=+$/, ""))).toEqual(bytes);
    expect(decodeBase64(standard.replace(/\+/g, "-").replace(/\//g, "_"))).toEqual(bytes);
    expect(decodeBase64("")).toEqual(new Uint8Array(0));
    expect(decodeBase64(base64Of(new Uint8Array([7])))).toEqual(new Uint8Array([7]));
    expect(decodeBase64(base64Of(new Uint8Array([7, 8])))).toEqual(new Uint8Array([7, 8]));
  });
});

describe("content type", () => {
  it("keeps a declared image type, falls back to the file name, then to jpeg", () => {
    expect(contentTypeFor({ mimeType: "image/PNG", filename: "x.jpg" })).toBe("image/png");
    expect(contentTypeFor({ mimeType: "image/jpg", filename: "x" })).toBe("image/jpeg");
    expect(contentTypeFor({ mimeType: "image/heif", filename: "x" })).toBe("image/heic");
    expect(contentTypeFor({ mimeType: "application/octet-stream", filename: "IMG_1.HEIC" })).toBe("image/heic");
    expect(contentTypeFor({ filename: "photo.webp" })).toBe("image/webp");
    expect(contentTypeFor({ filename: "photo" })).toBe("image/jpeg");
  });
});

describe("the picker response", () => {
  it("is null on cancel and on an empty selection", () => {
    expect(photoFromResponse({ didCancel: true })).toBeNull();
    expect(photoFromResponse({ assets: [] })).toBeNull();
  });

  it("decodes the asset and cleans the file name", () => {
    const photo = photoFromResponse({ assets: [{ base64: base64Of(JPEG), fileName: ' my "label"\n.jpeg ', type: "image/jpeg" }] });
    expect(photo).not.toBeNull();
    expect(photo!.bytes).toEqual(JPEG);
    expect(photo!.filename).toBe("my label.jpeg");
    expect(photo!.contentType).toBe("image/jpeg");
    expect(photoFromResponse({ assets: [{ base64: base64Of(PNG) }] })!.filename).toBe("label.jpg");
  });

  it("surfaces the picker's own code on a refusal", () => {
    expect(() => photoFromResponse({ errorCode: "permission", errorMessage: "Camera permission denied" })).toThrow(
      expect.objectContaining({ name: "TrackCorePhotoPermissionError", code: "permission", message: "Camera permission denied" }),
    );
    expect(() => photoFromResponse({ errorCode: "camera_unavailable" })).toThrow(TrackCorePhotoPermissionError);
    expect(() => photoFromResponse({ assets: [{ fileName: "x.jpg" }] })).toThrow(TrackCorePhotoPermissionError);
  });

  it("launches the camera or the library with one photo, base64 and the size asked for", async () => {
    const launches: Array<{ which: string; options: unknown }> = [];
    const response: PickerResponse = { assets: [{ base64: base64Of(JPEG), fileName: "a.jpg", type: "image/jpeg" }] };
    const picker = new ImagePickerPhotos({
      launchCamera: async (options) => {
        launches.push({ which: "camera", options });
        return response;
      },
      launchImageLibrary: async (options) => {
        launches.push({ which: "library", options });
        return response;
      },
    });
    await picker.pick("camera", { maxWidth: 2000, quality: 0.9 });
    await picker.pick("gallery", { maxWidth: 512, quality: 0.85 });
    expect(launches).toEqual([
      { which: "camera", options: { mediaType: "photo", maxWidth: 2000, maxHeight: 2000, quality: 0.9, includeBase64: true, selectionLimit: 1 } },
      { which: "library", options: { mediaType: "photo", maxWidth: 512, maxHeight: 512, quality: 0.85, includeBase64: true, selectionLimit: 1 } },
    ]);
  });
});

describe("captureLabel", () => {
  it("does not send anything when the user cancels", async () => {
    const client = clientSpy();
    await expect(captureLabel({ client, source: "camera", picker: pickerOf(null) })).resolves.toBeNull();
    expect(client.sent).toEqual([]);
  });

  it("posts the photo with its name and type, at label size", async () => {
    const client = clientSpy();
    const picker = pickerOf({ bytes: PNG, filename: "label.png", contentType: "image/png" });
    const reading = await captureLabel({ client, source: "gallery", picker });
    expect(reading).toEqual({ status: "ok", is_product_label: true, food: {} });
    expect(picker.calls).toEqual([{ source: "gallery", maxWidth: 2000 }]);
    expect(client.sent).toEqual([{ route: "label", image: { bytes: PNG, filename: "label.png", contentType: "image/png" }, options: { filename: "label.png", contentType: "image/png" } }]);
  });
});

describe("captureFood and captureFridge", () => {
  it("posts a jpeg at meal size with the region", async () => {
    const client = clientSpy();
    const picker = pickerOf({ bytes: JPEG, filename: "IMG_0001.HEIC", contentType: "image/heic" });
    await captureFood({ client, source: "camera", picker, region: "GB", language: "en" });
    expect(picker.calls).toEqual([{ source: "camera", maxWidth: 512 }]);
    // Named by what the bytes are, not by what the picker called the file.
    expect(client.sent[0]).toEqual({ route: "food", image: { bytes: JPEG, filename: "food.jpg", contentType: "image/jpeg" }, options: { filename: "food.jpg", contentType: "image/jpeg", region: "GB", language: "en" } });
  });

  it("posts a png to the fridge route", async () => {
    const client = clientSpy();
    await captureFridge({ client, source: "gallery", picker: pickerOf({ bytes: PNG, filename: "x.png", contentType: "image/png" }) });
    expect(client.sent[0]).toMatchObject({ route: "fridge", image: { filename: "fridge.png", contentType: "image/png" } });
  });

  it("refuses a photo that is neither jpeg nor png before sending", async () => {
    const client = clientSpy();
    await expect(captureFood({ client, source: "camera", picker: pickerOf({ bytes: GIF, filename: "x.gif", contentType: "image/jpeg" }) })).rejects.toThrow(TrackCorePhotoFormatError);
    expect(client.sent).toEqual([]);
  });

  it("is null when the user cancels", async () => {
    const client = clientSpy();
    await expect(captureFridge({ client, source: "camera", picker: pickerOf(null) })).resolves.toBeNull();
    expect(client.sent).toEqual([]);
  });
});
