package com.m3catvod.adapter

import android.content.Context
import android.util.Log
import com.fongmi.vod.SiteDef
import com.fongmi.vod.api.VodApi
import com.fongmi.vod.bean.FlagBean
import com.fongmi.vod.bean.VodBean
import com.fongmi.vod.loader.SiteLoader
import org.json.JSONObject
import java.io.File

/**
 * [KernelFacade] 的 FongMi 语义实现。
 *
 * **P2 S10 起这层只剩 DTO 映射**：业务逻辑（站点分派、jar/js 加载、`vod_play_from` 切分、
 * 播放结果装配、spider 生命周期）全部在 `:kernel-vod`，与上游 `SiteApi` / `*Loader` 一一对应。
 * S7 审计批评过「adapter 在重写 L2」——这里不再重复实现，任何上游 loader 修复只要同步到
 * `:kernel-vod` 即可，不需要动适配层。
 *
 * 仍然刻意不做的：
 * - M3 订阅里的 `csp_*Guard` 加固站点需要 M3 私有 `gao.jar` / `fallback.jar` 兜底，本实现不做；
 * - python / node 加载器未移植，显式抛 `UnsupportedOperationException`；
 * - 直连型 Maccms（type 0/1）未移植，同样显式抛异常。
 */
class FongMiKernelFacade(private val context: Context) : KernelFacade {

    private companion object {
        const val TAG = "M3Kernel"
    }

    private val sites = LinkedHashMap<String, SiteDef>()
    /** 同一次 loadConfig 内复用 HOME 结果：分类 id 与首页列表来自同一个返回体，不重复打点。 */
    private val homeCache = HashMap<String, com.fongmi.vod.bean.ResultBean>()
    private var rootSpider: String? = null
    private var loader: SiteLoader? = null
    private var api: VodApi? = null
    private var closed = false
    private var lastError = ""

    // ---------------------------------------------------------------- config

    override fun loadConfig(configJson: String): List<SiteSpec> {
        val root = try {
            JSONObject(configJson)
        } catch (t: Throwable) {
            lastError = "config 不是合法 JSON: ${t.message}"
            Log.e(TAG, lastError)
            return emptyList()
        }
        rootSpider = root.optString("spider").takeIf { it.isNotBlank() }
        val specs = DtoMapper.sites(root)
        sites.clear()
        homeCache.clear()
        specs.forEach { spec ->
            sites[spec.key] = SiteDef(
                key = spec.key,
                name = spec.name,
                api = spec.api,
                ext = spec.ext,
                jar = spec.jar,
                // 订阅里的 VOD 站点都是 spider 形态（csp_ 或 *.js）；直连形态未移植，交给 VodApi 显式报错。
                type = 3,
                header = emptyMap(),
                searchable = spec.searchable,
                filter = spec.filterable,
            )
        }
        loader?.close()
        val newLoader = SiteLoader(context, rootSpider)
        loader = newLoader
        api = VodApi(newLoader)
        closed = false
        Log.i(TAG, "loadConfig sites=${sites.size} spider=${rootSpider?.let { "yes" } ?: "none"}")
        return specs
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

    // ---------------------------------------------------------------- queries

    private fun siteOf(key: String): SiteDef =
        sites[key] ?: throw IllegalArgumentException("站点未在配置中: $key")

    private fun apiOrThrow(): VodApi {
        check(!closed) { "facade 已关闭" }
        return api ?: throw IllegalStateException("尚未 loadConfig")
    }

    /** HOME 结果复用：分类 id 与首页列表出自同一个返回体，不在分类页再打一次站点。 */
    private fun homeResult(key: String): com.fongmi.vod.bean.ResultBean {
        homeCache[key]?.let { return it }
        val result = apiOrThrow().home(siteOf(key))
        homeCache[key] = result
        return result
    }

    override fun home(key: String): List<VodItem> = homeResult(key).list.map { item(it) }

    override fun classes(key: String): List<SiteClass> =
        homeResult(key).classes.map { SiteClass(typeId = it.typeId, typeName = it.typeName) }

    override fun category(
        key: String,
        tid: String,
        page: String,
        filter: Boolean,
        extend: Map<String, String>,
    ): List<VodItem> = apiOrThrow().category(siteOf(key), tid, page, filter, extend).list.map { item(it) }

    override fun search(key: String, keyword: String, quick: Boolean, page: String): List<VodItem> =
        apiOrThrow().search(siteOf(key), keyword, quick, page).list.map { item(it) }

    override fun detail(key: String, vodId: String): VodDetail? {
        val vod = apiOrThrow().detail(siteOf(key), vodId).vod
        if (vod.id.isBlank() && vod.name.isBlank()) return null
        return VodDetail(
            vodId = vod.id,
            name = vod.name,
            pic = vod.pic,
            content = vod.content,
            year = vod.year,
            area = vod.area,
            typeName = vod.typeName,
            remarks = vod.remarks,
            director = vod.director,
            actor = vod.actor,
            groups = vod.flags.map { group(it) },
        )
    }

    override fun play(key: String, flag: String, episodeUrl: String, vipFlags: List<String>): PlaySpec? {
        val result = apiOrThrow().play(siteOf(key), flag, episodeUrl, vipFlags)
        if (result.parse == 0 && result.url.isBlank()) return null
        return PlaySpec(
            parse = result.parse,
            url = result.url,
            headers = result.headers,
            flag = result.flag,
            jx = 0,
            message = "",
        )
    }

    private fun item(v: VodBean): VodItem =
        VodItem(vodId = v.id, name = v.name, pic = v.pic, remarks = v.remarks)

    private fun group(f: FlagBean): EpisodeGroup = EpisodeGroup(
        flag = f.flag,
        label = f.displayName(),
        episodes = f.episodes.map { Episode(name = it.name, url = it.url) },
    )

    // ---------------------------------------------------------------- teardown

    override fun close() {
        if (closed) return
        closed = true
        homeCache.clear()
        loader?.close()
        loader = null
        api = null
        Log.i(TAG, "closed")
    }

    // ---------------------------------------------------------------- diagnostics

    /** 最近一次 loadConfig 之后的五出口调用观测（供探针打印真实数据与耗时）。 */
    fun traces(): List<VodApi.Trace> = api?.traces().orEmpty()

    fun clearTraces() = api?.clearTraces()

    /** 暴露给诊断：当前 jar 文件（不对外暴露内核类型）。 */
    fun jarFiles(): List<String> =
        File(context.filesDir, "kernel-vod-jars").listFiles()?.map { it.name } ?: emptyList()

    /** 供 S5 影子调用统计：已加载 spider 数量。 */
    fun loadedCount(): Int = loader?.loadedCount() ?: 0
}
