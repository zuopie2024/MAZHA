package com.fongmi.vod.api

import android.util.Log
import com.fongmi.vod.SiteDef
import com.fongmi.vod.bean.ResultBean
import com.fongmi.vod.bean.VodBean
import com.fongmi.vod.loader.SiteLoader

/**
 * VOD 业务入口：上游 `com.fongmi.android.tv.api.SiteApi` 五个出口的最小移植。
 *
 * 上游签名 → 本模块签名：
 * - `homeContent(Site)` → [home]
 * - `categoryContent(String key,tid,page,filter,extend)` → [category]
 * - `searchContent(...)` → [search]
 * - `detailContent(String key,String id)` → [detail]（含上游 `result.getVod().setFlags()`）
 * - `playerContent(String key,flag,id)` → [play]（含上游 header/flag/key 回填）
 *
 * 刻意保留的“怪逻辑”：
 * 1. `home` 同时调 `homeContent(true)` 与 `homeVideoContent()`，video 列表非空时**覆盖** home 的 list
 *    （上游 SiteApi.java:88-95）。少调一次就会少掉部分站点的推荐位。
 * 2. `play` 里对播放结果再跑一次 `vod.setFlags()`（上游 SiteApi.java:232）——播放返回体常常原样带回
 *    `vod_play_from/vod_play_url`，上游靠这一步把线路补回来。
 * 3. `detail` 的 id 走 `listOf(id)`，不是字符串。
 *
 * 未移植（写进 PATCHES.md，属于播放器层或 App 层）：
 * - `Source.get().parse(...)` / `fetch(...)`（解析器与嗅探）
 * - `VodConfig` / `Site.recent()`（Room 站点持久化与最近使用）
 * - `fetchPic` / `setTypes` / `Trans`（图片补全、分类补全、繁简转换）
 */
class VodApi(
    private val loader: SiteLoader,
) {

    private companion object {
        const val TAG = "M3KernelVod"

        /** 原始返回留证的长度上限：够看清结构与首条记录，又不至于把整页数据塞进日志。 */
        const val SAMPLE_MAX = 420
    }

    /** 一次调用的观测结果：原始返回、长度、耗时、异常。审计要求“原始数据 + 耗时”可追溯。 */
    data class Trace(
        val stage: String,
        val key: String,
        val params: Map<String, String>,
        /** 站点原始返回的字符数（不是 DTO 数量）。 */
        val rawLen: Int,
        /** 原始返回开头 240 字，用于日志单行阅读。 */
        val rawHead: String,
        /** 原始返回片段，写进报告取证。 */
        val rawSample: String,
        val ms: Long,
        val ok: Boolean,
        val error: String = "",
    )

    private val traces = ArrayList<Trace>()

    fun traces(): List<Trace> = traces.toList()

    fun clearTraces() = traces.clear()

    fun home(site: SiteDef): ResultBean = traced("HOME", site.key, mapOf("type" to site.type.toString())) {
        val spider = loader.spiderOf(site)
        val home = runCatching { spider.homeContent(true) }.getOrDefault("")
        val video = runCatching { spider.homeVideoContent() }.getOrDefault("")
        val result = ResultBean.fromJson(home)
        val extra = ResultBean.fromJson(video).list
        val merged = if (extra.isNotEmpty()) result.copy(list = extra) else result
        merged to home
    }

    fun category(
        site: SiteDef,
        tid: String,
        page: String,
        filter: Boolean,
        extend: Map<String, String> = emptyMap(),
    ): ResultBean = traced(
        "CATEGORY", site.key,
        mapOf("tid" to tid, "page" to page, "filter" to filter.toString(), "extend" to extend.toString()),
    ) {
        val spider = loader.spiderOf(site)
        val json = spider.categoryContent(tid, page, filter, HashMap(extend))
        ResultBean.fromJson(json) to json
    }

    fun search(site: SiteDef, keyword: String, quick: Boolean, page: String = "1"): ResultBean = traced(
        "SEARCH", site.key, mapOf("keyword" to keyword, "quick" to quick.toString(), "page" to page),
    ) {
        val spider = loader.spiderOf(site)
        val json = if (page.isBlank() || page == "1") {
            spider.searchContent(keyword, quick)
        } else {
            spider.searchContent(keyword, quick, page)
        }
        ResultBean.fromJson(json) to json
    }

    fun detail(site: SiteDef, id: String): ResultBean = traced("DETAIL", site.key, mapOf("id" to id)) {
        val spider = loader.spiderOf(site)
        val json = spider.detailContent(listOf(id))
        val result = ResultBean.fromJson(json)
        // 上游 SiteApi.java:166 source.parse(result.getVod().setFlags())，解析器不在本阶段。
        result.copy(vod = result.vod.setFlags()) to json
    }

    fun play(
        site: SiteDef,
        flag: String,
        id: String,
        vipFlags: List<String> = emptyList(),
    ): ResultBean = traced("PLAY", site.key, mapOf("flag" to flag, "id" to id)) {
        val spider = loader.spiderOf(site)
        val json = spider.playerContent(flag, id, vipFlags)
        val result = ResultBean.fromJson(json)
        result.copy(
            vod = result.vod.setFlags(),
            flag = result.flag.ifBlank { flag },
            key = site.key,
            headers = if (result.headers.isEmpty()) site.header else result.headers,
        ) to json
    }

    // ------------------------------------------------------------------ util

    private inline fun traced(
        stage: String,
        key: String,
        params: Map<String, String>,
        block: () -> Pair<ResultBean, String>,
    ): ResultBean {
        val start = System.currentTimeMillis()
        return try {
            val (result, rawJson) = block()
            val ms = System.currentTimeMillis() - start
            val sample = sample(rawJson)
            traces += Trace(stage, key, params, rawJson.length, rawJson.take(240), sample, ms, true)
            Log.i(
                TAG,
                "$stage ok key=$key ms=$ms rawLen=${rawJson.length} head=${summarize(result).take(160)}",
            )
            Log.i(TAG, "$stage raw key=$key sample=$sample")
            result
        } catch (t: Throwable) {
            val ms = System.currentTimeMillis() - start
            val err = "${t.javaClass.simpleName}: ${t.message.orEmpty().take(200)}"
            traces += Trace(stage, key, params, 0, "", "", ms, false, err)
            Log.w(TAG, "$stage fail key=$key ms=$ms err=$err")
            throw t
        }
    }

    /**
     * 原始返回留证：去掉换行与连续空白，截到 [SAMPLE_MAX]。
     * 站点返回里可能带播放直链，这里只留结构（链接本身在 DTO 里另记长度与主机）。
     */
    private fun sample(raw: String): String {
        if (raw.isBlank()) return ""
        val flat = raw.replace('\n', ' ').replace('\r', ' ').replace(Regex("\\s+"), " ")
        return flat.take(SAMPLE_MAX)
    }

    /** 把结果压成一行可对照的“原始形态”：数量 + 首条关键字段。 */
    private fun summarize(result: ResultBean): String {
        if (result.list.isNotEmpty()) {
            val first: VodBean = result.list.first()
            return "list=${result.list.size} first={id=${first.id},name=${first.name}}"
        }
        if (result.vod.id.isNotBlank() && result.vod.name.isNotBlank()) {
            val flags = result.vod.flags.joinToString("|") { "${it.flag}:${it.episodes.size}" }
            return "vod={id=${result.vod.id},name=${result.vod.name},flags=[$flags]}"
        }
        return "parse=${result.parse} urlLen=${result.url.length} flag=${result.flag} headers=${result.headers.size}"
    }
}
