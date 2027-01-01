import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import 'ocr_native.dart';

class LiveCamera extends StatefulWidget {
  const LiveCamera({super.key, required this.onRead, required this.onError});

  final ValueChanged<String> onRead;
  final ValueChanged<String> onError;

  @override
  State<LiveCamera> createState() => LiveCameraState();
}

class LiveCameraState extends State<LiveCamera> with WidgetsBindingObserver {
  CameraController? _camera;
  Future<void> _cameraOperation = Future.value();
  bool _reading = false;
  bool _capturing = false;
  bool _liveFailed = false;
  int _generation = 0;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changeCamera(active: true);
  }

  void _changeCamera({required bool active}) {
    final generation = ++_generation;
    _cameraOperation = _cameraOperation
        .then((_) async {
          final previous = _camera;
          _camera = null;
          if (previous != null) {
            if (mounted) setState(() {});
            await previous.dispose();
          }
          if (!active || !mounted || generation != _generation) return;

          final cameras = await availableCameras();
          if (cameras.isEmpty) throw StateError('No camera');
          if (!mounted || generation != _generation) return;
          final back = cameras.where(
            (camera) => camera.lensDirection == CameraLensDirection.back,
          );
          final camera = CameraController(
            back.firstOrNull ?? cameras.first,
            ResolutionPreset.high,
            enableAudio: false,
            imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS
                ? ImageFormatGroup.bgra8888
                : ImageFormatGroup.yuv420,
          );
          _camera = camera;
          _liveFailed = false;
          await camera.initialize();
          if (mounted && generation == _generation) {
            setState(() {});
            try {
              await camera.startImageStream(
                (image) => unawaited(_process(image, camera, generation)),
              );
            } catch (_) {
              _liveFailed = true;
              widget.onError(
                'Live detection unavailable. You can still take a photo.',
              );
            }
          }
        })
        .catchError((Object _) {
          if (mounted && generation == _generation) {
            widget.onError(
              'Camera unavailable. Check permissions, or choose a receipt photo.',
            );
          }
        });
  }

  Future<void> _process(
    CameraImage image,
    CameraController camera,
    int generation,
  ) async {
    final now = DateTime.now();
    if (_reading ||
        _capturing ||
        _liveFailed ||
        now.difference(_lastFrame) < const Duration(milliseconds: 450)) {
      return;
    }
    _lastFrame = now;
    _reading = true;
    try {
      final text = await readCameraFrame(image, camera);
      if (mounted && !_capturing && generation == _generation) {
        widget.onRead(text);
      }
    } catch (error, stack) {
      debugPrint('Primary live OCR failed: $error\n$stack');
      if (mounted && generation == _generation) {
        _liveFailed = true;
        final code = error is PlatformException
            ? error.code
            : error.runtimeType.toString();
        widget.onError('Live detection error ($code). Take a photo instead.');
        if (camera.value.isStreamingImages) {
          try {
            await camera.stopImageStream();
          } catch (_) {}
        }
      }
    } finally {
      _reading = false;
    }
  }

  Future<void> release() async {
    _changeCamera(active: false);
    await _cameraOperation;
  }

  bool get canCapture => _camera?.value.isInitialized ?? false;

  Future<void> capture() async {
    final camera = _camera;
    if (camera == null ||
        !camera.value.isInitialized ||
        camera.value.isTakingPicture) {
      return;
    }
    final generation = _generation;
    _capturing = true;
    try {
      if (camera.value.isStreamingImages) await camera.stopImageStream();
      final photo = await camera.takePicture();
      final text = await readPhoto(photo);
      if (mounted && generation == _generation) {
        widget.onRead(text);
        if (!_liveFailed && generation == _generation) {
          await camera.startImageStream(
            (image) => unawaited(_process(image, camera, generation)),
          );
        }
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        widget.onError('Couldn’t read the photo. Try a clearer image.');
        _changeCamera(active: true);
      }
    } finally {
      _capturing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _changeCamera(active: true);
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _changeCamera(active: false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changeCamera(active: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      return const SizedBox.expand();
    }
    return Center(child: CameraPreview(camera));
  }
}
