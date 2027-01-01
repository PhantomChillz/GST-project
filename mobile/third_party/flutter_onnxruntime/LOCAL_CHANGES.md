# Local Android startup patch

Upstream source: flutter_onnxruntime 1.10.0, published under its included MIT license.

Android now initializes the ONNX environment on first inference-related method call. Java linkage or initialization failures return a Flutter platform error so the existing alternate OCR path can run. Cleanup only closes an initialized environment. The original model weights and other platforms' plugin code are retained.
