package com.fongmi.vod.loader

import android.content.Context
import android.util.Log
import com.fongmi.vod.SiteDef
import com.fongmi.vod.bean.FlagBean
import com.github.catvod.Runtime
import com.github.catvod.crawler.Spider
import com.github.catvod.runtime.QuickJsRuntime
import com.github.catvod.utils.RuntimeModule
import com.fongmi.quickjs.host.Host
import dalvik.system.DexClassLoader
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * 站点加载器：上游 `com.fongmi.android.tv.api.loader.{BaseLoader,JarLoader,JsLoader,SpiderLoader}`
 * 的最小移植。
 *
 * 上游语义（逐条对应）：
 * - `BaseLoader.isJs(api)` = `api.contains(".js")`；`isCsp(api)` = `api.startsWith("csp_")`；
 *   另有 `isPy(".py")` / `isNode("node:")` —— 本阶段不实现 py/node，显式抛异常（不伪装成功）。
 * - `JarLoader.getSpider`：jar 落盘→只读→`DexClassLoader`→`com.github.catvod.spider.<name>` 反射。
 * - `JsLoader.getSpider`：`RuntimeModule.QUICKJS.require()` 后用 wrapper 的 `session.spider(url, ext)`。
 * - `SpiderLoader`：`spiders` 缓存 + `closed` 标记 + `destroy()/close()` + 会话释放。
 *
 * 与上游的差异（登记在 PATCHES.md）：
 * - 不读 Room/`VodConfig`，站点由调用方传 `SiteDef`；
 * - 不做 jar 的 md5 校验与 `.jar` 解包缓存目录复用（改用 URL hash 文件名 + 只读）；
 * - 不接 `Proxy`（播放器的 `proxy://` 代理由播放器适配阶段处理）。
 */
class SiteLoader(private val context: Context, private val rootJar: String? = null) {

    private companion object {
        const val TAG = "M3KernelVod"
        const val SPIDER_PKG = "com.github.catvod.spider."
        const val JAR_DIR = "kernel-vod-jars"
    }

    private val spiders = LinkedHashMap<String, Spider>()
    private val sessions = ArrayList<QuickJsRuntime.Session>()
    private var closed = false

    init {
        runCatching { Runtime.set(context) }
            .onFailure { Log.w(TAG, "Runtime.set failed: ${it.javaClass.simpleName}: ${it.message}") }
    }

    @Synchronized
    fun spiderOf(site: SiteDef): Spider {
        check(!closed) { "SiteLoader 已关闭" }
        spiders[site.key]?.let { return it }
        val spider = when {
            isCsp(site.api) -> jarSpider(site)
            isJs(site.api) -> jsSpider(site)
            isPy(site.api) -> throw UnsupportedOperationException("python 加载器未实现: ${site.api}")
            isNode(site.api) -> throw UnsupportedOperationException("node 加载器未实现: ${site.api}")
            else -> builtinSpider(site)
        }
        spider.siteKey = site.key
        spider.init(context, site.ext)
        spiders[site.key] = spider
        Log.i(TAG, "spider ready key=${site.key} api=${site.api} class=${spider.javaClass.name}")
        return spider
    }

    fun isLoaded(key: String): Boolean = spiders.containsKey(key)

    fun loadedCount(): Int = spiders.size

    // ------------------------------------------------------------------ kinds

    fun isCsp(api: String): Boolean = api.startsWith("csp_")

    fun isJs(api: String): Boolean = api.contains(".js")

    fun isPy(api: String): Boolean = api.contains(".py")

    fun isNode(api: String): Boolean = api.startsWith("node:")

    // ------------------------------------------------------------------ jar

    private fun jarSpider(site: SiteDef): Spider {
        val jarUrl = site.jar?.takeIf { it.isNotBlank() } ?: rootJar
        require(!jarUrl.isNullOrBlank()) { "站点 ${site.key} 需要 jar，但配置里没有 spider/jar 字段" }
        val jar = ensureJar(jarUrl)
        val loader = DexClassLoader(jar.absolutePath, dexOut().absolutePath, null, javaClass.classLoader ?: ClassLoader.getSystemClassLoader())
        val name = site.api.substringAfter("csp_")
        // false：不触发静态初始化。加固壳的 static 块会调私有 native 守卫，
        // 在 forName 阶段初始化只会把真实原因（JNI 拒绝）掩盖成 ClassNotFoundException。
        val failures = ArrayList<String>(3)
        for (candidate in listOf(SPIDER_PKG + name, name, site.api)) {
            try {
                val clazz = Class.forName(candidate, false, loader)
                val instance = clazz.getDeclaredConstructor().newInstance()
                if (instance !is Spider) throw IllegalStateException("$candidate 不是 Spider 子类")
                Log.i(TAG, "jar spider class=$candidate jar=${jar.name}")
                return instance
            } catch (t: Throwable) {
                failures += "$candidate=${t.javaClass.simpleName}(${t.message.orEmpty().take(80)})"
            }
        }
        throw IllegalStateException("jar 里没有可用的 Spider 类 $name：${failures.joinToString("; ")}")
    }

    private fun ensureJar(location: String): File {
        // TVBox 的写法是 `<url>;md5;<hash>`，也可能再跟 `;` 分隔的额外字段。
        val (base, expected) = splitMd5(location)
        // 本机已有文件的直接加载（用于内核自检内置 jar：/data/…/files/kernel-vod-jars/xxx.jar）。
        if (!base.startsWith("http", true)) {
            val local = File(base)
            require(local.exists() && local.length() > 0) { "jar 不存在或为空: $base" }
            if (expected != null && !md5Equals(local.readBytes(), expected)) {
                throw IllegalStateException("jar md5 校验失败: ${local.name} 期望 $expected 实际 ${md5Hex(local.readBytes())}")
            }
            if (local.canWrite()) local.setReadOnly()
            return local
        }
        val dir = File(context.filesDir, JAR_DIR).apply { mkdirs() }
        val safe = base.substringAfterLast('/').substringBefore('?').ifBlank { "spider.jar" }
        val out = File(dir, base.hashCode().toString(16) + "-" + safe)
        if (out.exists() && out.length() > 0) {
            // 缓存也要校验：远端换了 jar 而本地还是旧的，会以「类找不到」的形式掩盖真实原因。
            if (expected == null || md5Equals(out.readBytes(), expected)) return out
            Log.w(TAG, "jar md5 mismatch, redownload ${out.name}")
            out.setWritable(true)
            out.delete()
        }
        val bytes = httpGet(base)
        if (expected != null && !md5Equals(bytes, expected)) {
            throw IllegalStateException("jar md5 校验失败: ${safe} 期望 $expected 实际 ${md5Hex(bytes)}")
        }
        out.writeBytes(bytes)
        // targetSdk 34+ 起 DexClassLoader 拒绝「可写」dex，必须只读。
        out.setReadOnly()
        Log.i(TAG, "jar downloaded ${out.name} ${bytes.size} bytes readOnly=${!out.canWrite()} md5=${expected ?: "-"}")
        return out
    }

    /** `<url>;md5;<hash>` → (url, hash)；没有 md5 段时 hash 为 null。 */
    private fun splitMd5(location: String): Pair<String, String?> {
        val idx = location.indexOf(";md5;", ignoreCase = true)
        if (idx < 0) return location to null
        val base = location.substring(0, idx)
        val hash = location.substring(idx + 5).substringBefore(';').substringBefore('?').trim()
        return base to hash.ifBlank { null }
    }

    private fun md5Equals(bytes: ByteArray, expected: String): Boolean =
            md5Hex(bytes).equals(expected, ignoreCase = true)

    private fun md5Hex(bytes: ByteArray): String {
        val digest = java.security.MessageDigest.getInstance("MD5").digest(bytes)
        val hex = StringBuilder(digest.size * 2)
        for (b in digest) hex.append(String.format("%02x", b))
        return hex.toString()
    }

    // ------------------------------------------------------------------ js

    private fun jsSpider(site: SiteDef): Spider {
        // 不落盘：drpy2 之类是多文件模块，`Module.normalize` 用 api 作基准解析 ./x.js，
        // 落成本地文件后相对 import 会变成 /data/… 而 Module.read 只认 http(s)/assets://。
        val target = if (site.api.startsWith("http", true) || site.api.startsWith("assets://")) {
            site.api
        } else {
            materialize(site.api)
        }
        Log.i(TAG, "js spider module=${safeUrl(target)}")
        val runtime = RuntimeModule.QUICKJS.entry(QuickJsRuntime::class.java)
        val session = runtime.session()
        sessions += session
        return session.spider(target, null, Host.NONE)
    }

    private fun materialize(api: String): String {
        val dir = File(context.filesDir, "kernel-vod-js").apply { mkdirs() }
        val out = File(dir, api.substringAfterLast('/').ifBlank { "spider.js" })
        if (!out.exists() || out.length() == 0L) out.writeBytes(httpGet(api))
        return out.absolutePath
    }

    // ------------------------------------------------------------------ builtin

    private fun builtinSpider(site: SiteDef): Spider {
        val candidates = listOf(SPIDER_PKG + site.api, site.api)
        for (name in candidates) {
            runCatching {
                val clazz = Class.forName(name, false, javaClass.classLoader)
                val instance = clazz.getDeclaredConstructor().newInstance()
                if (instance is Spider) return instance
            }
        }
        throw UnsupportedOperationException("内置类站点未实现: ${site.api}")
    }

    // ------------------------------------------------------------------ util

    private fun dexOut(): File = File(context.codeCacheDir, "kernel-vod-dex").apply { mkdirs() }

    private fun safeUrl(url: String): String = runCatching {
        val u = java.net.URI(url)
        "${u.scheme}://${u.host}/${u.path.substringAfterLast('/')}"
    }.getOrDefault(url.substringAfterLast('/'))

    private fun httpGet(url: String): ByteArray {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.connectTimeout = 15000
        conn.readTimeout = 30000
        conn.instanceFollowRedirects = true
        conn.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 13) M3CatVod")
        try {
            val code = conn.responseCode
            require(code in 200..299) { "HTTP $code: $url" }
            return conn.inputStream.readBytes()
        } finally {
            conn.disconnect()
        }
    }

    /** 上游 `SpiderLoader.destroySpider` + `JsLoader` 会话释放。 */
    @Synchronized
    fun close() {
        if (closed) return
        closed = true
        spiders.values.forEach { spider ->
            runCatching { spider.destroy() }
                .onFailure { Log.w(TAG, "destroy failed: ${it.javaClass.simpleName}: ${it.message}") }
            runCatching { spider.close() }
                .onFailure { Log.w(TAG, "close failed: ${it.javaClass.simpleName}: ${it.message}") }
        }
        spiders.clear()
        sessions.forEach { session ->
            runCatching { session.clear() }
                .onFailure { Log.w(TAG, "session.clear failed: ${it.javaClass.simpleName}: ${it.message}") }
        }
        sessions.clear()
        Log.i(TAG, "loader closed")
    }

    /** 供诊断：线路数量（不暴露 Spider）。 */
    fun flagsOf(site: SiteDef): List<FlagBean> = emptyList()
}
