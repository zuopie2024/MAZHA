package com.m3catvod.kernel

import android.os.Handler
import android.os.Looper
import android.util.Log
import com.m3catvod.adapter.DtoMapper
import com.m3catvod.adapter.ProductionSiteRouter
import com.m3catvod.adapter.RouteDecision
import com.m3catvod.adapter.SiteCapability
import com.m3catvod.adapter.SiteSpec
import com.m3catvod.adapter.Track
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * P2 S8：统一路由通道 `com.m3catvod/kernel`。
 *
 * 本阶段（S8）只提供**只读路由事实**：
 * - `setConfig` 解析订阅 JSON，用 [ProductionSiteRouter] 算出每个站点的轨道（纯函数，零网络）；
 * - `probeAll` 一次性打全表日志，供真机核对；
 * - `observe` 供 Dart 在每次业务调用前记录「这条调用本应走哪条轨」，**不改变任何行为**；
 * - `setMode` 只接受 off / probe；`on` 需要显式解锁令牌，未授权时直接报错，
 *   避免「接口存在=已经接线」的自我欺骗。
 *
 * 业务出口（home/category/…）刻意不在本阶段暴露：等 on 获得授权后，由 Dart 侧统一入口
 * 按路由结果分派到 [com.m3catvod.adapter.DualTrackKernelFacade]，不在桥里另开一套。
 */
class KernelBridge(private val context: android.content.Context? = null) {

    companion object {
        private const val TAG = "M3KernelRoute"
        private const val CHANNEL = "com.m3catvod/kernel"

        /** on 模式的解锁令牌：S8 阶段不提供，调用方拿不到就只能停在 probe。 */
        private const val ON_TOKEN = "S8-ON-AUTHORIZED"

        private const val MODE_OFF = "off"
        private const val MODE_PROBE = "probe"
        private const val MODE_ON = "on"
    }

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor { r ->
        Thread(r, "kernel-route").apply { isDaemon = true }
    }
    private val busy = AtomicBoolean(false)
    private val router = ProductionSiteRouter()

    /** 同一 (key,stage) 的路由不变时不重复打日志，避免分类页刷屏。 */
    private val lastObserved = ConcurrentHashMap<String, String>()

    @Volatile private var mode: String = MODE_OFF
    @Volatile private var sites: List<SiteSpec> = emptyList()
    @Volatile private var routes: Map<String, RouteDecision> = emptyMap()

    /** S9 会话生命周期：close 之后拒绝 observe/applyConfig/probeAll，直到 setMode 重开。 */
    @Volatile private var closed: Boolean = false
    @Volatile private var epoch: Int = 0

    fun attach(messenger: io.flutter.plugin.common.BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(::onCall)
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "mode" -> result.success(mode)
            "setMode" -> setMode(call.argument<String>("mode").orEmpty(), result)
            "setConfig" -> guarded(result) { setConfig(call.argument<String>("configJson").orEmpty()) }
            "routes" -> result.success(routesToMaps(routes.values))
            "route" -> {
                val key = call.argument<String>("key").orEmpty()
                result.success(routes[key]?.let { toMap(it) })
            }
            "observe" -> observe(
                call.argument<String>("key").orEmpty(),
                call.argument<String>("stage").orEmpty(),
                result,
            )
            "probeAll" -> guarded(result) { probeAll() }
            "state" -> result.success(stateJson())
            "close" -> close(call.argument<String>("reason").orEmpty(), result)
            "selfTest" -> selfTest(result)
            else -> result.notImplemented()
        }
    }

    /** 会话已关闭时明确报错，不假装成功（业务侧会重开或跳过观测）。 */    private fun guarded(result: MethodChannel.Result, block: () -> String) {
        if (closed) {
            result.error("session_closed", "路由会话已关闭（epoch=$epoch），需先 setMode 重开", epoch)
            return
        }
        run(result, block)
    }

    /**
     * P2 S11：内核自检（真实站点五出口）。
     *
     * 这是 `:kernel-vod` 在 release 构建里的**唯一真实调用链锚点**：
     * `MainActivity -> KernelBridge.selfTest -> KernelSelfTest -> FongMiKernelFacade -> :kernel-vod`。
     * 只在 Flutter 侧显式调用时执行，平时零开销，不改生产路由、不改站点配置。
     */
    private fun selfTest(result: MethodChannel.Result) {
        val ctx = context ?: run {
            result.error("no_context", "KernelBridge 未注入 Context，无法自检", null)
            return
        }
        if (!busy.compareAndSet(false, true)) {
            result.error("busy", "上一个内核调用尚未结束", null)
            return
        }
        io.execute {
            val value: Map<String, Any?> = try {
                KernelSelfTest.run(ctx)
            } catch (t: Throwable) {
                Log.e(TAG, "selfTest crashed", t)
                mapOf("fatal" to "${t.javaClass.simpleName}: ${t.message}")
            } finally {
                busy.set(false)
            }
            main.post { result.success(value) }
        }
    }

    private fun close(reason: String, result: MethodChannel.Result) {
        // 只关"会话"：站点表与路由表来自配置、带指纹，跨会话有效，不能随会话一起丢
        // （丢了会让换站后的下一个站点观测成 route=missing，等于自废证据链）。
        lastObserved.clear()
        closed = true
        epoch += 1
        Log.i(TAG, "ROUTECLOSE reason=${reason.ifEmpty { "-" }} epoch=$epoch routes=${routes.size}")
        result.success(epoch)
    }

    private fun setMode(next: String, result: MethodChannel.Result) {
        val normalized = next.trim().lowercase()
        when (normalized) {
            MODE_OFF, MODE_PROBE -> {
                mode = normalized
                if (closed) {
                    closed = false
                    Log.i(TAG, "ROUTEREOPEN mode=$mode epoch=$epoch routes=${routes.size}")
                }
                Log.i(TAG, "MODE $mode")
                result.success(mode)
            }
            MODE_ON -> {
                // 未授权：不静默降级，明确失败
                Log.w(TAG, "MODE on rejected: S8 未授权生产分流")
                result.error("on_not_authorized", "S8 阶段未授权 on 模式（只允许 off/probe）", null)
            }
            else -> result.error("bad_mode", "未知模式: $next（只允许 off / probe）", null)
        }
    }

    private fun setConfig(configJson: String): String {
        if (configJson.isBlank()) throw IllegalArgumentException("configJson 为空")
        val parsed = DtoMapper.sites(JSONObject(configJson))
        val decisions = router.decideAll(parsed).associateBy { it.key }
        sites = parsed
        routes = decisions
        val counts = decisions.values.groupingBy { it.track }.eachCount()
        val summary = JSONObject()
            .put("sites", parsed.size)
            .put("kernel", counts[Track.KERNEL] ?: 0)
            .put("legacy", counts[Track.LEGACY] ?: 0)
            .put("direct", counts[Track.DIRECT] ?: 0)
            .put("unknown", counts[Track.UNKNOWN] ?: 0)
            .put("mode", mode)
        Log.i(TAG, "ROUTECONFIG $summary")
        return summary.toString()
    }

    /** 一次性输出整表：每个站点一行，字段固定，便于 grep 与报告引用。 */
    private fun probeAll(): String {
        if (routes.isEmpty()) {
            // 没有配置时也允许调用，返回空表而不是报错（probe 是诊断入口）
            Log.i(TAG, "ROUTEPROBE empty (config not set)")
            return "{\"sites\":0}"
        }
        var verifiedCount = 0
        for (d in routes.values) {
            if (d.verified.isNotEmpty()) verifiedCount++
            Log.i(
                TAG,
                "ROUTEPROBE key=${d.key} name=${d.name} track=${d.track} " +
                    "verified=${caps(d.verified)} fp=${d.fingerprint} api=${d.api} " +
                    "reason=${d.reason}",
            )
        }
        val counts = routes.values.groupingBy { it.track }.eachCount()
        Log.i(
            TAG,
            "ROUTEPROBE summary sites=${routes.size} kernel=${counts[Track.KERNEL] ?: 0} " +
                "legacy=${counts[Track.LEGACY] ?: 0} direct=${counts[Track.DIRECT] ?: 0} " +
                "unknown=${counts[Track.UNKNOWN] ?: 0} verified=$verifiedCount mode=$mode",
        )
        return JSONObject()
            .put("sites", routes.size)
            .put("verified", verifiedCount)
            .put("kernel", counts[Track.KERNEL] ?: 0)
            .put("legacy", counts[Track.LEGACY] ?: 0)
            .put("direct", counts[Track.DIRECT] ?: 0)
            .put("unknown", counts[Track.UNKNOWN] ?: 0)
            .toString()
    }

    /**
     * 影子观察：Dart 每次业务调用前调用一次。
     *
     * probe 模式只打日志（`ROUTEOBS`）并返回该站路由，**不做任何网络请求、不创建 Spider**；
     * off 模式直接返回 null，调用方据此跳过记录，保持零开销。
     */
    private fun observe(key: String, stage: String, result: MethodChannel.Result) {
        if (mode == MODE_OFF) {
            result.success(null)
            return
        }
        if (closed) {
            result.error("session_closed", "路由会话已关闭（epoch=$epoch），需先 setMode 重开", epoch)
            return
        }
        val decision = routes[key]
        if (decision == null) {
            val stamp = "missing|$key|$stage"
            if (lastObserved.put("$key|$stage", stamp) != stamp) {
                Log.i(TAG, "ROUTEOBS key=$key stage=$stage route=missing")
            }
            result.success(null)
            return
        }
        val signature =
            "${decision.track}|${decision.fingerprint}|${stage}|${caps(decision.verified)}"
        val slot = "$key|$stage"
        val changed = lastObserved.put(slot, signature) != signature
        if (changed) {
            Log.i(
                TAG,
                "ROUTEOBS key=$key stage=$stage track=${decision.track} " +
                    "verified=${caps(decision.verified)} fp=${decision.fingerprint}",
            )
        }
        result.success(toMap(decision))
    }

    private fun stateJson(): String {
        val counts = routes.values.groupingBy { it.track }.eachCount()
        return JSONObject()
            .put("mode", mode)
            .put("sites", sites.size)
            .put("routed", routes.size)
            .put("kernelSites", counts[Track.KERNEL] ?: 0)
            .put("legacySites", counts[Track.LEGACY] ?: 0)
            .put("directSites", counts[Track.DIRECT] ?: 0)
            .put("unknownSites", counts[Track.UNKNOWN] ?: 0)
            .toString()
    }

    /**
     * 通道只接受 StandardMessageCodec 支持的类型：Map / List / String / Boolean / Number。
     * `JSONObject`、`JSONArray`、`Set` 都不能直接回传（会报 `Unsupported value`）。
     */
    private fun toMap(d: RouteDecision): Map<String, Any?> = mapOf(
        "key" to d.key,
        "name" to d.name,
        "api" to d.api,
        "track" to d.track.name,
        "resolver" to d.resolver.name,
        "verified" to d.verified.map { it.name },
        "fingerprint" to d.fingerprint,
        "reason" to d.reason,
        "evidence" to d.evidence,
    )

    private fun routesToMaps(list: Collection<RouteDecision>): List<Map<String, Any?>> =
        list.map { toMap(it) }

    private fun caps(set: Set<SiteCapability>): String =
        if (set.isEmpty()) "-" else set.joinToString(",") { it.name }

    /** 统一走后台线程 + 主线程回传；单飞，避免 probe 与业务调用互相打爆。 */
    private fun run(result: MethodChannel.Result, block: () -> String) {
        if (!busy.compareAndSet(false, true)) {
            result.error("busy", "kernel route 正在处理另一个请求", null)
            return
        }
        io.execute {
            val outcome = runCatching { block() }
            main.post {
                busy.set(false)
                outcome.onSuccess { result.success(it) }
                    .onFailure { error ->
                        Log.w(TAG, "call failed: ${error.javaClass.name}: ${error.message}")
                        result.error(
                            "kernel_route",
                            "${error.javaClass.simpleName}: ${error.message}",
                            null,
                        )
                    }
            }
        }
    }
}
