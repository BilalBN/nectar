package com.crypt4bits.nectar

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import kotlin.concurrent.thread

// FragmentActivity so the fingerprint prompt (local_auth) can show.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Photos Nectar's own picture library can't read (HEIC): Android
        // (9 and newer) turns them into JPEG for the claims report.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nectar/photo")
            .setMethodCallHandler { call, result ->
                if (call.method != "toJpeg") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val maxSide = call.argument<Int>("maxSide") ?: 0
                val quality = call.argument<Double>("quality") ?: 0.8
                if (bytes == null || Build.VERSION.SDK_INT < 28) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                thread {
                    val out = try {
                        toJpeg(bytes, maxSide, quality)
                    } catch (e: Exception) {
                        null
                    }
                    runOnUiThread { result.success(out) }
                }
            }
    }

    private fun toJpeg(bytes: ByteArray, maxSide: Int, quality: Double): ByteArray? {
        if (Build.VERSION.SDK_INT < 28) return null
        val source = ImageDecoder.createSource(ByteBuffer.wrap(bytes))
        // Turned the right way up by the decoder.
        val bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val w = info.size.width
            val h = info.size.height
            val long = maxOf(w, h)
            if (maxSide in 1 until long) {
                val scale = maxSide.toDouble() / long
                decoder.setTargetSize(
                    maxOf(1, (w * scale).toInt()),
                    maxOf(1, (h * scale).toInt()),
                )
            }
        }
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, (quality * 100).toInt(), out)
        bitmap.recycle()
        return out.toByteArray()
    }
}
