package com.m3catvod

import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.ContextWrapper
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.EditText
import android.widget.ImageView
import android.widget.TextView

/**
 * M0 定位实验（C1 / C2 / C3）：只**观察**「第三方原生 Dialog 是谁建的、拿的是哪个 Activity」。
 *
 * 硬约束（m77534）：
 * - 不改 [com.github.catvod.crawler.Spider.getActivity] 的返回行为；
 * - 不改 `Runtime.dialog()` / `Host.dialog()` 行为；
 * - 不关闭 / 不替换第三方 Dialog；不改 [AppWindowGuard] 的触发条件；
 * - 日志**不记录** Token / Cookie / 二维码内容：EditText 只记 hint 与是否为空，不记用户输入。
 *
 * 三条证据通道：
 * 1. `LayoutInflater.Factory2`：站点用 Activity 的 inflater 建 Dialog 内容时，能看到每个控件与
 *    `onCreateView` 的调用栈（C1 / C3 判定）；返回 null 表示「不接管」，行为与未安装时完全一致。
 * 2. `Application.ActivityLifecycleCallbacks`：记录本进程内所有 Activity 的创建/销毁（C2 判定）。
 * 3. 窗口轮询（500 ms，独立于 AppWindowGuard）：记录每个窗口的 `type` / `token` 身份 /
 *    根视图 Context 类与实例身份 / 控件树摘要（C2 / C3 判定）。
 */
object HostSourceProbe {

    private const val TAG = "M3CatVod"
    private const val PREFIX = "HOST PROBE"
    private const val INTERVAL_MS = 500L
    private const val SAMPLE_GAP_MS = 300L
    private const val MAX_SCANS = 5
    private const val SCAN_EPISODE_MS = 6000L

    private val handler = Handler(Looper.getMainLooper())
    private var started = false
    private var selfActivity: Activity? = null
    private var lastSignature = ""
    private var scanEpisodeAt = 0L
    private var scanCount = 0

    fun install(activity: Activity) {
        if (started) return
        started = true
        selfActivity = activity
        installFactory(activity)
        registerLifecycle(activity.application)
        handler.postDelayed(sweepRunnable, INTERVAL_MS)
        Log.i(
            TAG,
            "$PREFIX installed self=${identity(activity)} app=${identity(activity.application)}" +
                " thread=${Thread.currentThread().name} t=${SystemClock.elapsedRealtime()}"
        )
    }

    // ---------------------------------------------------------------- C1 / C3：inflate 观察

    private fun installFactory(activity: Activity) {
        val inflater = activity.layoutInflater
        val previous = inflater.factory2
        inflater.factory2 = object : LayoutInflater.Factory2 {
            override fun onCreateView(
                parent: View?,
                name: String,
                context: Context,
                attrs: android.util.AttributeSet
            ): View? {
                // 只记录，不接管：返回 null 让系统按默认逻辑创建视图，行为与未安装时一致。
                val stack = callerStack(10)
                Log.i(
                    TAG,
                    "$PREFIX inflate name=$name ctx=${identity(context)} parent=${parent?.javaClass?.simpleName ?: "-"}" +
                        " t=${SystemClock.elapsedRealtime()} thread=${Thread.currentThread().name}\n$stack"
                )
                return null
            }

            override fun onCreateView(name: String, context: Context, attrs: android.util.AttributeSet): View? =
                onCreateView(null, name, context, attrs)
        }
        Log.i(TAG, "$PREFIX factory2 installed previous=${previous?.javaClass?.name ?: "none"}")
    }

    // ---------------------------------------------------------------- C2：Activity 实例登记

    private fun registerLifecycle(app: Application) {
        app.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {
                Log.i(TAG, "$PREFIX activity created ${identity(activity)} task=${activity.taskId}")
            }

            override fun onActivityStarted(activity: Activity) {
                Log.i(TAG, "$PREFIX activity started ${identity(activity)}")
            }

            override fun onActivityResumed(activity: Activity) {
                Log.i(TAG, "$PREFIX activity resumed ${identity(activity)}")
            }

            override fun onActivityPaused(activity: Activity) = Unit
            override fun onActivityStopped(activity: Activity) = Unit
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit

            override fun onActivityDestroyed(activity: Activity) {
                Log.i(TAG, "$PREFIX activity destroyed ${identity(activity)}")
            }
        })
        Log.i(TAG, "$PREFIX lifecycle registered")
    }

    // ---------------------------------------------------------------- C2 / C3：窗口轮询

    private val sweepRunnable = object : Runnable {
        override fun run() {
            try {
                sweep()
            } catch (t: Throwable) {
                Log.w(TAG, "$PREFIX sweep failed: ${t.javaClass.simpleName}: ${t.message}")
            }
            handler.postDelayed(this, INTERVAL_MS)
        }
    }

    private fun sweep() {
        val views = viewsOf() ?: return
        val signature = views.joinToString("|") { view ->
            val params = view.layoutParams as? WindowManager.LayoutParams
            "${view.javaClass.simpleName}:${params?.type}:${identity(view.context)}"
        }
        if (signature == lastSignature) return
        lastSignature = signature
        Log.i(TAG, "$PREFIX windows count=${views.size} self=${identity(selfActivity)} t=${SystemClock.elapsedRealtime()}")
        views.forEachIndexed { index, view ->
            val params = view.layoutParams as? WindowManager.LayoutParams
            val ctx = view.context
            val owner = activityOf(view)
            Log.i(
                TAG,
                "$PREFIX win#$index view=${view.javaClass.name} ty=${params?.type ?: -1}" +
                    " token=${params?.token?.let { System.identityHashCode(it).toString(16) } ?: "-"}" +
                    " ctx=${identity(ctx)} ctxClass=${ctx.javaClass.name}" +
                    " owner=${identity(owner)} ownerIsSelf=${owner === selfActivity}" +
                    " title=${params?.title?.toString()?.take(24) ?: "-"}" +
                    " size=${view.width}x${view.height} vis=${view.visibility}"
            )
            dumpTree(view, 0)
        }
        // M0-2：窗口数为 2（原生 Dialog 已出现）时做有限采样，≤5 次 ×300ms，回到 1 立即停。
        maybeScan(views.size)
    }

    /**
     * 有限生命周期采样（m77671 §2C）：只在 `count>=2` 时触发，最多 [MAX_SCANS] 次、间隔 [SAMPLE_GAP_MS]，
     * 窗口回到 1 或 Dialog 消失后立刻停止；禁止全进程持续轮询。
     */
    private fun maybeScan(count: Int) {
        val self = selfActivity ?: return
        if (count < 2) {
            scanCount = 0
            return
        }
        val now = SystemClock.elapsedRealtime()
        if (now - scanEpisodeAt > SCAN_EPISODE_MS) {
            scanEpisodeAt = now
            scanCount = 0
        }
        if (scanCount >= MAX_SCANS) return
        scanCount++
        try {
            ActivityHolderScan.scan(self, "sample$scanCount/count$count")
        } catch (t: Throwable) {
            Log.w(TAG, "$PREFIX scan failed: ${t.javaClass.simpleName}: ${t.message}")
        }
        if (scanCount < MAX_SCANS) {
            handler.postDelayed({
                val next = viewsOf()?.size ?: 0
                if (next >= 2) maybeScan(next)
            }, SAMPLE_GAP_MS)
        }
    }

    private fun dumpTree(view: View, depth: Int) {
        if (depth > 5) return
        val label = when (view) {
            is Button -> "Button(text=${view.text?.toString()?.take(16) ?: ""})"
            is EditText -> "EditText(hint=${view.hint?.toString()?.take(16) ?: ""} empty=${view.text.isNullOrEmpty()})"
            is TextView -> "TextView(text=${view.text?.toString()?.take(16) ?: ""})"
            is ImageView -> "ImageView(drawable=${view.drawable?.javaClass?.simpleName ?: "null"})"
            else -> view.javaClass.simpleName
        }
        Log.i(TAG, "$PREFIX   ${"  ".repeat(depth)}$label#${System.identityHashCode(view).toString(16)}")
        val g = view as? ViewGroup ?: return
        for (i in 0 until minOf(g.childCount, 12)) {
            dumpTree(g.getChildAt(i), depth + 1)
        }
    }

    // ---------------------------------------------------------------- utils

    private fun identity(obj: Any?): String =
        if (obj == null) "-" else "${obj.javaClass.simpleName}@${System.identityHashCode(obj).toString(16)}"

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
        Log.w(TAG, "$PREFIX reflect failed: ${t.javaClass.simpleName}")
        null
    }

    private fun callerStack(depth: Int): String {
        val frames = Thread.currentThread().stackTrace
        val sb = StringBuilder()
        var shown = 0
        for (frame in frames) {
            val cls = frame.className
            if (cls == Thread::class.java.name || cls == HostSourceProbe::class.java.name) continue
            sb.append("$PREFIX   at ").append(cls).append('.').append(frame.methodName)
                .append('(').append(frame.fileName ?: "?").append(':').append(frame.lineNumber).append(")\n")
            if (++shown >= depth) break
        }
        return sb.toString().trimEnd()
    }
}
