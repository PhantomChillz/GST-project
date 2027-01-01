import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/camera_pixels.dart';

void main() {
  test(
    'Android primary scanner reads a YUV luminance plane with row padding',
    () {
      final frame = decodeLumaPlane(
        bytes: Uint8List.fromList([20, 40, 60, 99, 99, 80, 100, 120]),
        width: 3,
        height: 2,
        rowStride: 5,
      );
      expect(
        [
          for (var y = 0; y < 2; y++)
            for (var x = 0; x < 3; x++) frame.getPixel(x, y).r,
        ],
        [20, 40, 60, 80, 100, 120],
      );
    },
  );
  test('handles pixel stride without mixing camera samples', () {
    final frame = decodeLumaPlane(
      bytes: Uint8List.fromList([10, 99, 20, 99, 30, 99, 40]),
      width: 2,
      height: 2,
      rowStride: 4,
      pixelStride: 2,
    );
    expect(
      (frame.getPixel(0, 0).r, frame.getPixel(0, 0).g, frame.getPixel(0, 0).b),
      (10, 10, 10),
    );
    expect(
      [
        for (var y = 0; y < 2; y++)
          for (var x = 0; x < 2; x++) frame.getPixel(x, y).r,
      ],
      [10, 20, 30, 40],
    );
  });
  test('rejects incomplete camera buffers before inference', () {
    expect(
      () => decodeLumaPlane(
        bytes: Uint8List(2),
        width: 3,
        height: 3,
        rowStride: 3,
      ),
      throwsFormatException,
    );
  });
}
