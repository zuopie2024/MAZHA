package com.m3catvod

import android.app.Activity
import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import kotlinx.coroutines.GlobalScope
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Adaptive Grip Engine：从左/右手握持推断出来的「交互侧」。
 *
 * 能力边界（只使用公开 API，实话写在这里）：
 *  - MotionEvent / Flutter 指针事件：能拿到位置、接触半径（系统真的给了才有）；拿不到手掌压力、
 *    电容原始数据、系统级握姿；
 *  - 加速度计 + 陀螺仪：只用来判断「设备是否稳定放置 / 有没有在动」，**不用倾斜方向猜左右手**；
 *  - WindowManager 窗口尺寸（dp）：判断展开 / 合屏；
 *  - 无障碍服务不碰。
 *
 * 因此这里输出的是「带置信度的推断」，不是系统真值；置信度不足时保持原状态。
 */
object GripEngine : SensorEventListener {

    private const val TAG = "GripEngine"
    private const val CHANNEL = "m3catvod/grip"
    private const val EVENTS = "m3catvod/grip_events"

    private const val TICK_MS = 100L
    private const val SWITCH_HOLD_MS = 1000L      // 稳定握持 1 秒才切换
    private const val SWITCH_COOLDOWN_MS = 1200L  // 两次切换之间的冷却，防抖
    private const val CONFIDENT = 0.55f           // 候选要过这条线
    private const val HYSTERESIS = 0.12f          // 当前状态要保持的领先量
    private const val DECAY = 0.94f
    private const val DESK_IDLE_MS = 4000L

    enum class GripState { LEFT_HAND, RIGHT_HAND, BOTH_HANDS, DESK_MODE }

    private val pool = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var sink: EventChannel.EventSink? = null
    private var appContext: Context? = null
    private var activity: Activity? = null
    private var sensorManager: SensorManager? = null

    private var suppressed = 0

    private var gripLeft = 0f
    private var gripRight = 0f
    private var opLeft = 0f
    private var opRight = 0f

    // 第一版的落点打分：贴边/半屏按压直接指定对应侧（不留中间档）
    private var posLeftUntil = 0L
    private var posRightUntil = 0L
    private var left = 0f
    private var right = 0f
    private var both = 0f

    private var state = GripState.DESK_MODE
    private var lastValid: GripState? = null
    private var candidate = GripState.DESK_MODE
    private var candidateSince = 0L
    private var lastTouchAt = 0L
    private var lastEmitAt = 0L
    private var lastSwitchAt = 0L
    private var switches = 0
    private var misfires = 0

    private var accelMag = 9.8f
    private var gyroEnergy = 0f
    private var compact = false
    private var lastMetricsAt = 0L
    private var lastWidthDp = 0

    /** Jetpack WindowManager 报告的折叠状态；null = 这台设备没有折叠能力。 */
    private var foldingState: androidx.window.layout.FoldingFeature.State? = null
    private var foldKnown = false
    private var foldJob: kotlinx.coroutines.Job? = null

    private var running = false

    fun attach(messenger: BinaryMessenger, act: Activity, context: Context) {
        activity = act
        Log.i(
            "M3CatVod",
            "GRIP activity write act=" + System.identityHashCode(act).toString(16) +
                " cls=" + act.javaClass.simpleName + " thread=" + Thread.currentThread().name +
                " t=" + android.os.SystemClock.elapsedRealtime()
        )
        appContext = context.applicationContext
        sensorManager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager

        EventChannel(messenger, EVENTS).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
                start()
            }

            override fun onCancel(arguments: Any?) {
                sink = null
                stop()
            }
        })

        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            pool.execute {
                val out: Any? = try {
                    when (call.method) {
                        "start" -> {
                            start()
                            snapshot()
                        }
                        "stop" -> {
                            stop()
                            snapshot()
                        }
                        "feed" -> {
                            onPointer(call)
                            null
                        }
                        "state" -> snapshot()
                        else -> throw IllegalArgumentException("unknown ${call.method}")
                    }
                } catch (t: Throwable) {
                    main.post { result.error("grip", t.message ?: t.toString(), null) }
                    return@execute
                }
                main.post { result.success(out) }
            }
        }
    }

    // ---- 生命周期 -------------------------------------------------------

    @Synchronized
    private fun start() {
        if (running) return
        running = true
        sensorManager?.let { sm ->
            sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
                sm.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
            }
            sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)?.let {
                sm.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
            }
        }
        main.postDelayed(ticker, TICK_MS)
        updateWindowMetrics()
        Log.i(TAG, "start compact=$compact")
    }

    @Synchronized
    private fun stop() {
        if (!running) return
        running = false
        sensorManager?.unregisterListener(this)
        main.removeCallbacks(ticker)
        Log.i(TAG, "stop")
    }

    fun onResume() {
        updateWindowMetrics()
        if (sink != null) start()
    }

    fun onPause() {
        if (sink == null) stop()
    }

    private val ticker = object : Runnable {
        override fun run() {
            tick()
            if (running) main.postDelayed(this, TICK_MS)
        }
    }

    // ---- 传感器：只做稳定性判断，不猜左右手 -----------------------------

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_ACCELEROMETER -> {
                val v = event.values
                accelMag = kotlin.math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
            }
            Sensor.TYPE_GYROSCOPE -> {
                val v = event.values
                val e = abs(v[0]) + abs(v[1]) + abs(v[2])
                gyroEnergy = gyroEnergy * 0.8f + e * 0.2f
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    // ---- 窗口尺寸（公开 API）-------------------------------------------

    private fun updateWindowMetrics() {
        val a = activity ?: return
        Log.i(
            "M3CatVod",
            "GRIP activity read act=" + System.identityHashCode(a).toString(16) +
                " thread=" + Thread.currentThread().name + " t=" + android.os.SystemClock.elapsedRealtime()
        )
        // 先看「当前窗口真实宽度」：合盖后应用搬到外屏，窗口只有 ~369dp，
        // 这种窄窗无论折叠状态怎么报都必须居中，否则底栏会被裁掉一截。
        val wDp = try {
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                val b = a.windowManager.currentWindowMetrics.bounds
                (b.width() / a.resources.displayMetrics.density).toInt()
            } else {
                a.resources.configuration.screenWidthDp
            }
        } catch (t: Throwable) {
            a.resources.configuration.screenWidthDp
        }
        val sw = a.resources.configuration.let { min(it.screenWidthDp, it.screenHeightDp) }
        lastWidthDp = wDp
        compact = when {
            wDp in 1..499 -> true
            foldKnown -> {
                // 有折叠能力：只有处于展开（FLAT / HALF_OPENED）时才启用握姿跟随。
                val st = foldingState
                val expanded = st == androidx.window.layout.FoldingFeature.State.FLAT ||
                    st == androidx.window.layout.FoldingFeature.State.HALF_OPENED
                !expanded
            }
            else -> sw < 600
        }
    }

    private fun observeFold(a: Activity) {
        if (foldJob != null) return
        try {
            val tracker = androidx.window.layout.WindowInfoTracker.getOrCreate(a)
            foldJob = GlobalScope.launch(
                kotlinx.coroutines.Dispatchers.Main.immediate,
            ) {
                tracker.windowLayoutInfo(a).collect { info ->
                    val f = info.displayFeatures
                        .filterIsInstance<androidx.window.layout.FoldingFeature>()
                        .firstOrNull()
                    foldKnown = true
                    foldingState = f?.state
                    updateWindowMetrics()
                }
            }
            Log.i(TAG, "fold observer attached")
        } catch (t: Throwable) {
            Log.w(TAG, "fold api unavailable: ${t.message}")
        }
    }

    // ---- 指针输入 -------------------------------------------------------
    //
    // 关键区分：手掌托机（支撑手）通常几乎不在屏上留下触点，真正留下大量
    // 触点的是「操作手」。所以不能把「触点在哪一侧」当成握持侧，否则
    // 「左手托机 + 右手操作」会被判成右手握持。
    //
    // 两路证据：
    //   1) 贴边 + 几乎不动 + 停住 >=300ms  → 支撑手（grip），权威
    //   2) 有位移的滑动 / 半屏点按        → 操作手（op），用来反推
    //      展开态下操作手在对侧 ⇒ 支撑手在本侧（右手操作 ⇒ 左手托机）

    private class PStat(
        val downX: Float,
        val downT: Long,
        var lx: Float,
        var ly: Float,
        val w: Float,
        var travel: Float = 0f,
    )

    private val pointers = HashMap<Int, PStat>()

    private fun onPointer(call: MethodCall) {
        val x = (call.argument<Number>("x") ?: return).toFloat()
        val y = (call.argument<Number>("y") ?: 0).toFloat()
        val w = (call.argument<Number>("w") ?: return).toFloat()
        val radius = (call.argument<Number>("r") ?: 0).toFloat()
        val action = (call.argument<Number>("a") ?: 1).toInt()
        val pid = (call.argument<Number>("i") ?: 0).toInt()
        if (w <= 0f) return
        val nx = (x / w).coerceIn(0f, 1f)
        val weight = 1f + min(radius, 0.08f) * 8f
        val now = System.currentTimeMillis()
        lastTouchAt = now

        when (action) {
            0 -> {
                pointers[pid] = PStat(x, now, x, y, w)
                // 第一版行为：落点决定优先侧。外侧窄带权重最高，其次是半屏。
                when {
                    nx < 0.30f -> posLeftUntil = now + 2600L
                    nx > 0.70f -> posRightUntil = now + 2600L
                }
            }
            1 -> {
                val p = pointers[pid] ?: PStat(x, now, x, y, w).also { pointers[pid] = it }
                p.travel += hypot(x - p.lx, y - p.ly)
                p.lx = x
                p.ly = y
                // 明显在划：这是操作手，按它所在的半屏记操作证据
                if (p.travel > w * 0.05f) {
                    if (nx < 0.5f) opLeft += 0.07f * weight else opRight += 0.07f * weight
                }
            }
            else -> {
                val p = pointers.remove(pid)
                if (p != null) {
                    p.travel += hypot(x - p.lx, y - p.ly)
                    val dwell = now - p.downT
                    val still = p.travel < w * 0.05f
                    val downNx = (p.downX / w).coerceIn(0f, 1f)
                    val edge = downNx < 0.10f || downNx > 0.90f
                    when {
                        // 贴着边框按住不动：这就是托着机身的那只手
                        still && dwell >= 300L && edge -> {
                            if (downNx < 0.5f) gripLeft += 0.60f * weight
                            else gripRight += 0.60f * weight
                        }
                        // 半屏点按 / 拖动：操作手
                        still -> {
                            if (nx < 0.5f) opLeft += 0.15f * weight else opRight += 0.15f * weight
                        }
                        else -> {
                            if (nx < 0.5f) opLeft += 0.12f * weight else opRight += 0.12f * weight
                        }
                    }
                }
            }
        }

        gripLeft = min(gripLeft, 3f)
        gripRight = min(gripRight, 3f)
        opLeft = min(opLeft, 3f)
        opRight = min(opRight, 3f)
        left = min(left, 3f)
        right = min(right, 3f)
    }

    // ---- 融合与迟滞 -----------------------------------------------------

    private fun tick() {
        val now = System.currentTimeMillis()
        // 窗口可能被搬到另一块屏（合盖 / 展开），每秒重新量一次，变了就打日志。
        if (now - lastMetricsAt >= 1000L) {
            lastMetricsAt = now
            val before = compact
            updateWindowMetrics()
            if (before != compact) Log.i(TAG, "metrics compact=$compact wDp=$lastWidthDp")
        }
        gripLeft *= DECAY; gripRight *= DECAY
        opLeft *= DECAY; opRight *= DECAY
        // pos 用时间窗保持，不参与衰减
        both *= DECAY

        // 贴边按住的这段「持续接触」本身就是握持证据：只要手指还压在边框附近
        // 且几乎没移动，就每一拍续一次，否则分数会衰减到阈值以下、永远切不过去。
        for (p in pointers.values) {
            if (now - p.downT < 250L) continue
            if (p.travel > p.w * 0.05f) continue
            val nx = (p.lx / p.w).coerceIn(0f, 1f)
            when {
                nx < 0.10f -> gripLeft = max(gripLeft, 0.75f)
                nx > 0.90f -> gripRight = max(gripRight, 0.75f)
            }
        }

        // 第一版语义：贴合落点的分数直接参与选择，保证「只有左或右」且反应快。
        left = max(gripLeft, if (now < posLeftUntil) 0.85f else 0f)
        right = max(gripRight, if (now < posRightUntil) 0.85f else 0f)
        both = min(left, right)

        val desk = now - lastTouchAt > DESK_IDLE_MS &&
            abs(accelMag - 9.8f) < 0.7f && gyroEnergy < 0.08f

        val confidentLeft = left >= CONFIDENT && left > right + HYSTERESIS
        val confidentRight = right >= CONFIDENT && right > left + HYSTERESIS
        val conflicting = left >= CONFIDENT && right >= CONFIDENT

        val next: GripState = when {
            desk -> GripState.DESK_MODE
            // 两侧同时有可靠握持证据 / 证据冲突 → UNKNOWN：保持上一次有效状态
            conflicting -> state
            confidentLeft -> GripState.LEFT_HAND
            confidentRight -> GripState.RIGHT_HAND
            // 证据不足（含只有操作、没有握持证据的情况）→ UNKNOWN：保持
            else -> state
        }

        if (next != candidate) {
            candidate = next
            candidateSince = now
        }

        val sustained = now - candidateSince >= SWITCH_HOLD_MS
        val cooled = now - lastSwitchAt >= SWITCH_COOLDOWN_MS
        if (candidate != state && sustained && cooled) {
            val latency = now - candidateSince
            lastSwitchAt = now
            if (candidate != GripState.DESK_MODE) lastValid = candidate
            state = candidate
            switches++
            Log.i(TAG, "switch -> ${state.name} eff=${effName()} conf=${"%.2f".format(conf())} " +
                "gl=${"%.2f".format(gripLeft)} gr=${"%.2f".format(gripRight)} " +
                "ol=${"%.2f".format(opLeft)} or=${"%.2f".format(opRight)} " +
                "latency=${latency}ms switches=$switches misfires=$misfires " +
                "compact=$compact verdict=${verdict()}")
        } else if (candidate != state && sustained && !cooled) {
            // 冷却期内想切：记一次「被抑制的切换」，说明存在抖动风险
            suppressed++
        }

        if (now - lastEmitAt >= 500L) {
            lastEmitAt = now
            val s = sink ?: return
            main.post { s.success(snapshot()) }
        }
    }

    private fun conf(): Float = when (state) {
        GripState.LEFT_HAND -> left
        GripState.RIGHT_HAND -> right
        GripState.BOTH_HANDS -> both
        GripState.DESK_MODE -> max(left, max(right, both))
    }.coerceIn(0f, 1f)

    /** 实际驱动布局的握持侧：BOTH / DESK 沿用当前握持侧。 */
    private fun effName(): String = when (state) {
        GripState.LEFT_HAND -> GripState.LEFT_HAND.name
        GripState.RIGHT_HAND -> GripState.RIGHT_HAND.name
        else -> (lastValid ?: GripState.DESK_MODE).name
    }

    private fun snapshot(): Map<String, Any?> {
        // 只有 LEFT / RIGHT 会驱动布局；BOTH_HANDS 与 DESK_MODE 一律沿用「当前握持侧」，
        // 不做居中跳变（用户明确要求：双手/桌面保持当前 HAND）。
        val effective = when (state) {
            GripState.LEFT_HAND -> GripState.LEFT_HAND
            GripState.RIGHT_HAND -> GripState.RIGHT_HAND
            else -> lastValid ?: GripState.DESK_MODE
        }
        return mapOf(
            "state" to state.name,
            "effective" to effective.name,
            "confidence" to conf().toDouble(),
            "compact" to compact,
            "latency" to if (candidateSince == 0L) 0L else System.currentTimeMillis() - candidateSince,
            "switches" to switches,
            "misfires" to misfires,
            "suppressed" to suppressed,
            "left" to left.toDouble(),
            "right" to right.toDouble(),
            "both" to both.toDouble(),
            "gripLeft" to gripLeft.toDouble(),
            "gripRight" to gripRight.toDouble(),
            "opLeft" to opLeft.toDouble(),
            "opRight" to opRight.toDouble(),
            "verdict" to verdict(),
            "accel" to accelMag.toDouble(),
            "gyro" to gyroEnergy.toDouble(),
        )
    }

    /** 当前内部判定：LEFT / RIGHT / UNKNOWN（UNKNOWN 只会保持上一次有效状态）。 */
    private fun verdict(): String {
        val lg = gripLeft >= CONFIDENT
        val rg = gripRight >= CONFIDENT
        return when {
            lg && rg -> "UNKNOWN(conflict)"
            lg && gripLeft > gripRight + HYSTERESIS -> "LEFT"
            rg && gripRight > gripLeft + HYSTERESIS -> "RIGHT"
            else -> "UNKNOWN(insufficient)"
        }
    }
}
