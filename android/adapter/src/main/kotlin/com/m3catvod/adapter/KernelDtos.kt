package com.m3catvod.adapter

/**
 * 适配层 DTO：只描述 M3CatVod UI 需要的形状，字段命名保持与既有 Flutter 侧一致，
 * 便于在 P2 阶段把 Dart 侧的数据源从旧 CatVodBridge 切到 KernelFacade。
 *
 * 这些 DTO 不引用任何 com.github.catvod.* / com.fongmi.* 类型，
 * 转换逻辑集中在 [DtoMapper]，内核升级只改 DtoMapper。
 */

/** 站点类型：决定 UI 是否把该站点当影视源展示。 */
enum class SiteKind {
    /** 常规影视源（有分类/首页列表） */
    VOD,

    /** 网盘/工具类（首页通常为空，P1 不参与首页铺量） */
    TOOL,

    /** 直播类 */
    LIVE,
}

/** 站点声明：来自订阅 config 的 sites[] 条目，经 [SiteCompat] 归一化。 */
data class SiteSpec(
    val key: String,
    val name: String,
    val api: String,
    val ext: String,
    val kind: SiteKind,
    val jar: String? = null,
    val playerType: Int = 0,
    val searchable: Boolean = true,
    val quickSearch: Boolean = true,
    val filterable: Boolean = true,
)

/**
 * 分类（P2 S10 新增）：分类页要的 `tid` 只能来自内核的 `class` 数组，
 * 旧实现靠 CatVodEngine 原样回 JSON 由 Dart 解析；适配层必须显式提供，否则 KERNEL 轨无法进分类页。
 */
data class SiteClass(
    val typeId: String,
    val typeName: String,
)

/** 首页/分类里的一个条目。 */
data class VodItem(
    val vodId: String,
    val name: String,
    val pic: String = "",
    val remarks: String = "",
)

/** 一条线路的选集。 */
data class EpisodeGroup(
    val flag: String,
    /** UI 展示名（可能是别名，如 夸父原/夸父智），不参与向后端请求。 */
    val label: String,
    val episodes: List<Episode>,
)

data class Episode(
    val name: String,
    val url: String,
)

/** 详情页数据。 */
data class VodDetail(
    val vodId: String,
    val name: String,
    val pic: String = "",
    val content: String = "",
    val year: String = "",
    val area: String = "",
    val typeName: String = "",
    val remarks: String = "",
    val director: String = "",
    val actor: String = "",
    val groups: List<EpisodeGroup> = emptyList(),
)

/** 播放解析结果：交由 M3 现有播放器渲染（底层解码仍由 Flutter 侧决定）。 */
data class PlaySpec(
    /** 0 = 直链可播；1 = 需要嗅探/解析；2 = 需要二次解析接口 */
    val parse: Int,
    val url: String,
    val headers: Map<String, String> = emptyMap(),
    /** 传给外部解析器的 flag（对应内核 playerContent 的 flag） */
    val flag: String = "",
    val jx: Int = 0,
    val message: String = "",
)

/** 内核健康状态，供「我的」页与诊断使用。 */
data class KernelState(
    val ready: Boolean,
    val javaRuntime: String = "",
    val quickJsAvailable: Boolean = false,
    val quickJsDetail: String = "",
    val siteCount: Int = 0,
    val lastError: String = "",
)
