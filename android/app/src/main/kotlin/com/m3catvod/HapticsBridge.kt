package com.m3catvod

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * P3-4：九级语义触觉的 Android 侧。
 *
 * 为什么不是直接用 Dart 的 `HapticFeedback`：
 * 1. `HapticFeedback` 只有 6 个原始方法，表达不了「吸附」「展开」这类语义；
 * 2. `HapticFeedback` 与 `Vibrator.vibrate()` **都不读系统的「触感反馈」开关**，
 *    只有 `View.performHapticFeedback()` 才自动尊重。本桥自读
 *    `Settings.System.HAPTIC_FEEDBACK_ENABLED`，用户关掉系统触感后一律不震。
 * 3. 一次「展开」需要「渐强 + 收尾」两段，用 `VibrationEffect.Composition`
 *    组合比连发两次 primitive 稳（连发会被系统节流或合并）。
 *
 * API 分层（minSdk 24）：
 * - API 30+：`VibrationEffect.startComposition()` + `PRIMITIVE_*`，带 scale 控制强弱；
 * - API 26–29：`createOneShot(ms, amplitude)`，用不同时长/振幅近似；
 * - API 24–25：`vibrate(ms)`（deprecated），只有时长；
 * - 全程 try/catch：触觉失败绝不能影响业务，异常只落日志并返回 false。
 *
 * 线程：`MethodChannel` 回调在主线程；`Vibrator` 调用本身是 IPC，几十微秒，
 * 不需要另开线程（也不允许在这里起 Handler 做「连发」，那会变成逐帧振动）。
 */
class HapticsBridge(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "m3catvod/haptics"
        private const val TAG = "Haptics"

        /** 九级语义名，必须与 Dart `ExpressiveHapticLevel.name` 一一对应。 */
        private val LEVELS = setOf(
            "selection", "press", "toggle", "drag", "snap",
            "expand", "success", "warning", "error",
        )
    }

    private var attached = false

    private val vibrator: Vibrator? by lazy {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val manager = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                manager?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
        } catch (t: Throwable) {
            Log.w(TAG, "vibrator unavailable", t)
            null
        }
    }

    fun attach(messenger: BinaryMessenger) {
        if (attached) return
        attached = true
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "capability" -> result.success(capability())
            "perform" -> {
                val level = call.argument<String>("level") ?: ""
                result.success(perform(level))
            }
            else -> result.notImplemented()
        }
    }

    private fun capability(): Map<String, Any> {
        val v = vibrator
        val hasVibrator = try {
            v?.hasVibrator() == true
        } catch (t: Throwable) {
            false
        }
        val amplitude = try {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && v?.hasAmplitudeControl() == true
        } catch (t: Throwable) {
            false
        }
        return mapOf(
            "hasVibrator" to hasVibrator,
            "systemHapticsEnabled" to systemHapticsEnabled(),
            "amplitudeControl" to amplitude,
            "apiLevel" to Build.VERSION.SDK_INT,
            "source" to "android",
        )
    }

    /** 系统「触感反馈」总开关。读不到时按开着处理（不因权限问题静默失效）。 */
    private fun systemHapticsEnabled(): Boolean = try {
        Settings.System.getInt(
            context.contentResolver,
            Settings.System.HAPTIC_FEEDBACK_ENABLED,
            1,
        ) != 0
    } catch (t: Throwable) {
        true
    }

    private fun perform(level: String): Boolean {
        if (level !in LEVELS) {
            Log.w(TAG, "unknown level '$level'")
            return false
        }
        val v = vibrator ?: return false
        val hasVibrator = try {
            v.hasVibrator()
        } catch (t: Throwable) {
            false
        }
        if (!hasVibrator) return false
        if (!systemHapticsEnabled()) return false
        val effect = effectFor(level, v) ?: return false
        return try {
            v.vibrate(effect)
            true
        } catch (t: Throwable) {
            Log.w(TAG, "perform failed for $level", t)
            false
        }
    }

    private fun effectFor(level: String, v: Vibrator): VibrationEffect? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            return composed(level)
        }
        // API 26–29 只有 one-shot；API 24–25 连振幅都没有。
        val spec = legacySpec(level)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val amplitude = if (v.hasAmplitudeControl()) spec.amplitude else VibrationEffect.DEFAULT_AMPLITUDE
            return VibrationEffect.createOneShot(spec.durationMs, amplitude)
        }
        @Suppress("DEPRECATION")
        return VibrationEffect.createOneShot(spec.durationMs, VibrationEffect.DEFAULT_AMPLITUDE)
    }

    /** API 30+：用 composition 表达「轻重 + 节奏」，一个档位最多两段。 */
    private fun composed(level: String): VibrationEffect {
        val composition = VibrationEffect.startComposition()
        when (level) {
            "selection" -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.6f)
            "press" -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.55f)
            "toggle" -> composition
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.5f)
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.45f, 24)
            "drag" -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.35f)
            "snap" -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.8f)
            "expand" -> composition
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_SLOW_RISE, 0.6f)
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.55f, 60)
            "success" -> composition
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.7f)
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_QUICK_RISE, 0.55f, 40)
            "warning" -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_THUD, 0.75f)
            "error" -> composition
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_QUICK_FALL, 0.8f)
                .addPrimitive(VibrationEffect.Composition.PRIMITIVE_THUD, 0.6f, 70)
            else -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.5f)
        }
        return composition.compose()
    }

    private data class LegacySpec(val durationMs: Long, val amplitude: Int)

    private fun legacySpec(level: String): LegacySpec = when (level) {
        "selection" -> LegacySpec(16L, 90)
        "press" -> LegacySpec(12L, 70)
        "toggle" -> LegacySpec(20L, 80)
        "drag" -> LegacySpec(8L, 40)
        "snap" -> LegacySpec(22L, 130)
        "expand" -> LegacySpec(30L, 100)
        "success" -> LegacySpec(26L, 120)
        "warning" -> LegacySpec(45L, 140)
        "error" -> LegacySpec(60L, 160)
        else -> LegacySpec(16L, 80)
    }
}
