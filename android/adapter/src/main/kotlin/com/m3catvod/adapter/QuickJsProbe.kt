package com.m3catvod.adapter

/**
 * QuickJS 运行时探针：走 FongMi 5.8.7 的真实链路
 * `com.fongmi.quickjs.crawler.Loader.check()` → `QuickJSLoader.init()`
 * → `RuntimeModule.QUICKJS.load(System::load)` → `new QuickJS(...)` → `evaluate("6 * 7")`。
 *
 * 这条链要求宿主侧存在**同签名**的外部模块 APK `com.fongmi.runtime.quickjs`
 * （RuntimeModule.createEntry 会硬校验 `implementation.getClassLoader() != loader`
 * → 抛 "Runtime implementation is bundled in the host"）。
 * 因此返回字符串里的原因就是「还缺什么」，不是被吞掉的异常。
 */
object QuickJsProbe {

    /** @return null = 通过；否则为失败原因（类名 + 首行消息）。 */
    fun run(): String? = try {
        com.fongmi.quickjs.crawler.Loader.check()
        null
    } catch (t: Throwable) {
        val head = (t.message ?: "").lineSequence().firstOrNull().orEmpty()
        t.javaClass.name + (if (head.isBlank()) "" else ": $head")
    }

    /** RuntimeModule 侧报告的模块安装情况，用于诊断面板显示「缺哪个包」。 */
    fun moduleState(): String = try {
        val module = com.github.catvod.utils.RuntimeModule.QUICKJS
        val installed = module.isInstalled()
        val version = if (installed) module.getVersionName() else null
        "installed=$installed version=$version compatibility=${module.getCompatibilityId()} pkg=${module.getPackageName()}"
    } catch (t: Throwable) {
        "probe failed: ${t.javaClass.name}: ${t.message}"
    }
}
