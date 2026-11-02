import 'dart:typed_data';

/// Packs a YUV420 frame into NV21, which is the buffer ML Kit accepts on
/// Android when the camera plugin did not already hand one over.
///
/// [yRowStride] is the bytes from one Y row to the next. [uvRowStride] and
/// [uvPixelStride] describe the chroma planes. A pixel stride of 2 means the
/// chroma samples are already interleaved and this still reads one sample per
/// pixel by stepping.
Uint8List yuv420ToNv21({
  required Uint8List y,
  required Uint8List u,
  required Uint8List v,
  required int width,
  required int height,
  required int yRowStride,
  required int uvRowStride,
  required int uvPixelStride,
}) {
  final nv21 = Uint8List(width * height + (width * height) ~/ 2);
  var offset = 0;
  for (var row = 0; row < height; row++) {
    final start = row * yRowStride;
    nv21.setRange(offset, offset + width, y, start);
    offset += width;
  }
  final chromaHeight = height ~/ 2;
  final chromaWidth = width ~/ 2;
  for (var row = 0; row < chromaHeight; row++) {
    for (var col = 0; col < chromaWidth; col++) {
      final index = row * uvRowStride + col * uvPixelStride;
      nv21[offset++] = v[index];
      nv21[offset++] = u[index];
    }
  }
  return nv21;
}
