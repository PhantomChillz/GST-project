import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as im;

/// PP-OCRv6 small, using the same model weights as the desktop comparison.
/// The mobile detector uses connected components and rotated rectangular crops.
class PaddleOcr {
  PaddleOcr._();
  static final instance = PaddleOcr._();

  Future<_Models>? _loading;
  Future<void> _queue = Future.value();

  Future<String> recognize(im.Image image) {
    final result = _queue.then((_) async {
      final loading = _loading ??= _Models.load();
      final _Models models;
      try {
        models = await loading;
      } catch (_) {
        if (identical(_loading, loading)) _loading = null;
        rethrow;
      }
      return models.recognize(image);
    });
    _queue = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}

class _Models {
  _Models(this.det, this.cls, this.rec, this.characters);
  final OrtSession det, cls, rec;
  final List<String> characters;

  static Future<_Models> load() async {
    final runtime = OnnxRuntime();
    final options = OrtSessionOptions(
      intraOpNumThreads: 2,
      interOpNumThreads: 1,
    );
    final sessions = <OrtSession>[];
    try {
      for (final name in ['det', 'cls', 'rec']) {
        sessions.add(
          await runtime.createSessionFromAsset(
            'assets/ocr/$name.onnx',
            options: options,
          ),
        );
      }
      final characters = (jsonDecode(
        await rootBundle.loadString('assets/ocr/characters.json'),
      ) as List).cast<String>();
      return _Models(sessions[0], sessions[1], sessions[2], characters);
    } catch (_) {
      for (final session in sessions) {
        await session.close();
      }
      rethrow;
    }
  }

  Future<String> recognize(im.Image original) async {
    final oriented = im.bakeOrientation(original);
    final source = oriented.numChannels == 3 && !oriented.hasPalette
        ? oriented
        : oriented.convert(numChannels: 3);
    // Bound memory on phone cameras while retaining small receipt print.
    final scale = math.min(
      2000 / math.max(source.width, source.height),
      math.max(1.0, 736 / math.min(source.width, source.height)),
    );
    final width = math.max(32, (source.width * scale / 32).round() * 32);
    final height = math.max(32, (source.height * scale / 32).round() * 32);
    final resized = im.copyResize(
      source,
      width: width,
      height: height,
      interpolation: im.Interpolation.linear,
    );
    final detection = await _run(det, _tensor(resized, width, height), [
      1,
      3,
      height,
      width,
    ]);
    final map = detection.single;
    final boxes = _textBoxes(
      map.values,
      map.shape.last,
      map.shape[map.shape.length - 2],
    );
    if (boxes.isEmpty) return '';
    final lines = <String>[];
    for (var start = 0; start < boxes.length; start += 6) {
      // Crop only the current batch so dense invoices do not retain hundreds
      // of full-resolution crops at once.
      final batch = boxes
          .sublist(start, math.min(start + 6, boxes.length))
          .map((box) => box.crop(source, width, height))
          .toList();
      final clsInput = Float32List(batch.length * 3 * 48 * 192);
      for (var i = 0; i < batch.length; i++) {
        final crop = batch[i];
        final middleWidth = math.min(crop.width, crop.height * 4);
        final middle = im.copyCrop(
          crop,
          x: (crop.width - middleWidth) ~/ 2,
          y: 0,
          width: middleWidth,
          height: crop.height,
        );
        clsInput.setAll(i * 3 * 48 * 192, _lineTensor(middle, 192));
      }
      final orientation = (await _run(cls, clsInput, [
        batch.length,
        3,
        48,
        192,
      ])).single.values;
      for (var i = 0; i < batch.length; i++) {
        if (orientation[i * 2 + 1] > 0.9) {
          batch[i] = im.copyRotate(batch[i], angle: 180);
        }
      }
      final recWidth = batch.fold(
        320,
        (width, crop) => math.max(
          width,
          math.min(1920, (48 * crop.width / crop.height).ceil()),
        ),
      );
      final input = Float32List(batch.length * 3 * 48 * recWidth);
      for (var i = 0; i < batch.length; i++) {
        input.setAll(i * 3 * 48 * recWidth, _lineTensor(batch[i], recWidth));
      }
      final outputs = await _run(rec, input, [batch.length, 3, 48, recWidth]);
      final indices = outputs.firstWhere(
        (output) => output.name == 'ctc_indices',
      );
      final scores = outputs.firstWhere(
        (output) => output.name == 'ctc_scores',
      );
      final steps = indices.shape.last;
      for (var row = 0; row < batch.length; row++) {
        final text = StringBuffer();
        int last = 0, count = 0;
        double confidence = 0;
        for (var step = 0; step < steps; step++) {
          final offset = row * steps + step;
          final index = indices.values[offset].toInt();
          if (index != 0 && index != last && index < characters.length) {
            text.write(characters[index]);
            confidence += scores.values[offset];
            count++;
          }
          last = index;
        }
        lines.add(
          count > 0 && confidence / count >= 0.5 ? text.toString() : '',
        );
      }
    }
    // Keep neighboring tax columns on the same line for the bill parser.
    final result = <String>[];
    int? previousRow;
    for (var i = 0; i < boxes.length; i++) {
      if (lines[i].trim().isEmpty) continue;
      final box = boxes[i];
      if (previousRow == box.row) {
        result[result.length - 1] += '  ${lines[i]}';
      } else {
        result.add(lines[i]);
      }
      previousRow = box.row;
    }
    return result.join('\n');
  }
}

class _Output {
  _Output(this.name, this.shape, this.values);
  final String name;
  final List<int> shape;
  final List<num> values;
}

Future<List<_Output>> _run(
  OrtSession session,
  Float32List data,
  List<int> shape,
) async {
  final input = await OrtValue.fromList(data, shape);
  Map<String, OrtValue> outputs = {};
  try {
    outputs = await session.run({session.inputNames.single: input});
    return [
      for (final entry in outputs.entries)
        _Output(
          entry.key,
          entry.value.shape,
          (await entry.value.asFlattenedList()).cast<num>(),
        ),
    ];
  } finally {
    for (final output in outputs.values) {
      await output.dispose();
    }
    await input.dispose();
  }
}

Float32List _tensor(im.Image image, int width, int height, {int? paddedWidth}) {
  final stride = paddedWidth ?? width;
  final area = stride * height;
  final values = Float32List(3 * area);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pixel = image.getPixel(x, y);
      final offset = y * stride + x;
      values[offset] = pixel.b / 127.5 - 1;
      values[offset + area] = pixel.g / 127.5 - 1;
      values[offset + 2 * area] = pixel.r / 127.5 - 1;
    }
  }
  return values;
}

Float32List _lineTensor(im.Image image, int width) {
  final resizedWidth = math.min(
    width,
    (48 * image.width / image.height).ceil(),
  );
  final resized = im.copyResize(
    image,
    width: resizedWidth,
    height: 48,
    interpolation: im.Interpolation.linear,
  );
  return _tensor(resized, resizedWidth, 48, paddedWidth: width);
}

class _TextBox {
  _TextBox(this.x, this.y, this.width, this.height, this.angle);
  final double x, y, width, height, angle;
  int row = -1;

  im.Image crop(im.Image source, int detectionWidth, int detectionHeight) {
    final sx = source.width / detectionWidth,
        sy = source.height / detectionHeight;
    final cos = math.cos(angle), sin = math.sin(angle);
    final w = math.max(1, (width * sx).round()),
        h = math.max(1, (height * sy).round());
    final result = im.Image(width: w, height: h);
    for (var row = 0; row < h; row++) {
      for (var col = 0; col < w; col++) {
        final u = (col / w - 0.5) * width, v = (row / h - 0.5) * height;
        final px = ((x + u * cos - v * sin) * sx).clamp(
          0.0,
          source.width - 1.0,
        );
        final py = ((y + u * sin + v * cos) * sy).clamp(
          0.0,
          source.height - 1.0,
        );
        result.setPixel(col, row, source.getPixelInterpolate(px, py));
      }
    }
    return h > w * 1.5 ? im.copyRotate(result, angle: -90) : result;
  }
}

List<_TextBox> _textBoxes(List<num> probabilities, int width, int height) {
  final mask = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = y * width + x;
      if (probabilities[i] <= 0.3) continue;
      mask[i] = 1;
      if (x + 1 < width) mask[i + 1] = 1;
      if (y + 1 < height) {
        mask[i + width] = 1;
        if (x + 1 < width) mask[i + width + 1] = 1;
      }
    }
  }
  final boxes = <_TextBox>[];
  final queue = Int32List(mask.length);
  for (var i = 0; i < mask.length; i++) {
    if (mask[i] == 0) continue;
    var end = 1;
    queue[0] = i;
    mask[i] = 0;
    double sumX = 0, sumY = 0, xx = 0, yy = 0, xy = 0, confidence = 0;
    for (var head = 0; head < end; head++) {
      final current = queue[head], x = current % width, y = current ~/ width;
      sumX += x;
      sumY += y;
      xx += x * x;
      yy += y * y;
      xy += x * y;
      confidence += probabilities[current];
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final nx = x + dx, ny = y + dy;
          if (nx < 0 || nx >= width || ny < 0 || ny >= height) continue;
          final next = ny * width + nx;
          if (mask[next] == 0) continue;
          mask[next] = 0;
          queue[end++] = next;
        }
      }
    }
    if (end < 9 || confidence / end < 0.4) continue;
    final cx = sumX / end, cy = sumY / end;
    final angle =
        0.5 *
        math.atan2(
          2 * (xy / end - cx * cy),
          xx / end - cx * cx - yy / end + cy * cy,
        );
    final cos = math.cos(angle), sin = math.sin(angle);
    double minU = double.infinity,
        minV = double.infinity,
        maxU = -double.infinity,
        maxV = -double.infinity;
    for (var j = 0; j < end; j++) {
      final x = queue[j] % width - cx, y = queue[j] ~/ width - cy;
      final u = x * cos + y * sin, v = -x * sin + y * cos;
      minU = math.min(minU, u);
      maxU = math.max(maxU, u);
      minV = math.min(minV, v);
      maxV = math.max(maxV, v);
    }
    final w = maxU - minU + 1, h = maxV - minV + 1;
    if (math.min(w, h) < 3) continue;
    final padding = w * h * 1.6 / (2 * (w + h));
    final u = (minU + maxU) / 2, v = (minV + maxV) / 2;
    boxes.add(
      _TextBox(
        cx + u * cos - v * sin,
        cy + u * sin + v * cos,
        w + 2 * padding,
        h + 2 * padding,
        angle,
      ),
    );
  }
  // Use long text regions to measure the page's skew. Comparing raw y
  // coordinates merges cells from adjacent rows when an invoice is tilted.
  final slopes =
      boxes
          .where((box) => box.width > box.height * 5 && box.angle.abs() < 0.25)
          .map((box) => box.angle)
          .toList()
        ..sort();
  final skew = slopes.isEmpty ? 0.0 : slopes[slopes.length ~/ 2];
  final cos = math.cos(skew), sin = math.sin(skew);
  double rowY(_TextBox box) => box.y * cos - box.x * sin;
  double rowX(_TextBox box) => box.x * cos + box.y * sin;
  boxes.sort((a, b) => rowY(a).compareTo(rowY(b)));
  var rowIndex = 0;
  for (var i = 0; i < boxes.length;) {
    var end = i + 1;
    while (end < boxes.length &&
        rowY(boxes[end]) - rowY(boxes[i]) <
            math.min(boxes[i].height, boxes[end].height) * 0.65) {
      end++;
    }
    final row = boxes.sublist(i, end)
      ..sort((a, b) => rowX(a).compareTo(rowX(b)));
    for (final box in row) {
      box.row = rowIndex;
    }
    boxes.setRange(i, end, row);
    rowIndex++;
    i = end;
  }
  // Match the desktop detector candidate budget; never cut off the bottom of a dense invoice after 300 cells.
  return boxes.take(1000).toList();
}
