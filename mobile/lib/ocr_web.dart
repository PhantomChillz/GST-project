import 'dart:js_interop';

import 'package:camera/camera.dart';
import 'package:web/web.dart' as web;

import 'ocr_text.dart';

@JS('gstRecognizePhoto')
external JSPromise<JSString> _recognizePhoto(
  JSUint8Array bytes,
  JSString mime,
  JSFunction isReadable,
);

@JS('gstRecognizeVideo')
external JSPromise<JSString> _recognizeVideo(web.HTMLVideoElement video);

Future<String> readPhoto(XFile file) async => (await _recognizePhoto(
  (await file.readAsBytes()).toJS,
  (file.mimeType ?? 'image/jpeg').toJS,
  ((JSString text) => isReadableReceiptText(text.toDart).toJS).toJS,
).toDart).toDart;

Future<String> readWebFrame(web.HTMLVideoElement video) async =>
    (await _recognizeVideo(video).toDart).toDart;
