package com.m3catvod

import android.webkit.CookieManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * WebView 与 Dart 之间的 cookie 桥：网页登录完成后由 Dart 侧取 pan.quark.cn 的 cookie。
 */
object CookieBridge {
    private const val CHANNEL = "m3catvod/cookies"

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "get" -> {
                    val url = call.argument<String>("url") ?: ""
                    result.success(CookieManager.getInstance().getCookie(url) ?: "")
                }
                "set" -> {
                    val url = call.argument<String>("url") ?: ""
                    val value = call.argument<String>("value") ?: ""
                    CookieManager.getInstance().setCookie(url, value)
                    CookieManager.getInstance().flush()
                    result.success(true)
                }
                "clear" -> {
                    CookieManager.getInstance().removeAllCookies(null)
                    CookieManager.getInstance().flush()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
