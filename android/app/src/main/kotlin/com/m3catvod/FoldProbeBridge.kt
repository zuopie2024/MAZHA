package com.m3catvod

import android.app.Activity
import android.content.res.Configuration
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import androidx.window.layout.WindowLayoutInfo
import androidx.window.layout.WindowMetricsCalculator
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/**
 * 折叠屏物理观测桥（UI-2C-4 补充能力）。
 *
 * 只做「把系统真值读出来」，不做任何推断：
 *  - 窗口尺寸：`WindowMetricsCalculator.computeCurrentWindowMetrics` / `computeMaximumWindowMetrics`；
 *  - 折叠特征：`WindowInfoTracker.windowLayoutInfo` → `WindowLayoutInfo.displayFeatures`，
 *    对 `FoldingFeature` 逐个取 type / state / orientation / bounds / isSeparating / occlusionType；
 *  - 方向与旋转：`Configuration.orientation` + `Display.rotation`。
 *
 * 关键边界（写在这里，避免以后被当成"已经验证过折叠"）：
 *  - 系统没有报 `FoldingFeature` 时，这里**只会**返回 `foldCount = 0`，
 *    上层必须记 `foldingFeature=unavailable`，不得用人工确认的姿态冒充系统识别；
 *  - 这里不修改任何系统设置（不写 rotation、不强制方向），也不伪造 bounds。
 */
class FoldProbeBridge(private val activity: Activity) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        private const val METHOD = "m3catvod/fold_probe"
        private const val EVENTS = "m3catvod/fold_probe_events"
    }

    private val scope = MainScope()
    private var sink: EventChannel.EventSink? = null
    private var collecting = false

    /** 最近一次流推送的 WindowLayoutInfo —— 没收到过就是 null（= 系统没报）。 */
    private var latest: WindowLayoutInfo? = null

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, METHOD).setMethodCallHandler(this)
        EventChannel(messenger, EVENTS).setStreamHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "snapshot" -> {
                // 取一次真值：优先用流里缓存的，其次现场读一次 Flow 的第一个值。
                scope.launch {
                    val info = latest ?: runCatching {
                        WindowInfoTracker.getOrCreate(activity)
                            .windowLayoutInfo(activity)
                            .first()
                    }.getOrNull()
                    if (info != null) {
                        latest = info
                    }
                    result.success(snapshot(info))
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        if (collecting) {
            return
        }
        collecting = true
        scope.launch {
            runCatching {
                WindowInfoTracker.getOrCreate(activity)
                    .windowLayoutInfo(activity)
                    .collect { info ->
                        latest = info
                        sink?.success(snapshot(info))
                    }
            }.onFailure { error ->
                sink?.error("fold_probe_failed", error.message, null)
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun snapshot(info: WindowLayoutInfo?): Map<String, Any?> {
        val metrics = WindowMetricsCalculator.getOrCreate()
        val current = runCatching { metrics.computeCurrentWindowMetrics(activity).bounds }.getOrNull()
        val maximum = runCatching { metrics.computeMaximumWindowMetrics(activity).bounds }.getOrNull()
        val density = activity.resources.displayMetrics.density

        val features = ArrayList<Map<String, Any?>>()
        if (info != null) {
            for (feature in info.displayFeatures) {
                val item = HashMap<String, Any?>()
                item["left"] = feature.bounds.left
                item["top"] = feature.bounds.top
                item["right"] = feature.bounds.right
                item["bottom"] = feature.bounds.bottom
                if (feature is FoldingFeature) {
                    item["kind"] = "FoldingFeature"
                    // `type` 只表达「折线轴向」，不能从 bounds 的宽高比反推：
                    // 展平态系统给的是 0×0，宽高都是 0，反推只会得到无意义的默认值。
                    // 轴向以 `orientation` 为准；退化 bounds 一律记 UNKNOWN。
                    val w = feature.bounds.width()
                    val h = feature.bounds.height()
                    item["type"] = when {
                        w <= 0 && h <= 0 -> "UNKNOWN"
                        w <= h -> "HINGE_VERTICAL"
                        else -> "HINGE_HORIZONTAL"
                    }
                    item["state"] = feature.state.toString()
                    item["orientation"] = feature.orientation.toString()
                    item["isSeparating"] = feature.isSeparating
                    item["occlusionType"] = feature.occlusionType.toString()
                    item["boundsEmpty"] = (w <= 0 && h <= 0)
                } else {
                    item["kind"] = "DisplayFeature"
                    item["type"] = "UNKNOWN"
                    item["state"] = "UNAVAILABLE"
                    item["orientation"] = "UNAVAILABLE"
                    item["isSeparating"] = false
                    item["occlusionType"] = "UNAVAILABLE"
                }
                features.add(item)
            }
        }

        val config = activity.resources.configuration
        // 物理姿态：只从 FoldingFeature.state 推，绝不看窗口宽高。
        var posture = "UNKNOWN"
        for (item in features) {
            if (item["kind"] != "FoldingFeature") continue
            val state = (item["state"] as? String)?.uppercase() ?: continue
            posture = when {
                state.contains("HALF") -> "HALF_OPEN"
                state.contains("FOLDED") -> "FOLDED"
                state.contains("FLAT") -> "FLAT"
                else -> posture
            }
            if (posture != "UNKNOWN") break
        }
        return mapOf(
            "ts" to System.currentTimeMillis(),
            "source" to "WindowInfoTracker",
            "posture" to posture,
            "windowPx" to (current?.let {
                mapOf("w" to it.width(), "h" to it.height())
            } ?: emptyMap<String, Any>()),
            "maxPx" to (maximum?.let {
                mapOf("w" to it.width(), "h" to it.height())
            } ?: emptyMap<String, Any>()),
            "density" to density,
            "orientation" to if (config.orientation == Configuration.ORIENTATION_LANDSCAPE) "landscape" else "portrait",
            "rotationDegrees" to rotationDegrees(),
            "foldCount" to features.size,
            "features" to features,
            // 合盖时系统不派发 FoldingFeature（外屏没有折痕），只能看「应用跑在哪块屏」：
            // 把当前 display id 与各屏幕真实分辨率一起交出去，由上层判断是不是跑在小屏上。
            "displayId" to currentDisplayId(),
            "displays" to displays(),
        )
    }

    /** 当前 Activity 所在的 display id（-1 = 取不到）。 */
    private fun currentDisplayId(): Int =
        runCatching { activity.display?.displayId }.getOrNull() ?: -1

    /** 所有屏幕的真实分辨率（像素）：id + 宽高，用于判断「跑在小屏＝合盖」。 */
    private fun displays(): List<Map<String, Any?>> {
        val dm = runCatching {
            activity.getSystemService(android.content.Context.DISPLAY_SERVICE)
                as? android.hardware.display.DisplayManager
        }.getOrNull() ?: return emptyList()
        val out = ArrayList<Map<String, Any?>>()
        for (display in dm.displays) {
            val size = android.graphics.Point()
            @Suppress("DEPRECATION")
            runCatching { display.getRealSize(size) }.getOrNull() ?: continue
            out.add(
                mapOf(
                    "id" to display.displayId,
                    "w" to size.x,
                    "h" to size.y,
                ),
            )
        }
        return out
    }

    private fun rotationDegrees(): Int {
        val rotation = runCatching { activity.display?.rotation }.getOrNull() ?: return -1
        return when (rotation) {
            android.view.Surface.ROTATION_0 -> 0
            android.view.Surface.ROTATION_90 -> 90
            android.view.Surface.ROTATION_180 -> 180
            android.view.Surface.ROTATION_270 -> 270
            else -> -1
        }
    }
}
