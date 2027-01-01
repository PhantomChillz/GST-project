import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/gstin.dart';
import 'package:gst_check/ocr.dart';
import 'package:gst_check/paddle_ocr.dart';
import 'package:image/image.dart' as im;
import 'package:integration_test/integration_test.dart';

const seller = '36AAECT0606Q1Z3';
const buyer = '36AAACA1234A2ZK';

Future<XFile> receiptImage(
  Directory directory,
  String name,
  List<String> lines, {
  int degrees = 0,
  bool faded = false,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  const width = 1000;
  const height = 560;
  final sideways = degrees == 90 || degrees == 270;
  final outputWidth = sideways ? height : width;
  final outputHeight = sideways ? width : height;
  canvas.drawColor(const ui.Color(0xfff7f5ee), ui.BlendMode.src);
  canvas.translate(outputWidth / 2, outputHeight / 2);
  canvas.rotate(degrees * math.pi / 180);
  canvas.translate(-width / 2, -height / 2);
  for (final (index, line) in lines.indexed) {
    final text =
        (ui.ParagraphBuilder(
                ui.ParagraphStyle(
                  fontSize: 51,
                  fontFamily: Platform.isIOS ? 'Helvetica' : 'sans-serif',
                ),
              )
              ..pushStyle(
                ui.TextStyle(
                  color: faded
                      ? const ui.Color(0xff9b978a)
                      : const ui.Color(0xff272520),
                  fontWeight: ui.FontWeight.w600,
                ),
              )
              ..addText(line))
            .build()
          ..layout(const ui.ParagraphConstraints(width: 870));
    canvas.drawParagraph(text, ui.Offset(65, 90.0 + index * 112));
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(outputWidth, outputHeight);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  final file = File('${directory.path}/$name.png');
  await file.writeAsBytes(png!.buffer.asUint8List());
  return XFile(file.path);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'native receipt OCR handles clean, faded, rotated, multiple and invalid IDs',
    (_) async {
      final directory = await Directory.systemTemp.createTemp('gst_ocr_');
      addTearDown(() => directory.delete(recursive: true));
      const cases = [
        (
          name: 'clean',
          lines: ['Test receipt', 'GSTIN: $seller'],
          degrees: 0,
          faded: false,
          expected: [seller],
        ),
        (
          name: 'faded',
          lines: ['Test receipt', 'GSTIN: $seller'],
          degrees: 0,
          faded: true,
          expected: [seller],
        ),
        (
          name: 'rotated',
          lines: ['Test receipt', 'GSTIN: $seller'],
          degrees: 90,
          faded: false,
          expected: [seller],
        ),
        (
          name: 'multiple',
          lines: ['Seller GSTIN: $seller', 'Buyer GSTIN: $buyer'],
          degrees: 0,
          faded: false,
          expected: [seller, buyer],
        ),
        (
          name: 'invalid-checksum',
          lines: ['Test receipt', 'GSTIN: 36AAECT0606Q1Z0'],
          degrees: 0,
          faded: false,
          expected: <String>[],
        ),
      ];
      for (final test in cases) {
        final photo = await receiptImage(
          directory,
          test.name,
          test.lines,
          degrees: test.degrees,
          faded: test.faded,
        );
        if (test.degrees == 0) {
          final image = im.decodeImage(await photo.readAsBytes())!;
          final paddleText = await PaddleOcr.instance.recognize(image);
          expect(
            findGstins(paddleText),
            unorderedEquals(test.expected),
            reason: 'PaddleOCR ${test.name}: $paddleText',
          );
        }
        final recognized = findGstins(await readPhoto(photo));
        expect(recognized, unorderedEquals(test.expected), reason: test.name);
      }
    },
  );
}
