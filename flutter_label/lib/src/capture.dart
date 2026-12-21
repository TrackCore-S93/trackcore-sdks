import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:trackcore/trackcore.dart';

/// Where the photo comes from.
enum TrackCoreLabelSource {
  /// The device camera.
  camera,

  /// A photo the user already has.
  gallery,
}

/// One photo ready to send.
final class TrackCoreLabelPhoto {
  /// Creates a photo from bytes the caller already holds.
  const TrackCoreLabelPhoto({
    required this.bytes,
    required this.filename,
    required this.contentType,
  });

  /// The file bytes.
  final Uint8List bytes;

  /// The file name sent with the upload.
  final String filename;

  /// `image/jpeg`, `image/png`, `image/webp` or `image/heic`.
  final String contentType;
}

/// A denied or restricted camera or photo permission.
///
/// [code] is the picker's code, for example `camera_access_denied`. It is
/// not a TrackCore HTTP error code.
final class TrackCoreLabelPermissionException implements Exception {
  /// Creates the exception from the picker's code and message.
  const TrackCoreLabelPermissionException(this.code, this.message);

  /// The picker's code.
  final String code;

  /// The picker's message. May be empty.
  final String message;

  @override
  String toString() => 'TrackCoreLabelPermissionException($code): $message';
}

/// Something that can produce one label photo.
abstract interface class TrackCoreLabelPhotos {
  /// Opens [source] and returns the photo, or null if the user cancels.
  ///
  /// [maxWidth] and [imageQuality] resize and compress the photo. A quality
  /// value also makes the picker write JPEG.
  Future<TrackCoreLabelPhoto?> pick(
    TrackCoreLabelSource source, {
    int maxWidth = 2000,
    int imageQuality = 90,
  });
}

/// Something that can produce several photos from the gallery.
///
/// A separate interface from [TrackCoreLabelPhotos], so a picker written
/// for one photo keeps compiling.
abstract interface class TrackCoreGalleryPhotos {
  /// Opens the gallery for up to [limit] photos and returns them in the
  /// order the user chose, or null if the user cancels.
  Future<List<TrackCoreLabelPhoto>?> pickMany({
    required int limit,
    int maxWidth = 2000,
    int imageQuality = 90,
  });
}

/// The default picker: camera or gallery, via `image_picker`.
final class ImagePickerLabelPhotos implements TrackCoreLabelPhotos, TrackCoreGalleryPhotos {
  /// Creates a picker. [picker] is injectable in tests.
  ImagePickerLabelPhotos({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<TrackCoreLabelPhoto?> pick(
    TrackCoreLabelSource source, {
    int maxWidth = 2000,
    int imageQuality = 90,
  }) async {
    try {
      final file = await _picker.pickImage(
        source: source == TrackCoreLabelSource.camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: maxWidth.toDouble(),
        imageQuality: imageQuality,
      );
      if (file == null) return null;
      final name = file.name.trim().isEmpty ? 'label.jpg' : file.name.trim();
      return TrackCoreLabelPhoto(
        bytes: await file.readAsBytes(),
        filename: name,
        contentType: trackCoreLabelContentType(mimeType: file.mimeType, filename: name),
      );
    } on PlatformException catch (error) {
      throw TrackCoreLabelPermissionException(error.code, error.message ?? '');
    }
  }

  @override
  Future<List<TrackCoreLabelPhoto>?> pickMany({
    required int limit,
    int maxWidth = 2000,
    int imageQuality = 90,
  }) async {
    // `image_picker` refuses a several-photo pick limited to one.
    if (limit < 2) {
      final one = await pick(TrackCoreLabelSource.gallery, maxWidth: maxWidth, imageQuality: imageQuality);
      return one == null ? null : [one];
    }
    try {
      final files = await _picker.pickMultiImage(
        maxWidth: maxWidth.toDouble(),
        imageQuality: imageQuality,
        limit: limit,
      );
      if (files.isEmpty) return null;
      final photos = <TrackCoreLabelPhoto>[];
      for (final file in files) {
        final name = file.name.trim().isEmpty ? 'photo.jpg' : file.name.trim();
        photos.add(TrackCoreLabelPhoto(
          bytes: await file.readAsBytes(),
          filename: name,
          contentType: trackCoreLabelContentType(mimeType: file.mimeType, filename: name),
        ));
      }
      return photos;
    } on PlatformException catch (error) {
      throw TrackCoreLabelPermissionException(error.code, error.message ?? '');
    }
  }
}

/// The content type sent for a picked file.
///
/// A declared image type is kept. Anything else is chosen from the file
/// name, and a name with no known extension is sent as JPEG.
String trackCoreLabelContentType({String? mimeType, required String filename}) {
  switch (mimeType?.toLowerCase()) {
    case 'image/jpeg':
    case 'image/png':
    case 'image/webp':
    case 'image/heic':
      return mimeType!.toLowerCase();
    case 'image/heif':
      return 'image/heic';
  }
  final lower = filename.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.heic') || lower.endsWith('.heif')) return 'image/heic';
  return 'image/jpeg';
}

/// Picks a photo and sends it.
///
/// Returns null when the user cancels. The returned map is the scanner's
/// extraction.
Future<Map<String, Object?>?> captureLabel({
  required TrackCoreClient client,
  required TrackCoreLabelSource source,
  TrackCoreLabelPhotos? photos,
}) async {
  final photo = await (photos ?? ImagePickerLabelPhotos()).pick(source);
  if (photo == null) return null;
  return client.label.extract(
    photo.bytes,
    filename: photo.filename,
    contentType: photo.contentType,
  );
}

/// Picks a meal photo and sends it to Food Scan.
///
/// The photo is kept near 512 pixels on the long side, which is all
/// recognition needs. Returns null when the user cancels. A photo that is
/// not JPEG or PNG is refused before a request is sent.
///
/// [description] is the user's own note about the photo, such as "turkey
/// burger, about 150 g of fries". It is optional and a hint only: it is
/// used where it fits what the photo shows. Only the first 500 characters
/// are used.
Future<Map<String, Object?>?> captureFood({
  required TrackCoreClient client,
  required TrackCoreLabelSource source,
  TrackCoreLabelPhotos? photos,
  String? region,
  String? language,
  String? description,
}) async {
  final photo = await (photos ?? ImagePickerLabelPhotos()).pick(
    source,
    maxWidth: 512,
    imageQuality: 85,
  );
  if (photo == null) return null;
  final typed = _jpegOrPng(photo, 'food.jpg');
  return client.image.food(
    typed.bytes,
    filename: typed.filename,
    contentType: typed.contentType,
    region: region,
    language: language,
    description: description,
  );
}

/// Picks a fridge photo and sends it to FridgeAI.
///
/// Same capture as [captureFood], [description] included. The route is
/// `POST /v1/image/fridge`.
Future<Map<String, Object?>?> captureFridge({
  required TrackCoreClient client,
  required TrackCoreLabelSource source,
  TrackCoreLabelPhotos? photos,
  String? region,
  String? language,
  String? description,
}) async {
  final photo = await (photos ?? ImagePickerLabelPhotos()).pick(
    source,
    maxWidth: 512,
    imageQuality: 85,
  );
  if (photo == null) return null;
  final typed = _jpegOrPng(photo, 'fridge.jpg');
  return client.image.fridge(
    typed.bytes,
    filename: typed.filename,
    contentType: typed.contentType,
    region: region,
    language: language,
    description: description,
  );
}

/// Lets the user choose several meal photos from the gallery and scans them
/// as one meal.
///
/// Returns the core client's `image.foodPhotos` result, or null when the
/// user cancels. Each photo is its own metered scan. [limit] is how many
/// photos the user may choose, 1 to 10. [description] is the user's note
/// about the whole meal, and goes with every photo.
///
/// The gallery is the only source: a camera takes one photo at a time, so
/// an app that shoots several collects them itself and calls
/// `client.image.foodPhotos`. A photo that is not JPEG or PNG refuses the
/// whole selection before a request is sent.
Future<PhotosRecognition?> captureFoodPhotos({
  required TrackCoreClient client,
  TrackCoreGalleryPhotos? photos,
  int limit = TrackCoreImageApi.maxPhotosPerCall,
  String? region,
  String? language,
  String? description,
}) async {
  final picked = await _pickMany(photos, limit);
  if (picked == null) return null;
  return client.image.foodPhotos(picked, region: region, language: language, description: description);
}

/// Several fridge photos from the gallery, scanned as one fridge.
///
/// Same behaviour as [captureFoodPhotos]. The route is
/// `POST /v1/image/fridge`.
Future<PhotosRecognition?> captureFridgePhotos({
  required TrackCoreClient client,
  TrackCoreGalleryPhotos? photos,
  int limit = TrackCoreImageApi.maxPhotosPerCall,
  String? region,
  String? language,
  String? description,
}) async {
  final picked = await _pickMany(photos, limit);
  if (picked == null) return null;
  return client.image.fridgePhotos(picked, region: region, language: language, description: description);
}

Future<List<Uint8List>?> _pickMany(TrackCoreGalleryPhotos? photos, int limit) async {
  if (limit < 1 || limit > TrackCoreImageApi.maxPhotosPerCall) {
    throw const TrackCoreValidationException(
      'limit must be from 1 to ${TrackCoreImageApi.maxPhotosPerCall}.',
      code: TrackCoreErrorCode.invalidRequest,
      field: 'limit',
    );
  }
  final picked = await (photos ?? ImagePickerLabelPhotos()).pickMany(
    limit: limit,
    maxWidth: 512,
    imageQuality: 85,
  );
  if (picked == null || picked.isEmpty) return null;
  // Some galleries ignore the limit. Nothing past it is sent.
  return [for (final photo in picked.take(limit)) _jpegOrPng(photo, 'photo.jpg').bytes];
}

TrackCoreLabelPhoto _jpegOrPng(TrackCoreLabelPhoto photo, String fallbackName) {
  final bytes = photo.bytes;
  final jpeg = bytes.length >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff;
  final png = bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4e &&
      bytes[3] == 0x47;
  if (jpeg) {
    return TrackCoreLabelPhoto(bytes: bytes, filename: fallbackName, contentType: 'image/jpeg');
  }
  if (png) {
    return TrackCoreLabelPhoto(
      bytes: bytes,
      filename: fallbackName.replaceAll('.jpg', '.png'),
      contentType: 'image/png',
    );
  }
  throw const TrackCoreValidationException(
    'Only image/jpeg and image/png are accepted.',
    code: TrackCoreErrorCode.unsupportedImageFormat,
    field: 'image',
  );
}
