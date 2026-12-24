package com.m3catvod

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.view.WindowManager
import java.util.concurrent.atomic.AtomicInteger

/**
 * R0-1：第三方站点（jar / JS）会往**宿主进程**里塞原生窗口（例如「请输入Token」的 AlertDialog）。
 *
 * 现象：Flutter 侧页面显示完全正常（Widget 命中链在 `test/detail_scroll_tap_test.dart` 里是通的），
 * 但点击事件全被这个原生窗口吃掉；蜘蛛调用 10 s 超时后窗口不会自己关闭，于是「详情页滚动后点不动」。
 * 真机证据：`uiautomator dump` 看到 `android.widget.EditText` + 3 个 `android.widget.Button`，
 * `dumpsys window windows` 里多出一个 `ty=BASE_APPLICATION fmt=TRANSLUCENT` 的 MainActivity 窗口。
 *
 * 策略（可复现、可回滚、不是掩盖问题）：
 * 1. 正常状态本进程只有 **1** 个窗口（`DecorView`，实测 `count=1`）；
 * 2. 一旦连续 [STRAY_TICKS] 次检测到 `count >= 2`，说明有第三方窗口盖上来；
 * 3. 此时对当前 Activity 执行一次 `recreate()` —— 第三方窗口挂在 Activity 的 window token 上，
 *    Activity 重建后这些窗口连同其静态引用一起失效，页面回到可用状态；并在 logcat 留下
 *    `APP WINDOW GUARD` 记录（次数、窗口明细），便于后续定位是哪个站点。
 *
 * 只重建一次（[RECREATE_COOLDOWN_MS] 冷却），不会循环重建；也不动 Flutter 的命中区、不加延时。
 */
object AppWindowGuard {

    private const val TAG = "M3CatVod"
    private const val INTERVAL_MS = 1200L
    private const val STRAY_TICKS = 3
    private const val RECREATE_COOLDOWN_MS = 30_000L

    private val handler = Handler(Looper.getMainLooper())
    private var started = false
    private var strayTicks = 0
    private var lastSignature = ""
    private var lastRecreateAt = 0L
    private var recreates = 0
    /** Windows that belong to our own Spider host (dialogs / internal web activity). */
    private val ownedWindows = AtomicInteger(0)

    /** Called before showing a host-owned dialog so the stray-window detector ignores it. */
    fun enterOwnedWindow() {
        ownedWindows.incrementAndGet()
    }

    fun exitOwnedWindow() {
        ownedWindows.updateAndGet { value -> if (value > 0) value - 1 else 0 }
    }

    private val tick = object : Runnable {
        override fun run() {
            try {
                inspect()
            } catch (t: Throwable) {
                Log.w(TAG, "APP WINDOW GUARD failed: ${t.javaClass.simpleName}: ${t.message}")
            }
            handler.postDelayed(this, INTERVAL_MS)
        }
    }

    fun start() {
        if (started) return
        started = true
        handler.postDelayed(tick, INTERVAL_MS)
        Log.i(TAG, "APP WINDOW GUARD started interval=${INTERVAL_MS}ms strayTicks=${STRAY_TICKS}")
    }

    fun stop() {
        started = false
        handler.removeCallbacks(tick)
    }

    private fun inspect() {
        if (ownedWindows.get() > 0) {
            strayTicks = 0
            return
        }
        val views = viewsOf() ?: return
        val signature = describe(views)
        if (signature != lastSignature) {
            lastSignature = signature
            Log.i(TAG, "APP WINDOW GUARD count=${views.size} $signature")
        }
        if (views.size < 2) {
            strayTicks = 0
            return
        }
        strayTicks++
        if (strayTicks < STRAY_TICKS) return
        strayTicks = 0
        val now = System.currentTimeMillis()
        if (now - lastRecreateAt < RECREATE_COOLDOWN_MS) return
        val activity = activityOf(views.last()) ?: activityOf(views.first())
        if (activity == null) {
            Log.w(TAG, "APP WINDOW GUARD stray window but no activity found")
            return
        }
        lastRecreateAt = now
        recreates++
        Log.w(TAG, "APP WINDOW GUARD recreate=${recreates} activity=${activity.javaClass.simpleName} windows=${views.size} $signature")
        activity.recreate()
    }

    private fun describe(views: List<View>): String {
        val sb = StringBuilder()
        for ((index, view) in views.withIndex()) {
            val params = view.layoutParams as? WindowManager.LayoutParams
            sb.append("|#").append(index)
                .append(' ').append(view.javaClass.simpleName)
                .append(" title=").append(params?.title?.toString()?.take(28) ?: "-")
                .append(" ty=").append(params?.type ?: -1)
                .append(" act=").append(activityOf(view)?.javaClass?.simpleName ?: "-")
                .append(' ')
        }
        return sb.toString()
    }

    private fun activityOf(view: View): Activity? {
        var ctx: Context? = view.context
        var guard = 0
        while (ctx != null && guard++ < 8) {
            if (ctx is Activity) return ctx
            ctx = (ctx as? ContextWrapper)?.baseContext
        }
        return null
    }

    private fun viewsOf(): List<View>? = try {
        val clazz = Class.forName("android.view.WindowManagerGlobal")
        val instance = clazz.getMethod("getInstance").invoke(null)
        val field = clazz.getDeclaredField("mViews")
        field.isAccessible = true
        when (val value = field.get(instance)) {
            is List<*> -> value.filterIsInstance<View>()
            is Array<*> -> value.filterIsInstance<View>()
            else -> null
        }
    } catch (t: Throwable) {
        Log.w(TAG, "APP WINDOW GUARD reflect failed: ${t.javaClass.simpleName}")
        null
    }
}
