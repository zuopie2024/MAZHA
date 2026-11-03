package com.m3catvod.adapter

/**
 * 双轨路由（P2 S5 决策 C）。
 *
 * 设计边界：
 * - 这里只做「这条路能不能走」的判定，不加载任何东西，也不引用 Legacy 实现的任何类型；
 * - 判定依据是**实测证据**（P2 S5 报告 §3）：加固 `csp_*Guard` 站点在 FongMi 语义下
 *   类能解析、但实例化必然失败（`ExceptionInInitializerError`，私有 native 守卫拒绝），
 *   因此只认 Legacy；标准 `.js` / `csp_` 站点在有实现时优先走内核；
 * - 路由结果带 reason，UI 与报告都能看到「为什么走这条轨」，不允许静默兜底。
 */
enum class Track {
    /** FongMi 内核轨道：`:kernel` + `:kernel-quickjs`。 */
    KERNEL,

    /** 过渡兼容轨道：M3 现有 Legacy 加载器（含 gao/fallback jar 与别名机制）。 */
    LEGACY,

    /** 直连轨道：Guard 站点 + 可解析的 MacCMS 根，由 Dart 侧 HTTP 直接取数据（P2 S8 新增）。 */
    DIRECT,

    /** 无判定证据：不允许当可用，调用必须失败并说明原因（P2 S8 新增）。 */
    UNKNOWN,
}

data class SiteRoute(
    val key: String,
    val api: String,
    val track: Track,
    val reason: String,
    /** 站点展示名，probe 日志用。 */
    val name: String = "",
    /** `sha256(key|api|extHash|type)` 前 16 位，配置变更即失效。 */
    val fingerprint: String = "",
    /** 播放解析器（QUARK 为资源解析器，不是轨道）。 */
    val resolver: ResolverKind = ResolverKind.NONE,
    /** 已被真机证实的出口集合。 */
    val verified: Set<SiteCapability> = emptySet(),
)

/**
 * 站点路由判定。
 *
 * @param kernelCanRun 内核轨道对该 api 的真实可用性（由调用方用实测/白名单提供，默认不可用）；
 * @param legacyCanRun Legacy 轨道对该 api 的真实可用性（由 LegacyBridge 提供）。
 */
class DefaultSiteRouter(
    private val kernelCanRun: (SiteSpec) -> Boolean = { false },
    private val legacyCanRun: (SiteSpec) -> Boolean = { false },
) : SiteRouter {

    override fun route(spec: SiteSpec): SiteRoute {
        val api = spec.api.orEmpty()
        // 1) 加固站点：内核轨道加载得了类，跑不了运行期（实测 ExceptionInInitializerError）
        if (api.startsWith("csp_") && api.endsWith("Guard")) {
            val track = if (legacyCanRun(spec)) Track.LEGACY else Track.LEGACY
            return SiteRoute(
                spec.key, api, track,
                "加固 Guard 站点：内核轨道实例化失败（native 守卫拒绝），由 Legacy 加载器处理",
            )
        }
        // 2) 内核轨道明确可跑：优先内核
        if (kernelCanRun(spec)) {
            return SiteRoute(spec.key, api, Track.KERNEL, "内核轨道实测可加载")
        }
        // 3) python / node：两条轨都没实现，交给 Legacy 并标注
        if (api.endsWith(".py") || api.startsWith("node:")) {
            return SiteRoute(spec.key, api, Track.LEGACY, "python/node 两侧加载器均未实现，暂由 Legacy 处理")
        }
        // 4) 其它：Legacy 兜底，但要写清「内核未验证」
        return SiteRoute(spec.key, api, Track.LEGACY, "内核轨道未验证可加载，暂由 Legacy 处理")
    }
}

interface SiteRouter {
    fun route(spec: SiteSpec): SiteRoute
}

/**
 * Legacy 轨道的最小接口（过渡用，S6 后按站点逐个退役）。
 *
 * 刻意只放 UI 真正需要的五个出口，且只用适配层 DTO：
 * 不放账号、下载、播放器、爬虫生命周期等，避免把旧内核的能力面整体搬进新架构。
 */
interface LegacyBridge {

    /** 该站点能否由 Legacy 轨道处理（实现方按自身加载器能力回答）。 */
    fun supports(spec: SiteSpec): Boolean

    fun home(key: String): List<VodItem>

    fun category(key: String, tid: String, page: String, filter: Boolean, extend: Map<String, String>): List<VodItem>

    fun search(key: String, keyword: String, quick: Boolean, page: String): List<VodItem>

    fun detail(key: String, vodId: String): VodDetail?

    fun play(key: String, flag: String, episodeUrl: String, vipFlags: List<String>): PlaySpec?

    /** 释放 Legacy 侧资源；不负责关闭内核轨道。 */
    fun close()
}

/** 未接入 Legacy 实现时的占位：所有调用都明确失败，不返回空数据假装成功。 */
object UnavailableLegacyBridge : LegacyBridge {
    private fun fail(what: String): Nothing =
        throw UnsupportedOperationException("Legacy 轨道未接入：$what")

    override fun supports(spec: SiteSpec): Boolean = false
    override fun home(key: String): List<VodItem> = fail("home($key)")
    override fun category(key: String, tid: String, page: String, filter: Boolean, extend: Map<String, String>): List<VodItem> =
        fail("category($key)")
    override fun search(key: String, keyword: String, quick: Boolean, page: String): List<VodItem> = fail("search($key)")
    override fun detail(key: String, vodId: String): VodDetail? = fail("detail($key)")
    override fun play(key: String, flag: String, episodeUrl: String, vipFlags: List<String>): PlaySpec? =
        fail("play($key)")
    override fun close() = Unit
}

/**
 * UI 只看见这个类：一次调用自己决定走哪条轨，调用方不感知。
 *
 * - `loadConfig` 用内核轨道解析配置（FongMi 语义），拿到归一化站点清单；
 * - 每个数据出口按 [SiteRouter] 的判定分派，Legacy 未接入时把真实原因抛给 UI；
 * - `close()` 两条轨一起收。
 */
class DualTrackKernelFacade(
    private val kernel: KernelFacade,
    private val legacy: LegacyBridge = UnavailableLegacyBridge,
    private val router: SiteRouter? = null,
) : KernelFacade {

    private var sites: MutableMap<String, SiteSpec> = LinkedHashMap()
    private val defaultRouter = DefaultSiteRouter(
        kernelCanRun = { it.api.orEmpty().let { a -> a.contains(".js") || a.startsWith("csp_") && !a.endsWith("Guard") } },
        legacyCanRun = { legacy.supports(it) },
    )

    private fun routeOf(key: String): SiteRoute {
        val spec = sites[key] ?: throw IllegalArgumentException("站点未在配置中: $key")
        return (router ?: defaultRouter).route(spec)
    }

    override fun loadConfig(configJson: String): List<SiteSpec> {
        val list = kernel.loadConfig(configJson)
        sites = list.associateBy { it.key }.toMutableMap()
        return list
    }

    override fun state(): KernelState = kernel.state()

    override fun quickJsProbe(): String? = kernel.quickJsProbe()

    override fun home(key: String): List<VodItem> = when (routeOf(key).track) {
        Track.KERNEL -> kernel.home(key)
        Track.LEGACY -> if (legacy.supports(sites.getValue(key))) legacy.home(key) else legacyUnavailable(key)
        else -> unsupportedTrack(key)
    }

    override fun category(key: String, tid: String, page: String, filter: Boolean, extend: Map<String, String>): List<VodItem> =
        when (routeOf(key).track) {
            Track.KERNEL -> kernel.category(key, tid, page, filter, extend)
            Track.LEGACY -> if (legacy.supports(sites.getValue(key))) legacy.category(key, tid, page, filter, extend) else legacyUnavailable(key)
            else -> unsupportedTrack(key)
        }

    override fun search(key: String, keyword: String, quick: Boolean, page: String): List<VodItem> =
        when (routeOf(key).track) {
            Track.KERNEL -> kernel.search(key, keyword, quick, page)
            Track.LEGACY -> if (legacy.supports(sites.getValue(key))) legacy.search(key, keyword, quick, page) else legacyUnavailable(key)
            else -> unsupportedTrack(key)
        }

    override fun detail(key: String, vodId: String): VodDetail? = when (routeOf(key).track) {
        Track.KERNEL -> kernel.detail(key, vodId)
        Track.LEGACY -> if (legacy.supports(sites.getValue(key))) legacy.detail(key, vodId) else legacyUnavailable(key)
        else -> unsupportedTrack(key)
    }

    override fun play(key: String, flag: String, episodeUrl: String, vipFlags: List<String>): PlaySpec? =
        when (routeOf(key).track) {
            Track.KERNEL -> kernel.play(key, flag, episodeUrl, vipFlags)
            Track.LEGACY -> if (legacy.supports(sites.getValue(key))) legacy.play(key, flag, episodeUrl, vipFlags) else legacyUnavailable(key)
            else -> unsupportedTrack(key)
        }

    /** DIRECT（MacCMS 直连，由 Dart 侧处理）与 UNKNOWN（无证据）都不允许经过内核 facade。 */
    private fun unsupportedTrack(key: String): Nothing {
        val spec = sites.getValue(key)
        val route = routeOf(key)
        throw UnsupportedOperationException(
            "站点「${spec.name}」轨道=${route.track}，不经过内核 facade：${route.reason}",
        )
    }

    override fun close() {
        kernel.close()
        legacy.close()
    }

    private fun legacyUnavailable(key: String): Nothing {
        val spec = sites.getValue(key)
        throw UnsupportedOperationException(
            "站点「${spec.name}」需要 Legacy 轨道（api=${spec.api}），当前未接入 LegacyBridge",
        )
    }
}
