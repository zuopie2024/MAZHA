package com.fongmi.vod.bean

import org.json.JSONObject

/**
 * 影片：上游 `com.fongmi.android.tv.bean.Vod` 的 VOD 子集。
 *
 * 字段名与上游 `@SerializedName` 一致（vod_id / vod_name / vod_pic / vod_content / vod_year /
 * vod_area / vod_class / vod_remarks / vod_director / vod_actor / vod_play_from / vod_play_url），
 * 这样 `Result.fromJson` 解析出来的对象与上游逐字段可比。
 *
 * `setFlags()` 逐行照搬上游（Vod.java:299-305）：
 * ```
 * playUrls = playUrl.split("$$$"); playFlags = playFrom.split("$$$");
 * 已有 flags ? 逐条重建 episodes
 *            : 遍历 min(playFlags, playUrls)，名字非空且地址非空才建线路
 * ```
 */
data class VodBean(
    val id: String = "",
    val name: String = "",
    val pic: String = "",
    val content: String = "",
    val year: String = "",
    val area: String = "",
    val typeName: String = "",
    val remarks: String = "",
    val director: String = "",
    val actor: String = "",
    val playFrom: String = "",
    val playUrl: String = "",
    val flags: List<FlagBean> = emptyList(),
) {
    /** 上游 `Vod.setFlags()`：把 `vod_play_from` / `vod_play_url` 折成线路+剧集。 */
    fun setFlags(): VodBean {
        if (flags.isNotEmpty()) {
            return copy(flags = flags.map { FlagBean(it.flag, it.show, it.urls, FlagBean.parse(it.urls)) })
        }
        val playFlags = playFrom.split("$$$")
        val playUrls = playUrl.split("$$$")
        val out = ArrayList<FlagBean>()
        for (i in playFlags.indices) {
            if (i >= playUrls.size) break
            val flag = playFlags[i].trim()
            val url = playUrls[i]
            if (flag.isEmpty() || url.isEmpty()) continue
            out.add(FlagBean.create(flag, url))
        }
        return copy(flags = out)
    }

    companion object {
        /** 上游 `Vod.fromJson` 用 Gson 直投；这里按同一批键名手解，缺失键一律空串。 */
        @JvmStatic
        fun fromJson(o: JSONObject): VodBean = VodBean(
            id = o.optString("vod_id"),
            name = o.optString("vod_name"),
            pic = o.optString("vod_pic"),
            content = o.optString("vod_content"),
            year = o.optString("vod_year"),
            area = o.optString("vod_area"),
            typeName = o.optString("vod_class").ifBlank { o.optString("type_name") },
            remarks = o.optString("vod_remarks"),
            director = o.optString("vod_director"),
            actor = o.optString("vod_actor"),
            playFrom = o.optString("vod_play_from"),
            playUrl = o.optString("vod_play_url"),
        )
    }
}
