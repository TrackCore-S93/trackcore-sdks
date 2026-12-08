/**
 * TrackCore photo capture for React Native.
 *
 * Optional. `@trackcore/react-native` does not depend on this package, so an
 * app that only searches for food links no picker.
 *
 * ```ts
 * const reading = await captureLabel({ client, source: "camera" });
 * if (reading === null) return;            // the user cancelled
 * if (reading.food === null) showNotALabel();
 * ```
 */

export {
  captureLabel,
  captureFood,
  captureFridge,
  captureFoodPhotos,
  captureFridgePhotos,
  MAX_PHOTOS,
  ImagePickerPhotos,
  TrackCorePhotoPermissionError,
  TrackCorePhotoFormatError,
  contentTypeFor,
  decodeBase64,
  jpegOrPng,
  photoFromResponse,
  photosFromResponse,
  type CaptureClient,
  type CaptureOptions,
  type CaptureSource,
  type CapturedPhoto,
  type PhotoPicker,
  type PickOptions,
  type PickerAsset,
  type PickerLaunch,
  type PickerLaunchOptions,
  type PickerResponse,
  type RecognizeCaptureOptions,
  type RecognizeManyCaptureOptions,
} from "./capture";
