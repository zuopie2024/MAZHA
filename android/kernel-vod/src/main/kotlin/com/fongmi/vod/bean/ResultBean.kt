package com.fongmi.vod.bean

import org.json.JSONArray
import org.json.JSONObject

/**
 * 站点返回：上游 `com.fongmi.android.tv.bean.Result` 的 VOD 子集。
 *
 * 上游 Result 同时承担：列表页（list）、详情页（vod）、播放页（parse/url/header/flag/playUrl/
 * subs/danmaku/auth）、以及 `Source` 解析器的中间态。这里只保留 VOD 五出口需要的字段，
 * 播放器解析器字段（subs/danmaku/auth/drm/timeshift）**保留语义但暂不填充**，写入 PATCHES.md。
 */
data class ResultBean(
    val parse: Int = 0,
    val url: String = "",
    val headers: Map<String, String> = emptyMap(),
    val flag: String = "",
    val key: String = "",
    val playUrl: String = "",
    val vod: VodBean = VodBean(),
    val list: List<VodBean> = emptyList(),
    /** 上游 `Result.class`：首页/分类返回的 `class` 数组，是分类 `tid` 的唯一来源。 */
    val classes: List<ClassBean> = emptyList(),
) {
    companion object {
        /**
         * 上游 `Result.fromJson`：
         * - `list` / `vod` 两种形态都可能出现；播放结果只有 `parse/url/header/flag/playUrl`。
         * - header 既可能是对象，也可能是 `[{"User-Agent":"..."}]` 数组（上游 Header.fromJson 两种都认）。
         */
        @JvmStatic
        fun fromJson(json: String?): ResultBean {
            if (json.isNullOrBlank()) return ResultBean()
            val o = try {
                JSONObject(json)
            } catch (t: Throwable) {
                return ResultBean()
            }
            val list = list(o.optJSONArray("list"))
            // 上游 Result.getVod()：detailContent 的返回体是 `{list:[vod]}`，没有 `vod` 键；
            // 只有播放结果才带 `vod`。这里按上游语义回落，否则 DETAIL 永远拿不到数据。
            val vod = o.optJSONObject("vod")?.let { VodBean.fromJson(it) }
                ?: list.firstOrNull()
                ?: VodBean()
            return ResultBean(
                parse = o.optInt("parse", 0),
                url = o.optString("url"),
                headers = headers(o.opt("header")),
                flag = o.optString("flag"),
                key = o.optString("key"),
                playUrl = o.optString("playUrl"),
                vod = vod,
                list = list,
                classes = classes(o.optJSONArray("class")),
            )
        }

        private fun classes(arr: JSONArray?): List<ClassBean> {
            if (arr == null || arr.length() == 0) return emptyList()
            val out = ArrayList<ClassBean>(arr.length())
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                out.add(ClassBean(o.optString("type_id"), o.optString("type_name")))
            }
            return out
        }

        private fun list(arr: JSONArray?): List<VodBean> {
            if (arr == null || arr.length() == 0) return emptyList()
            val out = ArrayList<VodBean>(arr.length())
            for (i in 0 until arr.length()) {
                arr.optJSONObject(i)?.let { out.add(VodBean.fromJson(it)) }
            }
            return out
        }

        /** 上游 Header.fromJson：`{...}` 或 `[{"k":"v"}]` 都接受。 */
        private fun headers(raw: Any?): Map<String, String> {
            val out = LinkedHashMap<String, String>()
            when (raw) {
                is JSONObject -> raw.keys().forEach { k -> out[k] = raw.optString(k) }
                is JSONArray -> raw.optJSONObject(0)?.let { o ->
                    o.keys().forEach { k -> out[k] = o.optString(k) }
                }
                is String -> if (raw.isNotBlank()) {
                    runCatching { headers(JSONObject(raw)) }
                }
            }
            return out
        }
    }
}
