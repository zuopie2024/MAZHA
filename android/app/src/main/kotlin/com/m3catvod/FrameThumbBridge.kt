package com.m3catvod

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.media.MediaMetadataRetriever
import android.util.LruCache
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * 进度条拖动预览帧（P9.1-C）。
 *
 * 机制来自 Yingxia `ScrubPreview.swift` 的**契约**，实现换成本平台的 [MediaMetadataRetriever]：
 *  - 只对「可按时间定位」的源出帧；失败一次就把该 URL 记进负缓存，不再反复重试（把带宽留给播放）；
 *  - 单线程串行取帧（等价于 `generating` 互斥），不排队堆积；
 *  - 帧的「取哪一秒、要不要跳过、保留最新目标」全部由 Dart 侧决定 —— 原生只负责「给我这一秒的一帧」，
 *    这样节流策略与测试都能留在 Dart 里跑。
 *
 * 明确不做的事：
 *  - 不拿海报 / 剧照冒充视频帧（那是另一条链路，见 TMDB 集数图）；
 *  - 不在原生侧伪造时长或时间点；
 *  - 不缓存播放器实例，也不碰正在播放的解码器。
 */
class FrameThumbBridge : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "m3catvod/frame_thumb"

        /** 帧缓存条数：160px 的 PNG 一张约 8–20KB，48 张足够覆盖一次拖动。 */
        private const val CACHE_ENTRIES = 48
    }

    private val worker = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "frame-thumb").apply { isDaemon = true }
    }
    private val cache = object : LruCache<String, Map<String, Any>>(CACHE_ENTRIES) {}
    private val failed = HashSet<String>()

    /** MethodChannel 的 result 必须在平台主线程回调，取帧在工作线程完成。 */
    private val main = Handler(Looper.getMainLooper())

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "frame" -> frame(call, result)
            else -> result.notImplemented()
        }
    }

    private fun frame(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url")
        val positionMs = call.argument<Int>("positionMs")
        val maxEdge = call.argument<Int>("maxEdge") ?: 160
        val headers = call.argument<Map<String, String>>("headers")
        if (url.isNullOrBlank() || positionMs == null) {
            result.error("bad_args", "url/positionMs required", null)
            return
        }
        val key = "$url@$positionMs@$maxEdge"
        if (failed.contains(url)) {
            result.success(null)
            return
        }
        cache.get(key)?.let {
            result.success(it)
            return
        }
        worker.execute {
            val payload = decode(url, positionMs, maxEdge, headers)
            if (payload == null) {
                synchronized(failed) { failed.add(url) }
            } else {
                cache.put(key, payload)
            }
            main.post { result.success(payload) }
        }
    }

    private fun decode(
        url: String,
        positionMs: Int,
        maxEdge: Int,
        headers: Map<String, String>?,
    ): Map<String, Any>? {
        val retriever = MediaMetadataRetriever()
        return try {
            if (headers.isNullOrEmpty()) {
                retriever.setDataSource(url, emptyMap())
            } else {
                retriever.setDataSource(url, headers)
            }
            val frame: Bitmap = retriever.getFrameAtTime(
                positionMs.toLong() * 1000L,
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
            ) ?: return null
            val scaled = scaleToEdge(frame, maxEdge)
            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.PNG, 100, out)
            if (scaled !== frame) scaled.recycle()
            frame.recycle()
            mapOf(
                "bytes" to out.toByteArray(),
                "width" to scaled.width,
                "height" to scaled.height,
            )
        } catch (error: Throwable) {
            null
        } finally {
            runCatching { retriever.release() }
        }
    }

    private fun scaleToEdge(frame: Bitmap, maxEdge: Int): Bitmap {
        val longest = maxOf(frame.width, frame.height)
        if (longest <= maxEdge || longest == 0) return frame
        val ratio = maxEdge.toFloat() / longest
        return Bitmap.createScaledBitmap(
            frame,
            (frame.width * ratio).toInt().coerceAtLeast(1),
            (frame.height * ratio).toInt().coerceAtLeast(1),
            true,
        )
    }
}
