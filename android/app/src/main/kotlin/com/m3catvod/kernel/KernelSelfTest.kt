package com.m3catvod.kernel

import android.content.Context
import android.util.Log
import com.m3catvod.adapter.FongMiKernelFacade
import com.m3catvod.adapter.KernelFacade
import com.m3catvod.adapter.SiteClass
import com.m3catvod.adapter.VodItem
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * P2 S11：正式 App 内部的内核自检入口。
 *
 * 存在意义只有一个——**给 R8 一条真实的调用链**：
 * `MainActivity -> KernelBridge -> KernelSelfTest -> FongMiKernelFacade -> :kernel-vod`。
 * 这条链存在，`:kernel-vod` 才不会被 release 构建裁掉；而且它是可被真机触发的，
 * 不是靠 `-keep com.fongmi.vod.**` 把类硬留下来掩盖「没人调用」。
 *
 * 边界（S11 硬约束）：
 * - 不修改 `SiteRouter` / 生产数据链路；本入口只在 Channel 被显式调用时执行；
 * - 不伪造数据：五出口全部打真实站点，失败就如实返回失败原因；
 * - 不启用 `on`。
 */
object KernelSelfTest {

    private const val TAG = "M3SelfTest"
    private const val ASSET_JAR = "kernel-test/spider.jar"

    /** 三个不同类型的真实站点：两个 Maccms(JS 契约) + 一个标准 JAR Spider。 */
    private data class Case(
        val key: String,
        val name: String,
        val api: String,
        val ext: String,
        val jar: String? = null,
        val kind: String,
    )

    fun run(context: Context): Map<String, Any?> {
        val started = System.currentTimeMillis()
        val out = LinkedHashMap<String, Any?>()
        val facade = FongMiKernelFacade(context)
        val results = ArrayList<Map<String, Any?>>()
        try {
            val jarPath = copyAssetJar(context)
            val cases = listOf(
                Case(
                    key = "js-dytt",
                    name = "Maccms / FongMi JS 契约 · 电影天堂",
                    api = "assets://js/lib/m3fm.js",
                    ext = "https://caiji.dyttzyapi.com/api.php/provide/vod/",
                    kind = "js",
                ),
                Case(
                    key = "js-lz",
                    name = "Maccms / FongMi JS 契约 · 量子",
                    api = "assets://js/lib/m3fm.js",
                    ext = "https://cj.lziapi.com/api.php/provide/vod/",
                    kind = "js",
                ),
                Case(
                    key = "jar-m3",
                    name = "标准 JAR Spider（DexClassLoader）· 量子",
                    api = "csp_M3Maccms",
                    ext = "https://cj.lziapi.com/api.php/provide/vod/",
                    jar = jarPath,
                    kind = "jar",
                ),
            )
            val config = JSONObject().apply {
                put("sites", JSONArray().apply {
                    cases.forEach { c ->
                        put(JSONObject().apply {
                            put("key", c.key)
                            put("name", c.name)
                            put("type", 3)
                            put("api", c.api)
                            put("ext", c.ext)
                            c.jar?.let { put("jar", it) }
                        })
                    }
                })
            }
            Log.i(TAG, "config cases=${cases.size} jar=${jarPath?.let { "yes" } ?: "none"}")
            val specs = facade.loadConfig(config.toString())
            out["loadConfig"] = mapOf(
                "sites" to specs.size,
                "keys" to specs.map { it.key },
                "jar" to (jarPath ?: ""),
            )
            cases.forEach { c -> results.add(runCase(facade, c)) }
            out["passed"] = results.count { it["pass"] == true }
            out["failed"] = results.count { it["pass"] != true }
        } catch (t: Throwable) {
            out["fatal"] = "${t.javaClass.simpleName}: ${t.message}"
            Log.e(TAG, "selfTest fatal", t)
        } finally {
            runCatching { facade.close() }
        }
        out["cases"] = results
        out["totalMs"] = System.currentTimeMillis() - started
        Log.i(TAG, "selfTest done passed=${out["passed"]} failed=${out["failed"]} ms=${out["totalMs"]}")
        return out
    }

    private fun runCase(facade: KernelFacade, c: Case): Map<String, Any?> {
        val r = LinkedHashMap<String, Any?>()
        r["key"] = c.key
        r["name"] = c.name
        r["kind"] = c.kind
        r["api"] = c.api
        r["ext"] = c.ext
        val steps = LinkedHashMap<String, Any?>()
        var firstItem: VodItem? = null
        var okSteps = 0

        val home = step(steps, "home") { facade.home(c.key) }
        if (home != null) {
            okSteps++
            firstItem = home.firstOrNull()
            r["homeCount"] = home.size
            r["homeFirst"] = firstItem?.let { "${it.name}|${it.vodId}" } ?: ""
        }

        val classes: List<SiteClass>? = step(steps, "classes") { facade.classes(c.key) }
        r["classCount"] = classes?.size ?: 0

        // 分类：该 Maccms 站点存在空分类（如 t=1 total=0），按内核给的 class 顺序试到第一个非空。
        var catTid = ""
        var catCount = 0
        val tids = classes.orEmpty().take(4)
        for (cl in tids) {
            val list = step(steps, "category:${cl.typeId}") { facade.category(c.key, cl.typeId, "1", true, emptyMap()) }
            if (!list.isNullOrEmpty()) {
                catTid = cl.typeId
                catCount = list.size
                break
            }
        }
        if (catCount > 0) okSteps++
        r["category"] = "tid=$catTid list=$catCount"

        val searched = step(steps, "search") {
            facade.search(c.key, "爱情", false, "1")
        }
        if (!searched.isNullOrEmpty()) {
            okSteps++
            r["searchCount"] = searched.size
            r["searchFirst"] = searched.firstOrNull()?.name ?: ""
        }

        val detailId = firstItem?.vodId.orEmpty()
        val detail = if (detailId.isNotBlank()) step(steps, "detail") { facade.detail(c.key, detailId) } else null
        if (detail != null) {
            okSteps++
            r["detail"] = "${detail.name} groups=${detail.groups.size}"
            r["detailFlags"] = detail.groups.joinToString(",") { "${it.flag}:${it.episodes.size}" }
            val g = detail.groups.firstOrNull()
            val ep = g?.episodes?.firstOrNull()
            if (g != null && ep != null) {
                val play = step(steps, "play") { facade.play(c.key, g.flag, ep.url, emptyList()) }
                if (play != null && play.url.isNotBlank()) {
                    okSteps++
                    r["play"] = "flag=${play.flag} parse=${play.parse} urlLen=${play.url.length} host=${hostOf(play.url)} headers=${play.headers.size}"
                    r["playUrlHead"] = play.url.take(60)
                }
            }
        }
        r["steps"] = steps
        r["okSteps"] = okSteps
        r["pass"] = okSteps >= 5 && (r["detail"] != null)
        return r
    }

    private fun <T> step(steps: LinkedHashMap<String, Any?>, name: String, block: () -> T?): T? {
        val t0 = System.currentTimeMillis()
        return try {
            val v = block()
            steps[name] = mapOf("ms" to (System.currentTimeMillis() - t0), "ok" to true)
            v
        } catch (t: Throwable) {
            val cause = generateSequence(t) { it.cause }.last()
            steps[name] = mapOf(
                "ms" to (System.currentTimeMillis() - t0),
                "ok" to false,
                "err" to "${cause.javaClass.simpleName}: ${cause.message}",
            )
            Log.w(TAG, "step $name failed: ${cause.javaClass.simpleName}: ${cause.message}")
            null
        }
    }

    private fun hostOf(url: String): String = runCatching { java.net.URI(url).host.orEmpty() }.getOrDefault("")

    /**
     * 把内置的标准 JAR Spider 复制到私有目录。
     * 内核 `SiteLoader.ensureJar` 支持本机路径（非 http 开头），会把它 `setReadOnly()` 后交给 DexClassLoader。
     */
    private fun copyAssetJar(context: Context): String? = try {
        val dir = File(context.filesDir, "kernel-test").apply { mkdirs() }
        val out = File(dir, "spider.jar")
        // 内核 SiteLoader 首次加载后会把 jar 设为只读（targetSdk 34+ 不允许写可写 dex），
        // 所以再次自检时先恢复可写再覆盖，否则 open failed: EACCES。
        if (out.exists()) {
            out.setWritable(true)
            if (!out.delete()) Log.w(TAG, "旧 spider.jar 删除失败，仍尝试覆盖: ${out.absolutePath}")
        }
        context.assets.open(ASSET_JAR).use { input ->
            out.outputStream().use { output -> input.copyTo(output) }
        }
        Log.i(TAG, "asset jar copied ${out.length()} bytes -> ${out.absolutePath}")
        out.absolutePath
    } catch (t: Throwable) {
        Log.e(TAG, "asset jar copy failed: ${t.javaClass.simpleName}: ${t.message}")
        null
    }
}
