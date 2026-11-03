package com.m3catvod.legacy

import com.m3catvod.adapter.Episode
import com.m3catvod.adapter.EpisodeGroup
import com.m3catvod.adapter.LegacyBridge
import com.m3catvod.adapter.PlaySpec
import com.m3catvod.adapter.SiteSpec
import com.m3catvod.adapter.VodDetail
import com.m3catvod.adapter.VodItem
import com.m3catvod.adapter.DtoMapper
import com.m3catvod.catvod.CatVodEngine
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicInteger

/**
 * P2/S6-2：Legacy 轨道的最小真实实现。
 *
 * 边界（与 S5 决策 C 一致）：
 * - 只经现有 [CatVodEngine] 调用旧运行环境（含 gao/fallback jar 与别名机制）；
 * - 对外只吐适配层 DTO，Spider 实例、DexClassLoader、config JSON 都不外泄；
 * - 不反向依赖 `:kernel` / `:kernel-quickjs` 的任何类型——本文件只 import 适配层与旧引擎，
 *   FongMi 内核也就无从依赖 Guard 私有运行时；
 * - 生命周期：引擎是进程级单例（App 启动时 init + setConfig 一次），因此 [close] 只关掉
 *   「这条桥」并拒绝后续调用，**不** destroyAll 掉 UI 还在用的引擎；
 * - 失败一律抛异常，不返回空列表假装成功（S5 里 `UnavailableLegacyBridge` 的教训）。
 */
class LegacyBridgeImpl(
    private val engine: CatVodEngine = CatVodEngine.get(),
) : LegacyBridge {

    companion object {
        private const val TAG = "LEGACYBRIDGE"
    }

    /** 只有这些 api 形态由旧加载器负责（与 CatVodEngine.create 的分发分支一致）。 */
    private fun loadableByEngine(api: String): Boolean {
        val a = api.trim()
        return a.startsWith("csp_") || a.endsWith(".js") || a.startsWith("js:") || a.startsWith("js_")
    }

    @Volatile
    private var closed = false

    private val calls = AtomicInteger(0)

    /** 已发生的出口调用次数（诊断用，不参与业务）。 */
    fun callCount(): Int = calls.get()

    fun isClosed(): Boolean = closed

    override fun supports(spec: SiteSpec): Boolean =
        !closed && engine.hasSite(spec.key) && loadableByEngine(spec.api)

    override fun home(key: String): List<VodItem> = guard("home($key)") {
        DtoMapper.items(JSONObject(engine.home(key)).optJSONArray("list"))
    }

    override fun category(
        key: String,
        tid: String,
        page: String,
        filter: Boolean,
        extend: Map<String, String>,
    ): List<VodItem> = guard("category($key,tid=$tid)") {
        val raw = engine.category(key, tid, page, filter, HashMap(extend))
        DtoMapper.items(JSONObject(raw).optJSONArray("list"))
    }

    override fun search(key: String, keyword: String, quick: Boolean, page: String): List<VodItem> =
        guard("search($key,$keyword)") {
            // 旧引擎的 search 只吃 (key, keyword, quick)，page 由内核自己翻页
            DtoMapper.items(JSONObject(engine.search(key, keyword, quick)).optJSONArray("list"))
        }

    override fun detail(key: String, vodId: String): VodDetail? = guard("detail($key,$vodId)") {
        val raw = engine.detail(key, listOf(vodId))
        val o = JSONObject(raw).optJSONArray("list")?.optJSONObject(0) ?: return@guard null
        VodDetail(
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
            groups = groups(o.optString("vod_play_from"), o.optString("vod_play_url")),
        )
    }

    override fun play(
        key: String,
        flag: String,
        episodeUrl: String,
        vipFlags: List<String>,
    ): PlaySpec? = guard("play($key,$flag)") {
        val raw = engine.player(key, flag, episodeUrl, vipFlags)
        val o = JSONObject(raw)
        if (o.length() == 0) null else DtoMapper.playSpec(o)
    }

    override fun close() {
        closed = true
    }

    /** 统一入口：关掉后拒绝调用；异常原样抛出（不吞、不改写成空数据）。 */
    private inline fun <T> guard(what: String, block: () -> T): T {
        if (closed) throw IllegalStateException("LegacyBridge 已关闭，拒绝调用 $what")
        calls.incrementAndGet()
        return block()
    }

    /**
     * `vod_play_from` / `vod_play_url` → 线路分组。
     * 与 `FongMiKernelFacade` 保持同一套切分规则（`$$$` 分线、`#` 分集、`$` 分名与地址），
     * 双轨结果才能逐字段对照。
     */
    private fun groups(from: String, url: String): List<EpisodeGroup> {
        if (url.isBlank()) return emptyList()
        val flags = if (from.isBlank()) emptyList() else from.split("$$$")
        val lines = url.split("$$$")
        val out = ArrayList<EpisodeGroup>(lines.size)
        lines.forEachIndexed { index, line ->
            if (line.isBlank()) return@forEachIndexed
            val episodes = line.split("#").mapNotNull { entry ->
                if (entry.isBlank()) return@mapNotNull null
                val sep = entry.indexOf('$')
                if (sep <= 0) Episode(entry.trim(), entry.trim())
                else Episode(entry.substring(0, sep).trim(), entry.substring(sep + 1).trim())
            }
            val flag = flags.getOrNull(index)?.trim().orEmpty()
            out.add(EpisodeGroup(flag = flag, label = flag.ifBlank { "线路${index + 1}" }, episodes = episodes))
        }
        return out
    }
}
