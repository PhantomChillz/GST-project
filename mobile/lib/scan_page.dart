import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'gstin.dart';
import 'live_camera.dart';
import 'ocr.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final _camera = GlobalKey<LiveCameraState>();
  String? _message;
  Set<String> _last = {};
  bool _finished = false;
  bool _capturing = false;
  bool _showLive = true;

  void _finish(String text) {
    if (!mounted || _finished) return;
    _finished = true;
    Navigator.pop(context, (text: text, gstins: findGstins(text)));
  }

  void _read(String text) {
    if (!mounted || _finished) return;
    if (_capturing) {
      if (text.trim().isNotEmpty) {
        _finish(text);
      } else {
        setState(
          () =>
              _message = 'No text read. Try a clearer photo of the full bill.',
        );
      }
      return;
    }
    final found = findGstins(text);
    if (found.isEmpty && findUnverifiedGstins(text).isNotEmpty) {
      setState(
        () => _message =
            'GSTIN detected. Take a photo of the full receipt to review it.',
      );
    }
    if (found.isNotEmpty &&
        found.length == _last.length &&
        found.every(_last.contains)) {
      // Capture the whole receipt at full resolution after stable detection.
      setState(() => _message = 'GSTIN detected. Reading the whole receipt…');
      _capture();
    }
    _last = found.toSet();
  }

  Future<void> _capture() async {
    if (_capturing) return;
    if (_camera.currentState?.canCapture != true) {
      await _pick(ImageSource.camera);
      return;
    }
    setState(() => _capturing = true);
    await _camera.currentState?.capture();
    if (mounted && !_finished) setState(() => _capturing = false);
  }

  Future<void> _pick(ImageSource source) async {
    if (_capturing) return;
    setState(() {
      _capturing = true;
      _message = 'Reading receipt…';
    });
    try {
      // Wait for embedded camera shutdown before asking the OS for its camera.
      await _camera.currentState?.release();
      if (!mounted) return;
      setState(() => _showLive = false);
      await WidgetsBinding.instance.endOfFrame;
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 3200,
      );
      if (file == null || !mounted) return;
      if (await file.length() > 24 * 1024 * 1024) {
        setState(() => _message = 'Choose a photo smaller than 24 MB.');
        return;
      }
      final text = await readPhoto(file);
      if (mounted) _read(text);
    } catch (_) {
      if (mounted)
        setState(
          () => _message = 'Couldn’t open or read the photo. Try the gallery.',
        );
    } finally {
      if (mounted && !_finished)
        setState(() {
          _capturing = false;
          if (_message == 'Reading receipt…')
            _message = 'Take a photo or choose one from your gallery.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan a receipt')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Color(0xff102722)),
                      if (_showLive)
                        LiveCamera(
                          key: _camera,
                          onRead: _read,
                          onError: (message) {
                            if (mounted && !_finished)
                              setState(() => _message = message);
                          },
                        )
                      else
                        const Center(
                          child: Icon(
                            Icons.receipt_long_outlined,
                            color: Colors.white70,
                            size: 72,
                          ),
                        ),
                      if (_capturing)
                        const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  _message ?? 'Fit the whole receipt in the camera.',
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _capturing ? null : _capture,
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(_capturing ? 'Reading receipt…' : 'Take photo'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _capturing ? null : () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose from gallery'),
              ),
              TextButton(
                onPressed: _capturing ? null : () => _pick(ImageSource.camera),
                child: const Text('Use phone camera instead'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
