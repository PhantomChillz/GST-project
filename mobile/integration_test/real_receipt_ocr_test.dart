import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/gstin.dart';
import 'package:gst_check/ocr.dart';
import 'package:gst_check/paddle_ocr.dart';
import 'package:image/image.dart' as im;
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const fixtureDirectory = String.fromEnvironment('OCR_REAL_FIXTURES');
  testWidgets('reads independently labelled public invoice photos', (_) async {
    final rows = jsonDecode(
      await File('$fixtureDirectory/manifest.json').readAsString(),
    ) as List;
    var paddleHits = 0;
    var pipelineHits = 0;
    for (final row in rows) {
      final photo = File('$fixtureDirectory/${row['image']}');
      final image = im.decodeImage(await photo.readAsBytes())!;
      final stopwatch = Stopwatch()..start();
      final primary = findGstins(await PaddleOcr.instance.recognize(image));
      final elapsed = stopwatch.elapsedMilliseconds;
      final full = findGstins(await readPhoto(XFile(photo.path)));
      final expected = row['expected'] as String;
      if (primary.contains(expected)) paddleHits++;
      if (full.contains(expected)) pipelineHits++;
      // The fixture IDs and expected labels are published in the benchmark manifest.
      debugPrint(
        '${row['id']}: Paddle ${primary.contains(expected)}, pipeline ${full.contains(expected)}, ${elapsed}ms',
      );
    }
    debugPrint(
      'Paddle $paddleHits/${rows.length}; complete OCR $pipelineHits/${rows.length}',
    );
    expect(pipelineHits, rows.length);
  }, skip: fixtureDirectory.isEmpty);
}
