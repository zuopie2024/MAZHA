package com.fongmi.vod.bean

import java.util.Locale

/**
 * 线路：上游 `com.fongmi.android.tv.bean.Flag` 的 VOD 子集（flag/show/urls/episodes）。
 *
 * **切分算法逐行照搬上游**（Flag.java:91-99），因为这是“剧集边界”的唯一真相：
 * ```
 * String[] urls = url.contains("#") ? url.split("#") : new String[]{url};
 * for (i...) {
 *   String[] split = urls[i].split("\\$", 2);
 *   String number = String.format("%02d", i + 1);
 *   Episode ep = split.length > 1
 *       ? Episode.create(split[0].isEmpty() ? number : split[0].trim(), split[1])
 *       : Episode.create(number, urls[i]);
 *   if (!episodes.contains(ep)) episodes.add(ep);
 * }
 * ```
 * 与 M3 旧实现的差别（S5/S7 报告里记录过）：没有名字时上游补 `01`/`02` 这种两位序号，
 * 且同名同地址会去重；旧实现留空名字。移植后两边输出可以逐字段对照。
 */
data class FlagBean(
    val flag: String,
    val show: String = "",
    val urls: String = "",
    val episodes: List<EpisodeBean> = emptyList(),
) {
    fun displayName(): String = if (show.isEmpty()) flag else show

    companion object {
        @JvmStatic
        fun create(flag: String, url: String): FlagBean =
            FlagBean(flag = flag, urls = url, episodes = parse(url))

        /** 上游 `setEpisodes(String url)`。 */
        @JvmStatic
        fun parse(url: String): List<EpisodeBean> {
            val cells: List<String> = if (url.contains("#")) url.split("#") else listOf(url)
            val out = ArrayList<EpisodeBean>(cells.size)
            cells.forEachIndexed { index, cell ->
                val number = String.format(Locale.getDefault(), "%02d", index + 1)
                val split = cell.split("\\$".toRegex(), 2)
                val ep = if (split.size > 1) {
                    EpisodeBean.create(if (split[0].isEmpty()) number else split[0].trim(), split[1])
                } else {
                    EpisodeBean.create(number, cell)
                }
                if (!out.contains(ep)) out.add(ep)
            }
            return out
        }
    }
}
