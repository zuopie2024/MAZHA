package com.m3catvod.adapter

import org.json.JSONArray
import org.json.JSONObject

/**
 * 内核原始数据 → UI DTO 的唯一转换点。
 *
 * 之所以集中在这里：FongMi 内核的返回结构（bean.Result / bean.Vod / 各 spider 的 JSON）
 * 与 M3 现有 Dart 模型不同，一旦上游改字段，只需改本类，UI 与播放器不受影响。
 */
object DtoMapper {

    /** 解析订阅 JSON 的 `sites` 数组。字段名按 TVBox 约定，缺失一律给默认值。 */
    fun sites(config: JSONObject): List<SiteSpec> {
        val arr = config.optJSONArray("sites") ?: return emptyList()
        val out = ArrayList<SiteSpec>(arr.length())
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val key = o.optString("key").ifBlank { o.optString("name") }
            val name = o.optString("name")
            val api = o.optString("api")
            if (key.isBlank() || api.isBlank()) continue
            val type = o.optInt("type", 0)
            out.add(
                SiteSpec(
                    key = key,
                    name = name,
                    api = api,
                    ext = SiteCompat.normalizeExt(o.opt("ext")?.toString()),
                    kind = SiteCompat.kindOf(type, api, name),
                    jar = o.optString("jar").ifBlank { null },
                    playerType = o.optInt("playerType", 0),
                    searchable = o.optInt("searchable", 1) != 0,
                    quickSearch = o.optInt("quickSearch", 1) != 0,
                    filterable = o.optInt("filterable", 1) != 0,
                ),
            )
        }
        return out
    }

    /** 列表项：内核 `list` 数组里的单个对象（FongMi Vod bean 序列化后的形态）。 */
    fun item(o: JSONObject): VodItem = VodItem(
        vodId = o.optString("vod_id").ifBlank { o.optString("id") },
        name = o.optString("vod_name").ifBlank { o.optString("name") },
        pic = o.optString("vod_pic").ifBlank { o.optString("pic") },
        remarks = o.optString("vod_remarks").ifBlank { o.optString("remarks") },
    )

    fun items(arr: JSONArray?): List<VodItem> {
        if (arr == null) return emptyList()
        val out = ArrayList<VodItem>(arr.length())
        for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { out.add(item(it)) }
        return out
    }

    /**
     * 播放地址归一化：内核返回值统一成 [PlaySpec]。
     * `parse`：0 直链 / 1 嗅探 / 2 二次解析；`jq` 字段上游用 Int，缺省 0。
     */
    fun playSpec(o: JSONObject): PlaySpec = PlaySpec(
        parse = o.optInt("parse", 0),
        url = o.optString("url"),
        headers = headers(o.optJSONObject("header")),
        flag = o.optString("flag"),
        jx = o.optInt("jx", 0),
        message = o.optString("msg"),
    )

    private fun headers(o: JSONObject?): Map<String, String> {
        if (o == null) return emptyMap()
        val out = LinkedHashMap<String, String>()
        val it = o.keys()
        while (it.hasNext()) {
            val k = it.next()
            out[k] = o.optString(k)
        }
        return out
    }
}
