package com.m3catvod.adapter

import java.security.MessageDigest

/**
 * P2 S8：统一路由核心。
 *
 * 设计原则（对应 S7 审计 §4）：
 * 1. **纯函数**：只读 [SiteSpec]（配置里的字段）与内置证据表，不发起任何网络、不创建 Spider、
 *    不碰 CatVodEngine —— 因此 probe 模式可以零额外负载地跑全站路由。
 * 2. **不猜**：只有「配置里能判定」或「真机实测过」的结论才落到具体轨道；
 *    其余一律 [Track.UNKNOWN] 并注明缺哪条证据，禁止按站点名/URL 猜。
 * 3. **指纹**：`sha256(key|api|extHash|type)` 前 16 位。配置更新后 api/ext 一变指纹就变，
 *    旧结论作废、重新判定，避免「key 没变但底层换了实现」导致的错误沿用。
 * 4. **能力分级**：验证按出口记（HOME/CATEGORY/SEARCH/DETAIL/PLAY），不是"站点可用"一个布尔，
 *    这样「玩偶能出详情但播放必崩」这类事实不会被抹平成"可用"。
 */

/** 站点的单出口能力。只有真机跑过并拿到真实数据才记入已验证集合。 */
enum class SiteCapability { HOME, CATEGORY, SEARCH, DETAIL, PLAY }

/** 播放地址的解析器类型。**不是轨道**：同一站点可能同时有直链与网盘线路。 */
enum class ResolverKind { NONE, QUARK }

/**
 * 一条路由判定的完整结果。
 *
 * @param verified 该站点**已被真机证实可用**的出口集合；空集表示完全未验证。
 * @param reason 人读原因，日志与报告都直接用，不允许静默兜底。
 */
data class RouteDecision(
    val key: String,
    val name: String,
    val api: String,
    val fingerprint: String,
    val track: Track,
    val resolver: ResolverKind,
    val verified: Set<SiteCapability>,
    val reason: String,
    val evidence: String = "",
)

/** 站点身份指纹：key/api/ext/type 任一变化都会改变它。 */
object SiteFingerprint {
    fun of(key: String, api: String, ext: String, type: Int): String {
        val extHash = sha256(ext).take(16)
        return sha256("$key|$api|$extHash|$type").take(16)
    }

    fun sha256(text: String): String {
        val md = MessageDigest.getInstance("SHA-256")
        val bytes = md.digest(text.toByteArray(Charsets.UTF_8))
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) sb.append(((b.toInt() and 0xFF) + 0x100).toString(16).substring(1))
        return sb.toString()
    }
}

/** 从 `ext` 里取 MacCMS 站点根（与 Dart 侧 `MacCmsClient.siteUrlOf` 同规则，避免两侧判据分叉）。 */
object MacCmsRoot {
    private val URL_KEYS = arrayOf("json", "url", "siteUrl", "site_url", "ext", "api", "host")

    fun of(ext: String?): String? {
        val raw = ext?.trim().orEmpty()
        if (raw.isEmpty()) return null
        if (raw.startsWith("http://") || raw.startsWith("https://")) return trimSlash(raw)
        if (!raw.startsWith("{")) return null
        return try {
            val o = org.json.JSONObject(raw)
            for (k in URL_KEYS) {
                val v = o.optString(k, "")
                if (v.startsWith("http://") || v.startsWith("https://")) return trimSlash(v)
            }
            null
        } catch (_: Throwable) {
            null
        }
    }

    private fun trimSlash(url: String) = if (url.endsWith("/")) url.dropLast(1) else url
}

/**
 * 已验证表：每一条都来自真机证据（P2 S5 / S6-2 报告），不是推断。
 *
 * 记录 `key` 同时记录 `api`：站点 key 不变而 api 变了，说明订阅换了实现，旧结论不再成立。
 */
object VerifiedSites {

    data class Entry(
        val api: String,
        val capabilities: Set<SiteCapability>,
        val evidence: String,
    )

    private val table: Map<String, Entry> = mapOf(
        // S6-2：run1 home 150 条 / run2 category 30 条 + search 20 条 / run3 detail + play 真实直链；
        // home 出现过 25s 超时（源站限流），因此能力记为可用但保留 flaky 说明。
        "剧圈" to Entry(
            "csp_AppSxGuard",
            setOf(
                SiteCapability.HOME, SiteCapability.CATEGORY, SiteCapability.SEARCH,
                SiteCapability.DETAIL, SiteCapability.PLAY,
            ),
            "S6-2 五出口全通（home 偶发 25s 超时，疑似源站限流）",
        ),
        // S6-2：home 255 / category 70 / search 40 / detail 6 线路；play 三条线路均
        // ArrayIndexOutOfBoundsException（站点自身越界），故 PLAY 不入验证集合。
        "玩偶" to Entry(
            "csp_WoGGGuard",
            setOf(
                SiteCapability.HOME, SiteCapability.CATEGORY, SiteCapability.SEARCH,
                SiteCapability.DETAIL,
            ),
            "S6-2 四出口通过；play 站点自身越界（length=1; index=1）",
        ),
        "Dm84" to Entry(
            "csp_Dm84Guard",
            setOf(SiteCapability.HOME, SiteCapability.DETAIL, SiteCapability.PLAY),
            "S5 探针 ids=36 detail=495B play=yes",
        ),
        "MTV1" to Entry(
            "csp_MusicGuard",
            setOf(SiteCapability.HOME, SiteCapability.DETAIL, SiteCapability.PLAY),
            "S5 探针 ids=24 detail=2242B play=yes",
        ),
        "吃瓜" to Entry(
            "csp_LiveGzGuard",
            setOf(SiteCapability.HOME, SiteCapability.DETAIL, SiteCapability.PLAY),
            "S5 探针 ids=20 detail=661B play=yes",
        ),
        "多多" to Entry(
            "csp_DoubaoGuard",
            setOf(SiteCapability.HOME, SiteCapability.DETAIL, SiteCapability.PLAY),
            "S5 探针 ids=84 detail=320B play=yes",
        ),
    )

    fun find(key: String, api: String): Entry? {
        val entry = table[key] ?: return null
        return if (entry.api == api) entry else null
    }

    fun verifiedApiOf(key: String): String? = table[key]?.api

    fun keys(): Set<String> = table.keys
}

/**
 * 生产路由：R1–R7 顺序判定（S7 审计 §4.2）。
 *
 * @param kernelVerified 内核轨道已被真机验证的 key 集合；当前为空（S5：内核轨道 0/48），
 *                       保留参数以免将来验证后改动调用方。
 */
class ProductionSiteRouter(
    private val kernelVerified: Set<String> = emptySet(),
) : SiteRouter {

    override fun route(spec: SiteSpec): SiteRoute = decide(spec).let {
        SiteRoute(
            key = it.key,
            api = it.api,
            track = it.track,
            reason = it.reason,
            name = it.name,
            fingerprint = it.fingerprint,
            resolver = it.resolver,
            verified = it.verified,
        )
    }

    /** 全量判定：probe 模式一次性输出整表，避免逐站往返。 */
    fun decideAll(specs: List<SiteSpec>): List<RouteDecision> = specs.map { decide(it) }

    fun decide(spec: SiteSpec): RouteDecision {
        val api = spec.api.orEmpty()
        val fp = SiteFingerprint.of(spec.key, api, spec.ext, spec.kind.ordinal)
        fun out(track: Track, verified: Set<SiteCapability>, reason: String, evidence: String = "") =
            RouteDecision(
                key = spec.key,
                name = spec.name,
                api = api,
                fingerprint = fp,
                track = track,
                resolver = ResolverKind.NONE,
                verified = verified,
                reason = reason,
                evidence = evidence,
            )

        // R1：已验证的 Legacy 站点（key + api 双匹配）
        VerifiedSites.find(spec.key, api)?.let { entry ->
            return out(
                Track.LEGACY, entry.capabilities,
                "已验证 Legacy：key/api 与实测记录一致", entry.evidence,
            )
        }
        // R1'：key 在表里但 api 变了 → 结论作废，显式说明漂移
        val expected = VerifiedSites.verifiedApiOf(spec.key)
        if (expected != null) {
            return out(
                Track.LEGACY, emptySet(),
                "站点 key 未变但 api 已变（原 $expected），历史结论作废，按未验证处理",
            )
        }
        // R2：Guard + ext 能解析出 MacCMS 根 → DIRECT 候选（MacCMS 五出口尚未验证，故 verified 为空）
        if (api.startsWith("csp_") && api.endsWith("Guard")) {
            val root = MacCmsRoot.of(spec.ext)
            if (root != null) {
                return out(
                    Track.DIRECT, emptySet(),
                    "加固 Guard + ext 可解析 MacCMS 根：DIRECT 候选（MacCMS 五出口未验证）",
                    root,
                )
            }
            // R3：加固 Guard 但不可直连 → 只能 Legacy，且未验证
            return out(
                Track.LEGACY, emptySet(),
                "加固 Guard 未在已验证表内，且 ext 无 MacCMS 根：Legacy 加载但可用性未证实",
            )
        }
        // R4：drpy2 / TVBox 契约 JS —— S6-1 已实测业务不可用（pdfh/pdfa/pd 缺失）
        if (api.contains(".js") || api.startsWith("js:") || api.startsWith("js_")) {
            return out(
                Track.LEGACY, emptySet(),
                "TVBox/drpy2 契约脚本：S6-1 实测业务不可用（pdfh 未定义），保持不可用",
            )
        }
        // R5：python / node —— 两条轨都没有可用加载器
        if (api.endsWith(".py") || api.startsWith("node:")) {
            return out(
                Track.LEGACY, emptySet(),
                "python/node 加载器两侧均未实现，标记不可用",
            )
        }
        // R6：内核轨道已验证
        if (kernelVerified.contains(spec.key)) {
            return out(Track.KERNEL, SiteCapability.entries.toSet(), "内核轨道实测可加载")
        }
        // R7：其它 —— 不猜
        return out(
            Track.UNKNOWN, emptySet(),
            "无可用判定证据：api 既非 Guard 也非已验证内核站点，按未知处理（禁止默认可用）",
        )
    }
}
