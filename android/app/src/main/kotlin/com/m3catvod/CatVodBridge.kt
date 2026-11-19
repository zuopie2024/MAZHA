package com.m3catvod

import android.app.Activity
import android.os.Handler
import android.os.Looper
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

            // C1：把一个需要请求头的媒体地址换成 127.0.0.1 代理地址。
            // 代理没起/能力没注册时返回 null，调用方退回直连并记录原因。
            "proxyMediaUrl" -> {
                val target = requireArg(call, "url")
                val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                val runtime = com.m3catvod.proxy.ProxyRuntime.get()
                val proxied = if (runtime.isReady()) {
                    try {
                        com.m3catvod.proxy.ProxyUrls.mediaUrl(runtime, target, headers)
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
                result.success(proxied)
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
