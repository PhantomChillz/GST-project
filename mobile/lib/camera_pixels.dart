import 'dart:typed_data';

import 'package:image/image.dart' as im;

/// Builds the grayscale image from the Android camera's Y plane. Pixel data
/// can be padded at the end of each row; chroma planes are not needed for OCR.
im.Image decodeLumaPlane({
  required Uint8List bytes,
  required int width,
  required int height,
  required int rowStride,
  int pixelStride = 1,
}) {
  if (width <= 0 ||
      height <= 0 ||
      pixelStride <= 0 ||
      rowStride < (width - 1) * pixelStride + 1 ||
      bytes.length < (height - 1) * rowStride + (width - 1) * pixelStride + 1) {
    throw const FormatException('Invalid camera luminance plane');
  }
  final pixels = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    if (pixelStride == 1) {
      pixels.setRange(y * width, (y + 1) * width, bytes, y * rowStride);
    } else {
      for (var x = 0; x < width; x++) {
        pixels[y * width + x] = bytes[y * rowStride + x * pixelStride];
      }
    }
  }
  return im.Image.fromBytes(
    width: width,
    height: height,
    bytes: pixels.buffer,
    numChannels: 1,
  ).convert(numChannels: 3);
}
