package com.m3catvod.legacy

import android.os.Handler
import android.os.Looper
import android.util.Log
import com.m3catvod.adapter.SiteKind
import com.m3catvod.adapter.SiteSpec
import com.m3catvod.catvod.CatVodEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * P2/S6-2 的**诊断入口**（不是业务接口）。
 *
 * 只做一件事：在真实 App 进程里（真实配置、真实站点、真实网络）把
 * [LegacyBridgeImpl] 的六个出口跑一遍，把结果打到 logcat 的 `LEGACYBRIDGE` 标签。
 * Dart 侧只在 `--dart-define=M3_LEGACY_PROBE=true` 时才会调用它，正式包不触发。
 */
class LegacyProbeBridge : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "m3catvod/legacy"
        private const val TAG = "LEGACYBRIDGE"
        private val TARGETS = listOf("剧圈", "玩偶", "斗鱼js", "虎牙js", "dr_兔小贝")
    }

    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "run" -> {
                val waitMs = call.argument<Int>("waitMs") ?: 90_000
                val keys = call.argument<List<String>>("keys")
                executor.execute {
                    val summary = try {
                        runAll(waitMs, keys?.filter { it.isNotBlank() }?.takeIf { it.isNotEmpty() } ?: TARGETS)
                    } catch (error: Throwable) {
                        Log.e(TAG, "PROBE crashed: ${error.javaClass.simpleName}: ${error.message}", error)
                        "CRASH ${error.javaClass.simpleName}: ${error.message}"
                    }
                    handler.post { result.success(summary) }
                }
            }
            else -> result.notImplemented()
        }
    }

    // ───────────────────────── 主流程 ─────────────────────────

    private fun runAll(waitMs: Int, targets: List<String>): String {
        val engine = CatVodEngine.get()
        if (!awaitSites(engine, waitMs)) {
            Log.e(TAG, "ABORT 配置未就绪：engine.siteKeys() 为空（等待 ${waitMs}ms）")
            return "ABORT no-sites"
        }
        val keys = engine.siteKeys()
        Log.i(TAG, "START sites=${keys.size}")

        logIsolation(engine)

        val hits = targets.mapNotNull { target ->
            keys.firstOrNull { it == target || it.contains(target) }?.let { target to it }
        }
        Log.i(TAG, "TARGETS " + hits.joinToString(",") { "${it.first}->${it.second}" })

        // ① 单站五出口（每个目标站点一条链）
        hits.forEach { (label, key) -> fiveExits(label, key, engine) }

        // 生命周期/并发挑响应最快的站点（剧圈类源站会在连续请求后 25s 超时，那是源站行为不是桥的问题）
        val primary = hits.firstOrNull { it.second == "玩偶" }?.second ?: hits.firstOrNull()?.second
        Log.i(TAG, "PRIMARY ${primary ?: "none"}")

        // ② 生命周期
        lifecycle(engine, primary)

        // ③ 并发
        concurrency(engine, primary)

        Log.i(TAG, "DONE")
        return "OK sites=${keys.size} targets=${hits.size}"
    }

    private fun awaitSites(engine: CatVodEngine, waitMs: Int): Boolean {
        val deadline = System.currentTimeMillis() + waitMs
        while (System.currentTimeMillis() < deadline) {
            if (engine.siteKeys().isNotEmpty()) return true
            Thread.sleep(500)
        }
        return engine.siteKeys().isNotEmpty()
    }

    /** 类加载边界：三套运行时的 ClassLoader 必须能说清，不能糊成一句「都在一个进程里」。 */
    private fun logIsolation(engine: CatVodEngine) {
        fun loaderOf(name: String): String = try {
            // boot classpath 上的类 classLoader 为 null，如实打 null 而不是编一个
            Class.forName(name, false, javaClass.classLoader).classLoader?.toString() ?: "bootstrap(null)"
        } catch (error: Throwable) {
            "MISSING(${error.javaClass.simpleName})"
        }
        Log.i(TAG, "ISOLATION CatVodEngine=${CatVodEngine::class.java.classLoader}")
        Log.i(TAG, "ISOLATION kernelSpider=${loaderOf("com.github.catvod.crawler.Spider")}")
        Log.i(TAG, "ISOLATION quickjsSpider=${loaderOf("com.fongmi.quickjs.crawler.Spider")}")
        Log.i(TAG, "ISOLATION oldQuickJs=${loaderOf("com.quickjs.QuickJS")}")
        Log.i(TAG, "ISOLATION okhttp=${loaderOf("com.github.catvod.net.OkHttp")}")
    }

    private fun specOf(engine: CatVodEngine, key: String) = SiteSpec(
        key = key,
        name = engine.nameOf(key),
        api = engine.apiOf(key),
        ext = "",
        kind = SiteKind.VOD,
    )

    private fun fiveExits(label: String, key: String, engine: CatVodEngine) {
        val bridge = LegacyBridgeImpl(engine)
        val spec = specOf(engine, key)
        Log.i(TAG, "[$label] api=${spec.api} name=${spec.name}")

        val t0 = System.currentTimeMillis()
        val supported = try {
            bridge.supports(spec)
        } catch (error: Throwable) {
            Log.e(TAG, "[$label] supports FAIL ${error.javaClass.simpleName}: ${error.message}")
            false
        }
        Log.i(TAG, "[$label] supports=$supported")

        // 首页
        val home = timed(label, "home") { bridge.home(key) }
        Log.i(TAG, "[$label] home n=${home?.size ?: -1}" + (home?.firstOrNull()?.let { " first=${it.name} id=${it.vodId}" } ?: ""))
        // 类加载边界：站点实例到底挂在哪个 ClassLoader（内核类 vs 订阅 jar 的 DexClassLoader）
        Log.i(TAG, "[$label] spiderLoader=${engine.spiderLoaderOf(key)}")

        // 分类：tid 取首页 class[0].type_id，没有就试 "1"
        val tid = try {
            JSONObject(engine.home(key)).optJSONArray("class")?.optJSONObject(0)?.optString("type_id").orEmpty()
        } catch (error: Throwable) {
            ""
        }.ifBlank { "1" }
        val cat = timed(label, "category") { bridge.category(key, tid, "1", false, emptyMap()) }
        Log.i(TAG, "[$label] category tid=$tid n=${cat?.size ?: -1}")

        // 详情 + 播放：取首页/分类第一个 id
        val vodId = home?.firstOrNull()?.vodId ?: cat?.firstOrNull()?.vodId
        if (vodId.isNullOrBlank()) {
            Log.w(TAG, "[$label] detail SKIP 无可用 vod_id（首页与分类都为空）")
            // 搜索引擎仍可单独验证
            val s = timed(label, "search") { bridge.search(key, "爱情", false, "1") }
            Log.i(TAG, "[$label] search n=${s?.size ?: -1}" + (s?.firstOrNull()?.let { " first=${it.name}" } ?: ""))
            bridge.close()
            Log.i(TAG, "[$label] total=${System.currentTimeMillis() - t0}ms calls=${bridge.callCount()}")
            return
        }

        val detail = timed(label, "detail") { bridge.detail(key, vodId) }
        Log.i(TAG, "[$label] detail name=${detail?.name} groups=${detail?.groups?.size ?: -1} eps=${detail?.groups?.sumOf { it.episodes.size } ?: -1}")

        val group = detail?.groups?.firstOrNull { it.episodes.isNotEmpty() }
        val episode = group?.episodes?.firstOrNull()
        if (detail != null) {
            playFirstUsable(label, key, detail.groups, bridge)
        } else {
            Log.w(TAG, "[$label] play SKIP 详情为空")
        }
        if (group != null && episode != null) {
            Log.i(TAG, "[$label] play-first-group flag=${group.flag} urlLen=${episode.url.length}")
        }

        val search = timed(label, "search") { bridge.search(key, "爱情", false, "1") }
        Log.i(TAG, "[$label] search n=${search?.size ?: -1}" + (search?.firstOrNull()?.let { " first=${it.name}" } ?: ""))

        bridge.close()
        Log.i(TAG, "[$label] total=${System.currentTimeMillis() - t0}ms calls=${bridge.callCount()}")
    }

    /**
     * 逐条线路试播放：网盘线路（`轉存…` / 夸克分享）在旧架构里由 `pan_play.dart` 走专用转存链路，
     * spider 的 playerContent 会直接抛错——所以这里按线路顺序试，记录每条线路的真实结果，
     * 只要能拿到一条可播地址就算 play 出口通，并写清是哪条线路。
     */
    private fun playFirstUsable(label: String, key: String, groups: List<com.m3catvod.adapter.EpisodeGroup>, bridge: LegacyBridgeImpl) {
        var attempts = 0
        for (group in groups) {
            val episode = group.episodes.firstOrNull() ?: continue
            if (attempts >= 3) break
            attempts++
            val started = System.currentTimeMillis()
            try {
                val play = bridge.play(key, group.flag, episode.url, emptyList())
                val host = play?.url?.let { u -> runCatching { java.net.URI(u).host }.getOrNull() } ?: "-"
                Log.i(
                    TAG,
                    "[$label] play OK ${System.currentTimeMillis() - started}ms flag=${group.flag} " +
                        "parse=${play?.parse} urlLen=${play?.url?.length ?: -1} host=$host headers=${play?.headers?.size ?: -1}",
                )
                return
            } catch (error: Throwable) {
                var cause: Throwable = error
                while (cause.cause != null && cause.cause !== cause) cause = cause.cause!!
                Log.w(
                    TAG,
                    "[$label] play FAIL flag=${group.flag} ${System.currentTimeMillis() - started}ms " +
                        "${error.javaClass.simpleName}: ${cause.message ?: cause.javaClass.simpleName}",
                )
            }
        }
        Log.e(TAG, "[$label] play none-usable 试过 $attempts 条线路")
    }

    /** 关掉后必须拒绝调用；重复 close 必须幂等。 */
    private fun lifecycle(engine: CatVodEngine, key: String?) {
        if (key.isNullOrBlank()) {
            Log.w(TAG, "LIFECYCLE SKIP 没有目标站点")
            return
        }
        val bridge = LegacyBridgeImpl(engine)
        val spec = specOf(engine, key)
        Log.i(TAG, "LIFECYCLE supports(before)=${bridge.supports(spec)}")
        bridge.close()
        Log.i(TAG, "LIFECYCLE supports(after)=${bridge.supports(spec)} closed=${bridge.isClosed()}")
        val rejected = try {
            bridge.home(key)
            false
        } catch (error: IllegalStateException) {
            Log.i(TAG, "LIFECYCLE home-after-close rejected: ${error.message}")
            true
        } catch (error: Throwable) {
            Log.e(TAG, "LIFECYCLE home-after-close 非预期异常 ${error.javaClass.simpleName}: ${error.message}")
            false
        }
        bridge.close()
        Log.i(TAG, if (rejected) "LIFECYCLE PASS double-close-idempotent=true" else "LIFECYCLE FAIL 关闭后仍可调用")
    }

    /** 同一 Legacy 引擎被两条线程同时打，必须都拿到数据且不互相踩。 */
    private fun concurrency(engine: CatVodEngine, key: String?) {
        if (key.isNullOrBlank()) {
            Log.w(TAG, "CONCURRENCY SKIP 没有目标站点")
            return
        }
        val bridge = LegacyBridgeImpl(engine)
        val latch = CountDownLatch(2)
        val counts = arrayOf(-1, -1)
        val errors = arrayOfNulls<String>(2)
        val start = System.currentTimeMillis()
        repeat(2) { index ->
            Thread {
                try {
                    counts[index] = bridge.home(key).size
                } catch (error: Throwable) {
                    errors[index] = "${error.javaClass.simpleName}: ${error.message}"
                } finally {
                    latch.countDown()
                }
            }.also { it.name = "legacy-probe-$index" }.start()
        }
        latch.await(60, TimeUnit.SECONDS)
        val elapsed = System.currentTimeMillis() - start
        val pass = counts.all { it > 0 } && errors.all { it == null }
        Log.i(
            TAG,
            "CONCURRENCY ${if (pass) "PASS" else "FAIL"} counts=${counts.joinToString(",")} " +
                "errors=${errors.joinToString("|") { it ?: "-" }} elapsed=${elapsed}ms closed=${bridge.isClosed()}",
        )
        bridge.close()
    }

    private inline fun <T> timed(label: String, what: String, block: () -> T): T? {
        val started = System.currentTimeMillis()
        return try {
            val value = block()
            Log.i(TAG, "[$label] $what ${System.currentTimeMillis() - started}ms ok")
            value
        } catch (error: Throwable) {
            var cause: Throwable = error
            while (cause.cause != null && cause.cause !== cause) cause = cause.cause!!
            Log.e(
                TAG,
                "[$label] $what ${System.currentTimeMillis() - started}ms FAIL " +
                    "${error.javaClass.simpleName}: ${cause.message ?: cause.javaClass.simpleName}",
            )
            null
        }
    }
}
