import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'ocr_web.dart';

class LiveCamera extends StatefulWidget {
  const LiveCamera({super.key, required this.onRead, required this.onError});

  final ValueChanged<String> onRead;
  final ValueChanged<String> onError;

  @override
  State<LiveCamera> createState() => LiveCameraState();
}

class LiveCameraState extends State<LiveCamera> {
  web.HTMLVideoElement? _video;
  web.MediaStream? _stream;
  Timer? _timer;
  bool _reading = false;

  Future<void> _start(Object element) async {
    final video = element as web.HTMLVideoElement;
    _video = video;
    video
      ..muted = true
      ..autoplay = true
      ..setAttribute('playsinline', '')
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.objectFit = 'contain';

    try {
      final stream = await web.window.navigator.mediaDevices
          .getUserMedia(
            web.MediaStreamConstraints(
              video: web.MediaTrackConstraints(facingMode: 'environment'.toJS),
            ),
          )
          .toDart;
      if (!mounted) {
        _stop(stream);
        return;
      }
      _stream = stream;
      video.srcObject = stream;
      _timer = Timer.periodic(
        const Duration(milliseconds: 800),
        (_) => unawaited(_read()),
      );
    } catch (_) {
      if (mounted) {
        widget.onError(
          'Camera unavailable. Check permissions, or choose a receipt photo.',
        );
      }
    }
  }

  Future<void> _read() async {
    final video = _video;
    if (_reading || video == null || video.videoWidth == 0) return;
    _reading = true;
    try {
      final text = await readWebFrame(video);
      if (mounted) widget.onRead(text);
    } catch (_) {
      _timer?.cancel();
      if (mounted) {
        widget.onError(
          'Live scanning is unavailable. Choose a receipt photo instead.',
        );
      }
    } finally {
      _reading = false;
    }
  }

  Future<void> release() async {
    _timer?.cancel();
    final stream = _stream;
    if (stream != null) _stop(stream);
    _stream = null;
    _video?.srcObject = null;
  }

  bool get canCapture => (_video?.videoWidth ?? 0) > 0;

  Future<void> capture() => _read();

  void _stop(web.MediaStream stream) {
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    final stream = _stream;
    if (stream != null) _stop(stream);
    _video?.srcObject = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'video',
    onElementCreated: (element) => unawaited(_start(element)),
  );
}
