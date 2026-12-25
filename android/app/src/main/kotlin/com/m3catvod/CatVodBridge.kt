package com.m3catvod

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.m3catvod.catvod.CatVodEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Dart <-> CatVodSpider 内核的桥。
 *
 * 只做参数搬运：所有内核调用都在私有线程池里跑（Spider 里全是阻塞的
 * OkHttp 请求，绝不能占主线程），结果回主线程再 `result.success`。
 */
class CatVodBridge(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "com.m3catvod/catvod"
    }

    private val handler = Handler(Looper.getMainLooper())
    /**
     * 只承载"等待内核返回"的调用，**不是并发上限**：真正的 spider 并发由
     * SpiderTaskScheduler(6) 决定。开 8 条是为了让 6 个并发搜索不会先在这个池里排队
     * （旧值 4 会让 6 个并发中的 2 个在 Dart 视角"消失"，被误读成源站慢）。
     */
    private val executor = Executors.newFixedThreadPool(8)

    private val engine: CatVodEngine
        get() = CatVodEngine.get()

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "init" -> runAsync(result) {
                val cacheDir = call.argument<String>("cacheDir")
                requireNotNull(cacheDir) { "cacheDir 不能为空" }
                val dir = File(cacheDir).apply { mkdirs() }
                engine.init(activity, dir, activity)
                true
            }

            "setConfig" -> runAsync(result) {
                engine.setConfig(
                    call.argument<String>("config") ?: "{}",
                    call.argument<String>("spider") ?: "",
                )
            }

            "bestSite" -> result.success(engine.bestSite())
            "home" -> runAsync(result) {
                engine.home(requireArg(call, "site"))
            }

            "category" -> runAsync(result) {
                engine.category(
                    requireArg(call, "site"),
                    requireArg(call, "tid"),
                    call.argument<Any>("page")?.toString() ?: "1",
                    call.argument<Boolean>("quick") ?: false,
                    call.argument<Map<String, String>>("filters") ?: emptyMap(),
                )
            }

            "detail" -> runAsync(result) {
                engine.detail(
                    requireArg(call, "site"),
                    call.argument<List<String>>("ids") ?: emptyList(),
                )
            }

            "search" -> runAsync(result) {
                engine.search(
                    requireArg(call, "site"),
                    requireArg(call, "keyword"),
                    call.argument<Boolean>("quick") ?: false,
                    call.argument<String>("taskId"),
                )
            }

            // 取消要立刻生效，不能排在上面的等待队列后面：这里直接在主线程里做
            // （只查表 + interrupt + 打日志，毫秒级）。
            "cancelSearch" -> {
                val taskId = call.argument<String>("taskId")
                if (taskId.isNullOrEmpty()) {
                    result.success(false)
                } else {
                    engine.cancelTask(taskId, call.argument<String>("reason") ?: "caller")
                    result.success(true)
                }
            }

            "player" -> runAsync(result) {
                engine.player(
                    requireArg(call, "site"),
                    requireArg(call, "flag"),
                    requireArg(call, "id"),
                    call.argument<List<String>>("vipFlags") ?: emptyList(),
                )
            }

            // P13：把 MAZHA 各网盘会话同步给真实 Guard spider；只保存于进程内。
            "setPanCookie" -> {
                engine.setPanCookie(
                    call.argument<String>("provider") ?: "quark",
                    call.argument<String>("cookie") ?: "",
                )
                result.success(null)
            }

            // P13：核对回环媒体地址是否属于真实 Guard 自己的 ProxyOrigin。
            "isGuardProxyUrl" -> runAsync(result) {
                engine.isGuardProxyUrl(call.argument<String>("url") ?: "")
            }

            "liveContent" -> runAsync(result) {
                engine.liveContent(
                    requireArg(call, "site"),
                    call.argument<String>("flag") ?: "",
                )
            }

            "parseExt" -> runAsync(result) {
                engine.parseJsonExt(
                    requireArg(call, "key"),
                    call.argument<String>("flag") ?: "",
                    call.argument<String>("name") ?: "",
                    requireArg(call, "url"),
                    call.argument<String>("jxs") ?: "{}",
                    call.argument<Boolean>("mix") ?: false,
                )
            }

            // P10-F F2: spider jar version/cache/error status and lifecycle.
            "spiderJarStatus" -> result.success(engine.spiderJarStatus())
            "spiderJarRefresh" -> runAsync(result) { engine.refreshSpiderJars() }
            "spiderJarClear" -> runAsync(result) {
                mapOf("removed" to engine.clearSpiderJarCache())
            }

            "sniff" -> {
                val pageUrl = requireArg(call, "url")
                val timeoutMs = call.argument<Any>("timeoutMs")?.toString()?.toLongOrNull()
                    ?: 12000L
                Sniffer.sniff(activity, pageUrl, timeoutMs) { mediaUrl ->
                    activity.runOnUiThread { result.success(mediaUrl) }
                }
            }

            // C1：代理状态（只读）。Dart 侧据此决定「能不能走代理」，拿不到就直连。
            "proxyStatus" -> {
                val runtime = com.m3catvod.proxy.ProxyRuntime.get()
                result.success(
                    mapOf(
                        "ready" to runtime.isReady(),
                        "port" to runtime.port(),
                        "bind" to runtime.bindAddress(),
                        "caps" to runtime.capabilities().joinToString(","),
                        "streams" to runtime.activeStreams(),
                        "conns" to runtime.activeConnections(),
                        "reason" to runtime.failureReason(),
                    ),
                )
            }

            // P10-D：唯一可信的代理决策入口（含 SSRF 校验）。
            // DNS/安全解析放到私有线程池，避免任何主机名解析占住主线程。
            "proxyDecision" -> runAsync(result) {
                try {
                    val target = requireArg(call, "url")
                    val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                    val kind = call.argument<String>("kind") ?: ""
                    val forceProxy = call.argument<Boolean>("force_proxy") ?: false
                    val decision = com.m3catvod.proxy.ProxyDecisionEngine.decide(
                        com.m3catvod.proxy.ProxyRuntime.get(),
                        target, headers, kind, forceProxy,
                    )
                    // 决策引擎内部已生成 request_id 并发出 proxy_decision trace。
                    decision.toMap()
                } catch (error: Throwable) {
                    var failedRequestId = ""
                    try {
                        failedRequestId = com.m3catvod.proxy.ProxyDiag.beginRequest(null)
                        val f = com.m3catvod.proxy.ProxyDiag.fields()
                        f["action"] = com.m3catvod.proxy.ProxyDecisionEngine.BLOCKED_BY_SECURITY
                        f["reason"] = "security_check_failed"
                        f["decision_reason"] = "security_check_failed"
                        f["kind"] = ""
                        f["host_domain"] = "-"
                        f["fallback_allowed"] = "false"
                        f["outcome"] = "failed"
                        com.m3catvod.proxy.ProxyDiag.trace("proxy_decision", f)
                    } catch (_: Throwable) {
                    } finally {
                        com.m3catvod.proxy.ProxyDiag.endRequest()
                    }
                    mapOf(
                        "action" to com.m3catvod.proxy.ProxyDecisionEngine.BLOCKED_BY_SECURITY,
                        "reason" to "security_check_failed",
                        "kind" to "",
                        "fallback_allowed" to false,
                        "host" to "",
                        "request_id" to failedRequestId,
                    )
                }
            }

            // C1：把一个需要请求头的媒体地址换成 127.0.0.1 代理地址。
            // 代理没起/能力没注册时返回 null，调用方退回直连并记录原因。
            "proxyMediaUrl" -> runAsync(result) {
                val target = requireArg(call, "url")
                val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                val kind = call.argument<String>("kind")?.lowercase() ?: ""
                val parentRequestId = call.argument<String>("parent_request_id") ?: ""
                val runtime = com.m3catvod.proxy.ProxyRuntime.get()
                val proxied = if (runtime.isReady()) {
                    try {
                        when (kind) {
                            "hls" -> {
                                // HLS 必须走清单重写入口：直接返回上游原始 m3u8 会让
                                // Media3 把相对分片地址解析到本地代理根路径（400）。
                                com.m3catvod.proxy.ProxyUrls.manifestUrl(
                                    runtime, target, headers, parentRequestId,
                                )
                            }
                            "dash" -> {
                                // DASH MPD 走与 HLS 同级的清单改写入口。
                                com.m3catvod.proxy.ProxyUrls.dashManifestUrl(
                                    runtime, target, headers, parentRequestId,
                                )
                            }
                            else -> com.m3catvod.proxy.ProxyUrls.mediaUrl(
                                runtime, target, headers, parentRequestId,
                            )
                        }
                    } catch (error: Throwable) {
                        android.util.Log.w(
                            "CatVodBridge",
                            "PROXY media url failed: ${error.javaClass.simpleName}",
                        )
                        null
                    }
                } else {
                    null
                }
                proxied
            }

            "setAutoProbeEnabled" -> runAsync(result) {
                engine.setAutoProbeEnabled(call.argument<Boolean>("enabled") ?: true)
                true
            }

            "dispose" -> runAsync(result) {
                engine.destroyAll()
                true
            }

            else -> result.notImplemented()
        }
    }

    private fun requireArg(call: MethodCall, name: String): String =
        call.argument<String>(name) ?: throw IllegalArgumentException("缺少参数 $name")

    private fun <T> runAsync(result: MethodChannel.Result, block: () -> T) {
        executor.execute {
            try {
                val value = block()
                handler.post { result.success(value) }
            } catch (error: Throwable) {
                // P10-H：原生兼容错误只在 Dart 侧变成 PlatformException 消息，
                // 堆栈需要落 logcat 才能区分上游异常、guard 兼容缺口与安全拦截。
                Log.w(
                    "M3CatVodBridge",
                    "catvod call failed: ${error.javaClass.name}: ${error.message}",
                    error,
                )
                handler.post {
                    result.error(
                        "catvod",
                        error.message ?: error.javaClass.simpleName,
                        null,
                    )
                }
            }
        }
    }
}
