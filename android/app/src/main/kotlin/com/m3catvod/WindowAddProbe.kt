package com.m3catvod

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.util.Log
import android.view.Display
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager

/**
 * M0-4 观察代码（只读，不接管）：
 * 目标 —— 拿到「请输入Token」这类第三方原生 Dialog 在 `WindowManager.addView` 时刻的真实调用栈。
 *
 * 手段说明（为什么不是 Xposed/Frida）：
 * `Dialog` 在构造时用**它自己的 context** 调 `getSystemService(WINDOW_SERVICE)` 取 WindowManager，
 * 而这个 context（ContextThemeWrapper）的 base 链最终指向 MainActivity。因此在 MainActivity 覆盖
 * `getSystemService`，返回一个「先打印调用栈、再原样转发」的 WindowManager 代理，就能在不 root、
 * 不注入、不改系统框架的前提下，在目标方法执行时记录 Java 调用栈。
 * 代理对每个方法只做转发：不改返回值、不改调用顺序、不吞异常、不改变 Dialog 的显示/按钮/取消行为。
 *
 * 只在前 [MAX_DUMPS] 次 addView 上打印，避免刷屏拖慢主线程。
 */
object WindowAddProbe {

    /** 关掉它即恢复原样（不装代理），用于对比与回归。 */
    const val ENABLED = true

    private const val TAG = "M3CatVod"
    private const val MAX_DUMPS = 6
    private const val STACK_DEPTH = 24

    private var dumps = 0
    @Volatile private var reported = false

    /** 只做「能不能拿到反射 Method 对象」的可行性取证（不调用、不拦截）。 */
    fun checkReflectionOnce() {
        if (reported) return
        reported = true
        try {
            val cls = Class.forName("android.view.WindowManagerGlobal")
            val addView = cls.declaredMethods.firstOrNull { it.name == "addView" }
            val instance = runCatching { cls.getDeclaredMethod("getInstance").invoke(null) }.getOrNull()
            Log.i(TAG, "WINDOW PROBE wmg class=ok addView=${addView != null} instance=${instance != null}")
            Log.i(TAG, "WINDOW PROBE note: 反射可见 != 可拦截；本实验用 Context.getSystemService 代理取调用栈")
        } catch (t: Throwable) {
            Log.w(TAG, "WINDOW PROBE wmg unavailable ${t.javaClass.simpleName}: ${t.message}")
        }
    }

    fun wrap(self: Activity, base: WindowManager): WindowManager = object : WindowManager {

        @Suppress("DEPRECATION")
        override fun getDefaultDisplay(): Display = base.defaultDisplay

        override fun getCurrentWindowMetrics() = base.currentWindowMetrics

        override fun getMaximumWindowMetrics() = base.maximumWindowMetrics

        override fun addView(view: View, params: ViewGroup.LayoutParams) {
            dump(self, view, params)
            base.addView(view, params)
        }

        override fun updateViewLayout(view: View, params: ViewGroup.LayoutParams) {
            base.updateViewLayout(view, params)
        }

        override fun removeView(view: View) {
            base.removeView(view)
        }

        override fun removeViewImmediate(view: View) {
            base.removeViewImmediate(view)
        }
    }

    private fun chain(ctx: Context?, self: Activity): String {
        val sb = StringBuilder()
        var cur = ctx
        var depth = 0
        while (cur != null && depth < 6) {
            if (sb.isNotEmpty()) sb.append(" > ")
            sb.append(cur.javaClass.simpleName).append('@').append(Integer.toHexString(System.identityHashCode(cur)))
            if (cur === self) {
                sb.append("(SELF)")
                return sb.toString()
            }
            cur = (cur as? ContextWrapper)?.baseContext
            depth++
        }
        return sb.toString()
    }

    private fun dump(self: Activity, view: View, params: ViewGroup.LayoutParams) {
        if (dumps >= MAX_DUMPS) return
        dumps++
        val lp = params as? WindowManager.LayoutParams
        val viewCtx = runCatching { view.context }.getOrNull()
        Log.i(
            TAG,
            "WINDOW ADD #$dumps view=${view.javaClass.name} type=${lp?.type} " +
                "paramsToken=${lp?.token?.javaClass?.simpleName} self=${self.javaClass.simpleName}@" +
                Integer.toHexString(System.identityHashCode(self)) +
                " chain=[${chain(viewCtx, self)}] thread=${Thread.currentThread().name}"
        )
        Throwable().stackTrace.take(STACK_DEPTH).forEachIndexed { i, e ->
            Log.i(TAG, "WINDOW ADD   at$i ${e.className}.${e.methodName}(${e.fileName}:${e.lineNumber})")
        }
    }
}
