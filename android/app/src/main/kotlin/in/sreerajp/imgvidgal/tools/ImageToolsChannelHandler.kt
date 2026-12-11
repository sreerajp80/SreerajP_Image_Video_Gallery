package `in`.sreerajp.imgvidgal.tools

import `in`.sreerajp.imgvidgal.media.IncomingUriRules
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.util.UUID
import java.util.concurrent.Executors

/**
 * The WEBP encoder Dart does not have.
 *
 * The `image` package can read WEBP but cannot write it, while Android has
 * had a WEBP encoder built into `Bitmap.compress` since API 14. Dart sends
 * plain RGBA pixels here and gets encoded bytes back; nothing else about the
 * conversion happens on this side.
 *
 * It also makes working copies for tools that need a real file
 * ([stageImageAsPng]): the code scanner and the text reader.
 */
class ImageToolsChannelHandler(
    context: Context,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler {

    private val appContext = context.applicationContext

    private val channel = MethodChannel(messenger, CHANNEL_NAME).also {
        it.setMethodCallHandler(this)
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "encodeWebp" -> encodeWebp(call, result)
            "encodeJpeg" -> encodeJpeg(call, result)
            "readExifDates" -> readExifDates(call, result)
            "stageImageAsPng" -> stageImageAsPng(call, result)
            else -> result.notImplemented()
        }
    }

    private fun encodeWebp(call: MethodCall, result: MethodChannel.Result) {
        val pixels = call.argument<ByteArray>("pixels")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        val quality = (call.argument<Int>("quality") ?: 85).coerceIn(0, 100)
        val lossless = call.argument<Boolean>("lossless") ?: false

        if (pixels == null || width <= 0 || height <= 0) {
            result.error(ERROR_INVALID_ARGUMENTS, "Pixel data and size are required", null)
            return
        }
        if (pixels.size != width * height * BYTES_PER_PIXEL) {
            result.error(
                ERROR_INVALID_ARGUMENTS,
                "Pixel data does not match the given size",
                null
            )
            return
        }

        // Encoding a large picture takes long enough to drop frames, so it
        // never runs on the main thread.
        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(pixels))

                val stream = ByteArrayOutputStream(pixels.size / 4)
                val ok = bitmap.compress(webpFormat(lossless), quality, stream)
                val bytes = stream.toByteArray()

                if (!ok || bytes.isEmpty()) {
                    replyError(result, ERROR_ENCODE_FAILED, "The WEBP encoder produced nothing")
                } else {
                    mainHandler.post { result.success(bytes) }
                }
            } catch (error: Throwable) {
                // An out-of-memory on a very large picture is a real
                // possibility, so even Throwable is caught and reported.
                replyError(result, ERROR_ENCODE_FAILED, error.message ?: "WEBP encoding failed")
            } finally {
                bitmap?.recycle()
            }
        }
    }

    /**
     * Encodes straight RGBA pixels as a JPEG.
     *
     * Used by the editor's full-size save: Android's encoder is many times
     * faster than the Dart one. The pixels come from the editor, which only
     * saves opaque photos as JPEG, so the alpha byte is ignored. No EXIF is
     * written here; Dart adds the metadata it wants to keep.
     */
    private fun encodeJpeg(call: MethodCall, result: MethodChannel.Result) {
        val pixels = call.argument<ByteArray>("pixels")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        val quality = (call.argument<Int>("quality") ?: 92).coerceIn(1, 100)

        if (pixels == null || width <= 0 || height <= 0) {
            result.error(ERROR_INVALID_ARGUMENTS, "Pixel data and size are required", null)
            return
        }
        if (pixels.size != width * height * BYTES_PER_PIXEL) {
            result.error(
                ERROR_INVALID_ARGUMENTS,
                "Pixel data does not match the given size",
                null
            )
            return
        }

        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(pixels))

                val stream = ByteArrayOutputStream(pixels.size / 8)
                val ok = bitmap.compress(Bitmap.CompressFormat.JPEG, quality, stream)
                val bytes = stream.toByteArray()

                if (!ok || bytes.isEmpty()) {
                    replyError(result, ERROR_ENCODE_FAILED, "The JPEG encoder produced nothing")
                } else {
                    mainHandler.post { result.success(bytes) }
                }
            } catch (error: Throwable) {
                // Out of memory on a very large picture is possible; Dart
                // then falls back to its own encoder.
                replyError(result, ERROR_ENCODE_FAILED, error.message ?: "JPEG encoding failed")
            } finally {
                bitmap?.recycle()
            }
        }
    }

    /**
     * Reads the date stored inside each photo (EXIF DateTimeOriginal).
     *
     * Gets a list of content URIs and answers a map of URI to the time in
     * milliseconds, or 0 when the photo has no such date or cannot be read.
     * Only the EXIF header is read, through the ContentResolver, so this
     * needs no extra permission and never decodes pixels. The date has no
     * time zone of its own unless the photo stores an offset; without one it
     * is read as local time, which is how a camera writes it.
     */
    private fun readExifDates(call: MethodCall, result: MethodChannel.Result) {
        val uris = call.argument<List<String>>("uris")
        if (uris == null) {
            result.error(ERROR_INVALID_ARGUMENTS, "A list of links is required", null)
            return
        }
        worker.execute {
            val dates = HashMap<String, Long>(uris.size)
            for (uri in uris) {
                dates[uri] = try {
                    exifDateOf(Uri.parse(uri))
                } catch (_: Throwable) {
                    // A broken or unsupported file simply has no date.
                    0L
                }
            }
            mainHandler.post { result.success(dates) }
        }
    }

    private fun exifDateOf(uri: Uri): Long {
        // Only gallery links from MediaStore are read here.
        if (uri.scheme != "content") return 0L
        appContext.contentResolver.openInputStream(uri)?.use { stream ->
            val exif = ExifInterface(stream)
            val text = exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL)
                ?: exif.getAttribute(ExifInterface.TAG_DATETIME_DIGITIZED)
                ?: return 0L
            // Named by its EXIF tag so it also works where the constant is
            // missing from the framework class; null when not stored.
            val offset = exif.getAttribute("OffsetTimeOriginal")
            return parseExifDate(text.trim(), offset?.trim())
        }
        return 0L
    }

    /** Parses "yyyy:MM:dd HH:mm:ss", with an optional "+05:30" offset. */
    private fun parseExifDate(text: String, offset: String?): Long {
        if (text.length < 19 || text.startsWith("0000")) return 0L
        val stamp = text.substring(0, 19)
        val hasOffset = offset != null && EXIF_OFFSET.matches(offset)
        val parser = java.text.SimpleDateFormat(
            if (hasOffset) "yyyy:MM:dd HH:mm:ssXXX" else "yyyy:MM:dd HH:mm:ss",
            java.util.Locale.US
        )
        parser.isLenient = false
        val parsed = parser.parse(if (hasOffset) stamp + offset else stamp) ?: return 0L
        return if (parsed.time > 0) parsed.time else 0L
    }

    /**
     * The WEBP format constant this device understands.
     *
     * `WEBP_LOSSY` and `WEBP_LOSSLESS` arrived in API 30. On older devices
     * the single deprecated `WEBP` constant is the only choice, and it
     * follows the quality value in the same way.
     */
    @Suppress("DEPRECATION")
    private fun webpFormat(lossless: Boolean): Bitmap.CompressFormat {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (lossless) Bitmap.CompressFormat.WEBP_LOSSLESS
            else Bitmap.CompressFormat.WEBP_LOSSY
        } else {
            Bitmap.CompressFormat.WEBP
        }
    }

    /**
     * Makes an upright PNG copy of a gallery picture in the app's private
     * cache, and returns its path.
     *
     * The code scanner and the text reader both need a file they can open.
     * The picture's own path cannot be used: on Android 10 scoped storage
     * refuses to open another app's photo by path. And Tesseract crashes the
     * whole app, on a thread nothing can catch, when it gets a file it cannot
     * read (damaged, or HEIC). So the picture is opened through the
     * ContentResolver, decoded here by Android's own decoder, and written as
     * a PNG every tool can read. A picture Android cannot decode stops here,
     * with an error code, before any tool sees it.
     *
     * The copy's name and folder are picked here, never sent from Dart. Old
     * copies left behind by an app kill are deleted first.
     */
    private fun stageImageAsPng(call: MethodCall, result: MethodChannel.Result) {
        val uriText = call.argument<String>("uri")
        val maxSide = call.argument<Int>("maxSide") ?: 0
        if (uriText.isNullOrBlank() || maxSide !in 1..MAX_STAGE_SIDE) {
            result.error(ERROR_INVALID_ARGUMENTS, "A link and a size limit are required", null)
            return
        }
        val uri = Uri.parse(uriText)
        if (!IncomingUriRules.isAllowed(appContext, uri)) {
            result.error(ERROR_REFUSED, "This link is not opened", null)
            return
        }

        worker.execute {
            var bitmap: Bitmap? = null
            var part: File? = null
            try {
                val folder = File(appContext.cacheDir, STAGE_FOLDER)
                sweepOldCopies(folder)
                if (!folder.isDirectory && !folder.mkdirs()) {
                    replyError(result, ERROR_UNREADABLE, "No working folder")
                    return@execute
                }

                bitmap = decodeUpright(uri, maxSide)
                if (bitmap == null) {
                    replyError(result, ERROR_DECODE_FAILED, "The picture could not be decoded")
                    return@execute
                }

                val name = UUID.randomUUID().toString()
                val target = File(folder, "$name.png")
                part = File(folder, "$name.part")
                val written = FileOutputStream(part).use { out ->
                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                }
                if (!written || !part.renameTo(target)) {
                    replyError(result, ERROR_DECODE_FAILED, "The working copy could not be written")
                    return@execute
                }
                part = null
                mainHandler.post { result.success(target.absolutePath) }
            } catch (error: OutOfMemoryError) {
                replyError(result, ERROR_TOO_LARGE, "The picture is too large")
            } catch (error: SecurityException) {
                replyError(result, ERROR_UNREADABLE, "The picture could not be opened")
            } catch (error: Exception) {
                replyError(result, ERROR_UNREADABLE, "The picture could not be opened")
            } finally {
                bitmap?.recycle()
                part?.delete()
            }
        }
    }

    /** Decodes [uri] upright, no larger than [maxSide] on its longest side. */
    private fun decodeUpright(uri: Uri, maxSide: Int): Bitmap? {
        val decoded = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            decodeWithImageDecoder(uri, maxSide)
        } else {
            decodeWithBitmapFactory(uri, maxSide)
        } ?: return null
        return fitWithin(decoded, maxSide)
    }

    /** API 28+: ImageDecoder turns the picture upright by itself. */
    private fun decodeWithImageDecoder(uri: Uri, maxSide: Int): Bitmap? {
        val source = ImageDecoder.createSource(appContext.contentResolver, uri)
        return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val longest = maxOf(info.size.width, info.size.height)
            if (longest > maxSide) {
                val scale = maxSide.toDouble() / longest
                decoder.setTargetSize(
                    maxOf(1, (info.size.width * scale).toInt()),
                    maxOf(1, (info.size.height * scale).toInt())
                )
            }
        }
    }

    /** API 24-27: BitmapFactory with a sample size, then the EXIF rotation. */
    private fun decodeWithBitmapFactory(uri: Uri, maxSide: Int): Bitmap? {
        val resolver = appContext.contentResolver
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            ?: return null
        val longest = maxOf(bounds.outWidth, bounds.outHeight)
        if (longest <= 0) return null

        var sample = 1
        while (longest / (sample * 2) >= maxSide) sample *= 2
        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val bitmap = resolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, options)
        } ?: return null

        val degrees = try {
            resolver.openInputStream(uri)?.use { stream ->
                when (ExifInterface(stream).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL
                )) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                    else -> 0f
                }
            } ?: 0f
        } catch (_: Exception) {
            // A picture with broken EXIF is still worth reading as it is.
            0f
        }
        if (degrees == 0f) return bitmap

        val turned = Bitmap.createBitmap(
            bitmap, 0, 0, bitmap.width, bitmap.height,
            Matrix().apply { postRotate(degrees) }, true
        )
        if (turned !== bitmap) bitmap.recycle()
        return turned
    }

    /** Scales [bitmap] down when a sample size left it above [maxSide]. */
    private fun fitWithin(bitmap: Bitmap, maxSide: Int): Bitmap {
        val longest = maxOf(bitmap.width, bitmap.height)
        if (longest <= maxSide) return bitmap
        val scale = maxSide.toDouble() / longest
        val scaled = Bitmap.createScaledBitmap(
            bitmap,
            maxOf(1, (bitmap.width * scale).toInt()),
            maxOf(1, (bitmap.height * scale).toInt()),
            true
        )
        if (scaled !== bitmap) bitmap.recycle()
        return scaled
    }

    /**
     * Deletes working copies older than [STALE_COPY_MS]. A copy is normally
     * deleted by Dart as soon as its tool finishes; this catches the ones an
     * app kill left behind. Young copies are kept: another tool may be using
     * one right now.
     */
    private fun sweepOldCopies(folder: File) {
        val cutoff = System.currentTimeMillis() - STALE_COPY_MS
        folder.listFiles()?.forEach { file ->
            if (file.isFile && file.lastModified() < cutoff) file.delete()
        }
    }

    private fun replyError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }

    companion object {
        private const val CHANNEL_NAME = "in.sreerajp.imgvidgal/imagetools"
        private const val ERROR_INVALID_ARGUMENTS = "invalid_arguments"
        private const val ERROR_ENCODE_FAILED = "encode_failed"
        private const val ERROR_REFUSED = "refused"
        private const val ERROR_UNREADABLE = "unreadable"
        private const val ERROR_DECODE_FAILED = "decode_failed"
        private const val ERROR_TOO_LARGE = "too_large"
        private const val BYTES_PER_PIXEL = 4

        /** An EXIF time offset such as "+05:30". */
        private val EXIF_OFFSET = Regex("[+-]\\d{2}:\\d{2}")

        /** Must match `AppConstants.toolStagingFolderName` in Dart. */
        private const val STAGE_FOLDER = "tool_input"

        /** Largest size limit Dart may ask for. */
        private const val MAX_STAGE_SIDE = 8192

        /** A working copy older than this is a leftover. */
        private const val STALE_COPY_MS = 10L * 60 * 1000
    }
}
