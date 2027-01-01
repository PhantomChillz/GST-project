import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as im;

import 'gstin.dart';
import 'camera_pixels.dart';
import 'ocr_text.dart';
import 'paddle_ocr.dart';

const _ocr = MethodChannel('dev.gstcheck/ocr');

Future<String> _paddle(im.Image image) async {
  try {
    return await PaddleOcr.instance.recognize(image);
  } catch (error) {
    debugPrint('PaddleOCR unavailable: $error');
    return '';
  }
}

String _prefer(String primary, String fallback) {
  if (findGstins(primary).isNotEmpty) return primary;
  if (findGstins(fallback).isNotEmpty) return fallback;
  if (findUnverifiedGstins(primary).isNotEmpty) return primary;
  if (findUnverifiedGstins(fallback).isNotEmpty) return fallback;
  if (isReadableReceiptText(primary)) return primary;
  if (isReadableReceiptText(fallback)) return fallback;
  return primary.isNotEmpty ? primary : fallback;
}

Future<String> readPhoto(XFile file) async {
  Future<String> native(int rotation) async =>
      await _ocr.invokeMethod<String>('photo', {
        'path': file.path,
        'rotation': rotation,
      }) ??
      '';

  String primary = '';
  try {
    final image = im.decodeImage(await file.readAsBytes());
    if (image != null) primary = await _paddle(image);
  } catch (error) {
    debugPrint('PaddleOCR image decoding failed: $error');
  }
  if (findGstins(primary).isNotEmpty && hasCompleteTaxDetails(primary))
    return primary;

  // Vision or ML Kit handles unsupported image formats and difficult crops.
  var best = primary;
  for (final rotation in [0, 90, 270, 180]) {
    try {
      final fallback = await native(rotation);
      best = _prefer(best, fallback);
      if (rotation == 0 && primary.isNotEmpty && fallback.trim().isNotEmpty) {
        // Preserve independent passes for tax extraction and conflict detection.
        if (addsBillDetails(primary, fallback) ||
            addsBillDetails(fallback, primary) && best == fallback) {
          return '$primary\f$fallback';
        }
        if (findGstins(primary).isNotEmpty) return best;
      }
      if (findGstins(best).isNotEmpty) return best;
    } catch (_) {
      if (best.isEmpty && rotation == 180) rethrow;
    }
  }
  return best;
}

Future<String> readCameraFrame(
  CameraImage image,
  CameraController controller,
) async {
  if (image.planes.isEmpty) return '';
  final plane = image.planes.first;
  var rotation = 0;
  if (defaultTargetPlatform == TargetPlatform.android) {
    final deviceRotation = switch (controller.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    final camera = controller.description;
    rotation = camera.lensDirection == CameraLensDirection.front
        ? (camera.sensorOrientation + deviceRotation) % 360
        : (camera.sensorOrientation - deviceRotation + 360) % 360;
  }

  // Read the primary engine directly. No NV21 packing or secondary recognizer
  // is required for a YUV420 camera frame.
  final frame = _decodeFrame(image, plane.bytes, plane.bytesPerRow);
  if (frame == null) {
    throw const FormatException('Unsupported camera frame format');
  }
  return PaddleOcr.instance.recognize(
    rotation == 0 ? frame : im.copyRotate(frame, angle: rotation),
  );
}

im.Image? _decodeFrame(CameraImage image, Uint8List bytes, int rowBytes) {
  if (image.format.group == ImageFormatGroup.bgra8888) {
    return im.Image.fromBytes(
      width: image.width,
      height: image.height,
      bytes: bytes.buffer,
      bytesOffset: bytes.offsetInBytes,
      rowStride: rowBytes,
      order: im.ChannelOrder.bgra,
    );
  }
  if ([
        ImageFormatGroup.nv21,
        ImageFormatGroup.yuv420,
      ].contains(image.format.group) &&
      rowBytes >= image.width &&
      bytes.length >= (image.height - 1) * rowBytes + image.width) {
    return decodeLumaPlane(
      bytes: bytes,
      width: image.width,
      height: image.height,
      rowStride: rowBytes,
      pixelStride: image.planes.first.bytesPerPixel ?? 1,
    );
  }
  return null;
}
