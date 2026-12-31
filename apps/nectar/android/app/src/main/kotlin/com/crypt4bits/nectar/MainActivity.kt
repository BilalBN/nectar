package com.crypt4bits.nectar

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.os.Build
import android.provider.MediaStore
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import kotlin.concurrent.thread

// FragmentActivity so the fingerprint prompt (local_auth) can show.
class MainActivity : FlutterFragmentActivity() {
    private var shareChannel: MethodChannel? = null

    // What was shared to open Nectar, until the app asks for it.
    private var waitingShare: Map<String, Any?>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Not again when the activity is rebuilt (rotation, dark mode).
        if (savedInstanceState == null) waitingShare = readShare(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val shared = readShare(intent) ?: return
        shareChannel?.invokeMethod("shared", shared)
    }

    // Files shared from another app come as content:// links that only work
    // for a while, so each is copied into Nectar's cache straight away.
    private fun readShare(intent: Intent?): Map<String, Any?>? {
        if (intent == null) return null
        val action = intent.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return null
        val uris = mutableListOf<Uri>()
        @Suppress("DEPRECATION")
        if (action == Intent.ACTION_SEND) {
            (intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let { uris.add(it) }
        } else {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
        }
        val dir = File(cacheDir, "shared").apply { mkdirs() }
        val files = mutableListOf<Map<String, String>>()
        for ((i, uri) in uris.withIndex()) {
            try {
                var name = displayName(uri) ?: "shared-$i"
                if (!name.contains('.')) {
                    val type = contentResolver.getType(uri) ?: ""
                    name += when {
                        type == "application/pdf" -> ".pdf"
                        type == "image/png" -> ".png"
                        type.startsWith("image/") -> ".jpg"
                        else -> ""
                    }
                }
                val out = File(dir, "${System.currentTimeMillis()}-$i-${name.replace('/', '_')}")
                contentResolver.openInputStream(uri)?.use { input ->
                    out.outputStream().use { input.copyTo(it) }
                } ?: continue
                files.add(mapOf("path" to out.path, "name" to name))
            } catch (e: Exception) {
                // An app that shared something Nectar can't read: skip it.
            }
        }
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        if (files.isEmpty() && text.isNullOrBlank()) return null
        // Handled: a later rebuild of the activity shouldn't share it again.
        intent.action = Intent.ACTION_MAIN
        return mapOf("files" to files, "text" to text)
    }

    private fun displayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c ->
                if (c.moveToFirst()) {
                    val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (i >= 0) return c.getString(i)
                }
            }
        return uri.lastPathSegment?.substringAfterLast('/')
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nectar/share")
            .apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "take") {
                        result.success(waitingShare)
                        waitingShare = null
                    } else {
                        result.notImplemented()
                    }
                }
            }
        // Photos Nectar's own picture library can't read (HEIC): Android
        // (9 and newer) turns them into JPEG for the claims report.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nectar/photo")
            .setMethodCallHandler { call, result ->
                if (call.method == "readText") {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    readText(bytes, result)
                    return@setMethodCallHandler
                }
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

    // The words on a bill photo, read on the phone by Google's text
    // recognition (part of Play services: nothing is uploaded). Each line is
    // [text, left, top, right, bottom], 0 to 1 from the top left.
    private fun readText(bytes: ByteArray, result: MethodChannel.Result) {
        thread {
            val bitmap = try {
                decodeUpright(bytes, 3000)
            } catch (e: Exception) {
                null
            }
            if (bitmap == null) {
                runOnUiThread { result.success(null) }
                return@thread
            }
            val w = bitmap.width.toDouble()
            val h = bitmap.height.toDouble()
            TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                .process(InputImage.fromBitmap(bitmap, 0))
                .addOnSuccessListener { text ->
                    val out = mutableListOf<List<Any>>()
                    for (block in text.textBlocks) {
                        for (line in block.lines) {
                            val b = line.boundingBox ?: continue
                            out.add(listOf(line.text, b.left / w, b.top / h, b.right / w, b.bottom / h))
                        }
                    }
                    result.success(out)
                }
                .addOnFailureListener { result.success(null) }
        }
    }

    private fun decodeUpright(bytes: ByteArray, maxSide: Int): Bitmap? {
        if (Build.VERSION.SDK_INT >= 28) {
            val source = ImageDecoder.createSource(ByteBuffer.wrap(bytes))
            return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val long = maxOf(info.size.width, info.size.height)
                if (long > maxSide) {
                    val scale = maxSide.toDouble() / long
                    decoder.setTargetSize(
                        maxOf(1, (info.size.width * scale).toInt()),
                        maxOf(1, (info.size.height * scale).toInt()),
                    )
                }
            }
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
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
