package io.ente.photos.platform.flutter

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Point
import android.graphics.RectF
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.exifinterface.media.ExifInterface
import io.ente.photos.platform.wallpaper.Crop
import io.ente.photos.platform.wallpaper.WallpaperService
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Renders the zoomed part of a photo as a JPEG for the TV. */
internal class CastCropChannelAdapter : MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var renderer: WallpaperService
    private lateinit var executor: ExecutorService
    private val mainHandler = Handler(Looper.getMainLooper())

    fun attach(binding: FlutterPlugin.FlutterPluginBinding) {
        renderer = WallpaperService(binding.applicationContext)
        executor = Executors.newSingleThreadExecutor()
        channel = MethodChannel(binding.binaryMessenger, "io.ente.photos.platform/cast_crop")
        channel.setMethodCallHandler(this)
    }

    fun detach() {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "orientedSize" -> run(result) { orientedSize(call.argument<String>("path")!!) }
            "crop" -> run(result) {
                val region = call.argument<List<Double>>("region")!!
                crop(
                    File(call.argument<String>("path")!!),
                    RectF(region[0].toFloat(), region[1].toFloat(), region[2].toFloat(), region[3].toFloat()),
                    Point(call.argument<Int>("width")!!, call.argument<Int>("height")!!),
                    File(call.argument<String>("outPath")!!),
                )
                null
            }
            else -> result.notImplemented()
        }
    }

    private fun run(result: MethodChannel.Result, block: () -> Any?) {
        executor.execute {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (e: Exception) {
                mainHandler.post { result.error("cast_crop_failed", e.message, null) }
            }
        }
    }

    private fun orientedSize(path: String): List<Int> {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, options)
        require(options.outWidth > 0 && options.outHeight > 0) { "Unsupported image" }
        val rotated = ExifInterface(path).rotationDegrees % 180 != 0
        return if (rotated) listOf(options.outHeight, options.outWidth) else listOf(options.outWidth, options.outHeight)
    }

    private fun crop(source: File, region: RectF, size: Point, target: File) {
        val image = renderer.render(Uri.fromFile(source), Crop(region, size))
        try {
            target.outputStream().use { image.compress(Bitmap.CompressFormat.JPEG, 90, it) }
        } finally {
            image.recycle()
        }
    }
}
