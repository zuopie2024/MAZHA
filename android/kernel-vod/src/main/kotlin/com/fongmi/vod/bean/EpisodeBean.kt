package com.fongmi.vod.bean

/**
 * 剧集：上游 `com.fongmi.android.tv.bean.Episode` 的最小子集。
 *
 * 上游字段：name / url / selected / position / pic / desc / intro / track / ...（Parcelable + 播放进度）。
 * VOD 调用链路只需要 name + url 与相等性；选中位置、进度、弹幕轨道属于播放器层，不在此模块。
 */
data class EpisodeBean(
    val name: String,
    val url: String,
) {
    companion object {
        /** 上游 `Episode.create(name, url)` 的等价语义：两者都 trim。 */
        @JvmStatic
        fun create(name: String, url: String): EpisodeBean = EpisodeBean(name.trim(), url.trim())
    }
}
