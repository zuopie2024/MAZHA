package com.github.tvbox.osc.util

import android.app.Application

/**
 * TVBox 宿主 App 的替代实现。
 *
 * 部分 spider（WoGG 等）拼请求头会调用 `App.getUa()` / `App.getCookie()` 等宿主方法；
 * 在第三方壳里这些方法缺失会返回 null，null 喂给 OkHttp 的
 * `Request.Builder.addHeader(name, value)` 会直接 NPE（内部 value.getClass()）。
 * 这里给出一组**永远非空**的实现，避免整站因一个 header 崩掉。
 */
object App {

    private const val UA_STR =
        "Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 " +
            "(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"

    @JvmStatic
    fun getInstance(): Application = com.m3catvod.AppHolder.application

    @JvmStatic
    fun get(): Application = com.m3catvod.AppHolder.application

    @JvmStatic
    fun getContext(): Application = com.m3catvod.AppHolder.application

    @JvmStatic
    fun getUa(): String = UA_STR

    @JvmStatic
    fun getCookie(): String = ""

    @JvmStatic
    fun getHeaders(): Map<String, String> = mapOf("User-Agent" to UA_STR)

    @JvmStatic
    fun getDeviceId(): String = "m3catvod-device"

    @JvmStatic
    fun getAndroidId(): String = "m3catvod-android"

    @JvmStatic
    fun getMac(): String = "02:00:00:00:00:00"

    @JvmStatic
    fun getImei(): String = ""

    @JvmStatic
    fun getOaid(): String = ""

    @JvmStatic
    fun getCacheDir(): java.io.File = com.m3catvod.AppHolder.application.cacheDir

    @JvmStatic
    fun getFilesDir(): java.io.File = com.m3catvod.AppHolder.application.filesDir
}
