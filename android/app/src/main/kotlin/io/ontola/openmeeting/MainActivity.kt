package io.ontola.openmeeting

import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.ontola.openmeeting/ocr")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "available" -> result.success(true)
                    "recognize" -> recognize(call.arguments as ByteArray, result)
                    else -> result.notImplemented()
                }
            }
    }

    /** The text in a picture (see lib/data/ocr.dart), read on this device. */
    private fun recognize(picture: ByteArray, result: MethodChannel.Result) {
        thread {
            val bitmap = BitmapFactory.decodeByteArray(picture, 0, picture.size)
            Handler(Looper.getMainLooper()).post {
                if (bitmap == null) {
                    result.error("ocr", "Not a picture", null)
                    return@post
                }
                val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                recognizer.process(InputImage.fromBitmap(bitmap, 0))
                    .addOnSuccessListener { result.success(it.text) }
                    .addOnFailureListener { result.error("ocr", it.message, null) }
                    .addOnCompleteListener { recognizer.close() }
            }
        }
    }
}
