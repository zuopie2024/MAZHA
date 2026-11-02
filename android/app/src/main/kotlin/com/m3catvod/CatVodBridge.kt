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
    private val executor = Executors.newFixedThreadPool(4)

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
                )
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
