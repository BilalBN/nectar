package com.crypt4bits.nectar

import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.os.Build
import android.provider.MediaStore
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
                if (call.method == "saveToGallery") {
                    val bytes = call.argument<ByteArray>("bytes")
                    val name = call.argument<String>("name") ?: "bill.jpg"
                    if (bytes == null || Build.VERSION.SDK_INT < 29) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    thread {
                        val ok = try {
                            saveToGallery(bytes, name)
                        } catch (e: Exception) {
                            false
                        }
                        runOnUiThread { result.success(ok) }
                    }
                    return@setMethodCallHandler
                }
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

    // A copy of a bill photo taken in Nectar, in Pictures/Nectar, so the
    // phone's gallery has it too. Android 10 and newer need no permission.
    private fun saveToGallery(bytes: ByteArray, name: String): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        val lower = name.lowercase()
        val mime = when {
            lower.endsWith(".png") -> "image/png"
            lower.endsWith(".heic") || lower.endsWith(".heif") -> "image/heic"
            lower.endsWith(".webp") -> "image/webp"
            else -> "image/jpeg"
        }
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, mime)
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Nectar")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val resolver = contentResolver
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: return false
        resolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return false
        values.clear()
        values.put(MediaStore.Images.Media.IS_PENDING, 0)
        resolver.update(uri, values, null, null)
        return true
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
