package com.m3catvod.adapter

import android.content.Context
import android.util.Log
import dalvik.system.DexClassLoader
import com.github.catvod.Runtime
import com.github.catvod.crawler.Spider
import com.github.catvod.runtime.QuickJsRuntime
import com.github.catvod.utils.RuntimeModule
import com.fongmi.quickjs.host.Host
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.ZipFile

/**
 * [KernelFacade] 的 FongMi 语义实现。
 *
 * 与 `com.m3catvod.catvod.CatVodEngine`（旧内核加载器，Legacy）刻意分开：
 * - 这里只依赖 `:kernel` / `:kernel-quickjs`，不引用 `android/catvod` 下任何类；
 * - 加载语义按 FongMi 上游：`csp_` → jar 类名、`.js` → QuickJS、jar 来自 config 的 `spider` 或站点 `jar` 字段；
 * - 不实现 python / node（`:kernel` 里只有运行时接口，缺运行模块安装链路），显式抛异常而不是假装成功。
 *
 * 已知限制（写进 P2 S5 报告）：
 * - M3 订阅里的 `csp_*Guard` 加固站点需要 M3 私有 `gao.jar` / `fallback.jar` 兜底，本实现**不做**该兜底；
 * - 因此这类站点在本实现下预期加载失败，属于待 S6 决策的差异项，不是隐藏的错误。
 */
class FongMiKernelFacade(private val context: Context) : KernelFacade {

    private companion object {
        const val TAG = "M3Kernel"
        const val JAR_DIR = "kernel-jars"
        const val JS_DIR = "kernel-js"
        const val SPIDER_PKG = "com.github.catvod.spider."
    }

    private val sites = LinkedHashMap<String, SiteSpec>()
    private val spiders = HashMap<String, Spider>()
    private val sessions = ArrayList<QuickJsRuntime.Session>()
    private var rootSpiderUrl: String = ""
    private var lastError: String = ""
    private var closed = false

    init {
        try {
            Runtime.set(context)
        } catch (t: Throwable) {
            lastError = "Runtime.set failed: ${t.javaClass.simpleName}: ${t.message}"
            Log.e(TAG, lastError)
        }
    }

    // ---------------------------------------------------------------- config

    override fun loadConfig(configJson: String): List<SiteSpec> {
        val root = try {
            JSONObject(configJson)
        } catch (t: Throwable) {
            lastError = "config 不是合法 JSON: ${t.message}"
            return emptyList()
        }
        rootSpiderUrl = root.optString("spider")
        val list = DtoMapper.sites(root)
        sites.clear()
        list.forEach { sites[it.key] = it }
        Log.i(TAG, "loadConfig sites=${sites.size} spider=${if (rootSpiderUrl.isNotBlank()) "yes" else "none"}")
        return list
    }

    override fun state(): KernelState {
        val probe = quickJsProbe()
        return KernelState(
            ready = !closed && lastError.isBlank(),
            javaRuntime = System.getProperty("java.vm.version").orEmpty(),
            quickJsAvailable = probe == null,
            quickJsDetail = probe.orEmpty(),
            siteCount = sites.size,
            lastError = lastError,
        )
    }

    override fun quickJsProbe(): String? = QuickJsProbe.run()

    // ---------------------------------------------------------------- loading

    private fun specOf(key: String): SiteSpec =
        sites[key] ?: throw IllegalArgumentException("站点未在配置中: $key")

    @Synchronized
    private fun spiderOf(key: String): Spider {
        check(!closed) { "facade 已关闭" }
        spiders[key]?.let { return it }
        val spec = specOf(key)
        val spider = when (SiteCompat.loaderOf(spec.api)) {
            SiteCompat.Loader.JAR -> jarSpider(spec)
            SiteCompat.Loader.QUICK_JS -> jsSpider(spec)
            SiteCompat.Loader.PYTHON, SiteCompat.Loader.NODE ->
                throw UnsupportedOperationException("加载器未实现: ${spec.api}")
            SiteCompat.Loader.BUILTIN -> throw UnsupportedOperationException("内置类站点未实现: ${spec.api}")
        }
        spider.siteKey = key
        spider.init(context, spec.ext)
        spiders[key] = spider
        Log.i(TAG, "spider ready key=$key api=${spec.api} class=${spider.javaClass.name}")
        return spider
    }

    private fun jarSpider(spec: SiteSpec): Spider {
        val jarUrl = spec.jar?.takeIf { it.startsWith("http", true) } ?: rootSpiderUrl
        require(jarUrl.isNotBlank()) { "站点 ${spec.key} 需要 jar，但配置里没有 spider/jar 字段" }
        val jar = ensureJar(jarUrl)
        val loader = DexClassLoader(jar.absolutePath, dexOut().absolutePath, null, javaClass.classLoader)
        val wanted = SiteCompat.classNameOf(spec.api)
        val classNames = listOf(SPIDER_PKG + wanted, wanted, spec.api)
        val failures = mutableListOf<String>()
        for (name in classNames) {
            try {
                // false：不触发静态初始化；加固壳的静态块会调用私有 native 守卫，
                // 在这里初始化只会把真实原因（JNI 守卫拒绝）掩盖成 ClassNotFound。
                val clazz = Class.forName(name, false, loader)
                val instance = clazz.getDeclaredConstructor().newInstance()
                if (instance !is Spider) throw IllegalStateException("$name 不是 Spider 子类")
                Log.i(TAG, "jar spider class=$name jar=${jar.name}")
                return instance
            } catch (t: Throwable) {
                failures += "$name=${t.javaClass.simpleName}(${t.message.orEmpty().take(80)})"
            }
        }
        throw IllegalStateException("jar 里没有可用的 Spider 类 $wanted：${failures.joinToString("; ")}")
    }

    private fun jsSpider(spec: SiteSpec): Spider {
        // 远程 .js 必须原样把 URL 交给内核，不能先落盘：
        // drpy2 是多文件模块（./node-rsa.js、./pako.min.js、./模板.js、./gbk.js、./json5.js、./jinja.js），
        // Module.normalize 用 UriUtil.resolve(base, name) 以 api 为基准解析相对路径；
        // 一旦落成本地文件，相对 import 会变成 "/data/…/node-rsa.js"，
        // 而 Module.read 只认 http(s) 与 assets://，必然抛 Unsupported module URL。
        val target = if (spec.api.startsWith("http", true)) spec.api else materializeJs(spec.api)
        Log.i(TAG, "js spider module=${safeModule(target)}")
        // QuickJS 必须在运行模块（独立 APK）里跑：wrapper 的 native 只存在于模块，
        // 直接 new Loader() 会拿到 UnsatisfiedLinkError: QuickJS.create()。
        val runtime = RuntimeModule.QUICKJS.entry(QuickJsRuntime::class.java)
        val session = runtime.session()
        sessions += session
        return session.spider(target, null, Host.NONE)
    }

    /** 日志里只留 scheme://host/文件名，避免把带 token 的模块地址整条打出去。 */
    private fun safeModule(url: String): String = try {
        val u = java.net.URI(url)
        "${u.scheme}://${u.host}${u.path.substringAfterLast('/').let { "/$it" }}"
    } catch (t: Throwable) {
        url.substringAfterLast('/')
    }

    /** `api` 是 `http(s)://…/x.js` 时落盘；`assets://` / `file://` 原样返回。 */
    private fun materializeJs(api: String): String {
        if (!api.startsWith("http", true)) return api
        val dir = File(context.filesDir, JS_DIR).apply { mkdirs() }
        val out = File(dir, api.substringAfterLast('/').ifBlank { "spider.js" })
        if (out.exists() && out.length() > 0) return out.absolutePath
        out.writeBytes(httpGet(api))
        return out.absolutePath
    }

    /**
     * 下载并落盘 jar。
     *
     * targetSdk 34+ 起 DexClassLoader 拒绝加载「应用可写」的 dex（`Writable dex file`），
     * 因此下载后必须置只读（与 `CatVodEngine.sealReadOnly` 同款处理）。
     */
    private fun ensureJar(url: String): File {
        val dir = File(context.filesDir, JAR_DIR).apply { mkdirs() }
        val name = url.hashCode().toString(16) + "-" + url.substringAfterLast('/').substringBefore('?').ifBlank { "spider.jar" }
        val out = File(dir, name)
        if (out.exists() && out.length() > 0) return out
        val bytes = httpGet(url)
        out.writeBytes(bytes)
        out.setReadOnly()
        Log.i(TAG, "jar downloaded ${out.name} ${bytes.size} bytes readOnly=${!out.canWrite()}")
        return out
    }

    private fun dexOut(): File = File(context.codeCacheDir, "kernel-dex").apply { mkdirs() }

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

    // ---------------------------------------------------------------- queries

    override fun home(key: String): List<VodItem> {
        val json = spiderOf(key).homeContent(false)
        return parseList(json)
    }

    override fun category(key: String, tid: String, page: String, filter: Boolean, extend: Map<String, String>): List<VodItem> {
        val json = spiderOf(key).categoryContent(tid, page, filter, HashMap(extend))
        return parseList(json)
    }

    override fun search(key: String, keyword: String, quick: Boolean, page: String): List<VodItem> {
        val json = if (page.isBlank() || page == "1") {
            spiderOf(key).searchContent(keyword, quick)
        } else {
            spiderOf(key).searchContent(keyword, quick, page)
        }
        return parseList(json)
    }

    override fun detail(key: String, vodId: String): VodDetail? {
        val json = spiderOf(key).detailContent(listOf(vodId))
        val list = JSONObject(json).optJSONArray("list") ?: return null
        val o = list.optJSONObject(0) ?: return null
        return VodDetail(
            vodId = o.optString("vod_id"),
            name = o.optString("vod_name"),
            pic = o.optString("vod_pic"),
            content = o.optString("vod_content"),
            year = o.optString("vod_year"),
            area = o.optString("vod_area"),
            typeName = o.optString("vod_class"),
            remarks = o.optString("vod_remarks"),
            director = o.optString("vod_director"),
            actor = o.optString("vod_actor"),
            groups = episodes(o),
        )
    }

    /** `vod_play_from` 与 `vod_play_url` 都是 `$$$` 分线路、`#` 分集、`$` 分名与地址。 */
    private fun episodes(o: JSONObject): List<EpisodeGroup> {
        val from = o.optString("vod_play_from").split("$$$")
        val url = o.optString("vod_play_url").split("$$$")
        if (url.isEmpty() || url[0].isBlank()) return emptyList()
        val out = ArrayList<EpisodeGroup>(url.size)
        url.forEachIndexed { i, group ->
            val label = from.getOrNull(i)?.trim().orEmpty()
            val eps = group.split("#").mapNotNull { cell ->
                val name = cell.substringBefore('$').trim()
                val link = cell.substringAfter('$', "").trim()
                if (link.isBlank()) null else Episode(name, link)
            }
            if (eps.isNotEmpty()) out.add(EpisodeGroup(flag = label, label = label, episodes = eps))
        }
        return out
    }

    override fun play(key: String, flag: String, episodeUrl: String, vipFlags: List<String>): PlaySpec? {
        val json = spiderOf(key).playerContent(flag, episodeUrl, vipFlags)
        val o = JSONObject(json)
        if (o.optInt("parse", 0) == 0 && o.optString("url").isBlank()) return null
        return DtoMapper.playSpec(o)
    }

    private fun parseList(json: String?): List<VodItem> {
        if (json.isNullOrBlank()) return emptyList()
        val arr: JSONArray = try {
            JSONObject(json).optJSONArray("list") ?: return emptyList()
        } catch (t: Throwable) {
            lastError = "列表解析失败: ${t.javaClass.simpleName}: ${t.message}"
            return emptyList()
        }
        return DtoMapper.items(arr)
    }

    // ---------------------------------------------------------------- teardown

    @Synchronized
    override fun close() {
        if (closed) return
        closed = true
        spiders.values.forEach { spider ->
            try {
                spider.destroy()
            } catch (t: Throwable) {
                Log.w(TAG, "destroy failed: ${t.javaClass.simpleName}: ${t.message}")
            }
            try {
                spider.close()
            } catch (t: Throwable) {
                Log.w(TAG, "close failed: ${t.javaClass.simpleName}: ${t.message}")
            }
        }
        spiders.clear()
        sessions.forEach { session ->
            try {
                session.clear()
            } catch (t: Throwable) {
                Log.w(TAG, "session.clear failed: ${t.javaClass.simpleName}: ${t.message}")
            }
        }
        sessions.clear()
        Log.i(TAG, "closed")
    }

    /** 暴露给诊断：当前 jar 文件（不对外暴露内核类型）。 */
    fun jarFiles(): List<String> = File(context.filesDir, JAR_DIR).listFiles()?.map { it.name } ?: emptyList()

    /** 供 S5 影子调用统计：已加载 spider 数量。 */
    fun loadedCount(): Int = spiders.size

    @Suppress("unused")
    private fun zipEntries(file: File): Int = ZipFile(file).use { it.size() }
}
