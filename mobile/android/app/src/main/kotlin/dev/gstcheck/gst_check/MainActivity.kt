package dev.gstcheck.gst_check

import android.graphics.BitmapFactory
import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val recognizerDelegate = lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }
    private val recognizer by recognizerDelegate
    private val imageExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.gstcheck/ocr")
            .setMethodCallHandler { call, result ->
                if (call.method != "photo" && call.method != "frame") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                imageExecutor.execute {
                    try {
                        recognizer.process(inputImage(call))
                            .addOnSuccessListener { text -> result.success(text.text) }
                            .addOnFailureListener { _ -> result.error("ocr", "Could not read the image.", null) }
                    } catch (_: LinkageError) {
                        runOnUiThread { result.error("ocr", "Native OCR is unavailable on this device.", null) }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("ocr", "Could not open the image.", null) }
                    }
                }
            }
    }

    private fun inputImage(call: MethodCall): InputImage {
        if (call.method == "photo") {
            val path = requireNotNull(call.argument<String>("path"))
            val rotation = call.argument<Int>("rotation") ?: 0
            if (rotation == 0) return InputImage.fromFilePath(this, Uri.fromFile(File(path)))

            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            val options = BitmapFactory.Options().apply {
                while (maxOf(bounds.outWidth, bounds.outHeight) / inSampleSize > 3200) {
                    inSampleSize *= 2
                }
            }
            return InputImage.fromBitmap(requireNotNull(BitmapFactory.decodeFile(path, options)), rotation)
        }
        return InputImage.fromByteArray(
            requireNotNull(call.argument<ByteArray>("bytes")),
            requireNotNull(call.argument<Int>("width")),
            requireNotNull(call.argument<Int>("height")),
            requireNotNull(call.argument<Int>("rotation")),
            InputImage.IMAGE_FORMAT_NV21,
        )
    }

    override fun onDestroy() {
        imageExecutor.shutdown()
        if (recognizerDelegate.isInitialized()) recognizer.close()
        super.onDestroy()
    }
}
