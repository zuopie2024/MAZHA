package com.m3catvod

import android.util.Log
import android.util.LongSparseArray
import androidx.media3.common.C
import androidx.media3.common.Player
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * P5-3-4-α：清晰度「选择模式」的原生读取桥。
 *
 * 为什么需要它：`video_player` 的公开 Dart API 只能告诉我们「哪一档被选中」，
 * 无法区分这次选中是**自动码率**选出来的，还是**用户手动锁定**的；
 * 也无法证明「恢复自动」真的清掉了视频轨道覆盖。
 * Media3 1.9.2 的内部状态（`TrackSelectionParameters.overrides`）
 * 只存在于原生侧，而该插件没有暴露读取入口。
 *
 * 设计约束（见 `docs/roadmap/P5_3_4_ALPHA_DESIGN.md` §5）：
 * - 只读 + 唯一一个「清除视频覆盖」的写操作，两者都基于 Media3 **公开 API**；
 * - 反射仅用于拿到插件内部那个 `ExoPlayer` 实例（`FlutterEngine` 不提供插件访问器），
 *   且只调用公开方法 `getExoPlayer()`；
 * - 全程 fail-closed：任何一步拿不到 → `available=false`，Dart 侧据此停在 `unknown`，
 *   **绝不猜测**「自动」；
 * - 不缓存 Player 强引用（播放器会被切源/重新解析重建），每次调用现取现用。
 */
class QualityProbeBridge(private val engine: FlutterEngine) {

    fun attach(messenger: BinaryMessenger) {
        Log.i(TAG, "attached")
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            Log.i(TAG, "call ${call.method} playerId=${call.argument<Int>("playerId")}")
            when (call.method) {
                "probe" -> result.success(read(call.argument<Int>("playerId")))
                "clearVideoOverrides" ->
                    result.success(clearVideoOverrides(call.argument<Int>("playerId")))
                else -> result.notImplemented()
            }
        }
    }

    /** 读取当前视频覆盖策略。 */
    private fun read(playerId: Int?): Map<String, Any?> {
        val player = resolvePlayer(playerId) ?: return unavailable(NOT_READY)
        return try {
            val params = player.trackSelectionParameters
            var hasVideoOverride = false
            for (entry in params.overrides.entries) {
                if (entry.value.type == C.TRACK_TYPE_VIDEO) {
                    hasVideoOverride = true
                    break
                }
            }
            val videoDisabled = params.disabledTrackTypes.contains(C.TRACK_TYPE_VIDEO)
            Log.i(TAG, "probe ok override=$hasVideoOverride videoDisabled=$videoDisabled")
            mapOf(
                "available" to true,
                "hasVideoOverride" to hasVideoOverride,
                "videoDisabled" to videoDisabled,
                "reason" to "",
            )
        } catch (t: Throwable) {
            Log.i(TAG, "probe failed: ${t.javaClass.simpleName}")
            unavailable("quality_probe_failed")
        }
    }

    /** 只清除视频轨道覆盖，不动音频/字幕覆盖，也不动 disabled 标记。 */
    private fun clearVideoOverrides(playerId: Int?): Map<String, Any?> {
        val player = resolvePlayer(playerId) ?: return unavailable(NOT_READY)
        return try {
            val builder = player.trackSelectionParameters.buildUpon()
            builder.clearOverridesOfType(C.TRACK_TYPE_VIDEO)
            player.trackSelectionParameters = builder.build()
            // 写完立刻回读：清没清掉由下一次 read() 的真实状态说话。
            read(playerId)
        } catch (t: Throwable) {
            Log.i(TAG, "clear failed: ${t.javaClass.simpleName}")
            unavailable("quality_clear_failed")
        }
    }

    private fun unavailable(reason: String): Map<String, Any?> = mapOf(
        "available" to false,
        "hasVideoOverride" to null,
        "videoDisabled" to null,
        "reason" to reason,
    )

    /**
     * 从 FlutterEngine 拿到 `video_player_android` 为这个 `playerId` 创建的 ExoPlayer。
     *
     * 链路：`engine.plugins`（`PluginRegistry`）→ 反射调公开的 `get(Class)` →
     * `VideoPlayerPlugin` → 私有字段 `videoPlayers`（`LongSparseArray<VideoPlayer>`）→
     * 公开方法 `getExoPlayer()`。只新增读取，不替换插件的任何行为。
     */
    private fun resolvePlayer(playerId: Int?): Player? {
        if (playerId == null) return null.also { Log.i(TAG, "resolve: no playerId") }
        return try {
            val registry = engine.plugins
            val pluginClass = Class.forName(VIDEO_PLAYER_PLUGIN)
            val plugin = firstPlugin(registry, pluginClass)
                ?: return null.also {
                    Log.i(TAG, "resolve: no plugin in ${registry.javaClass.name}")
                }
            val field = pluginClass.declaredFields.firstOrNull {
                LongSparseArray::class.java.isAssignableFrom(it.type)
            } ?: return null.also { Log.i(TAG, "resolve: no LongSparseArray field") }
            field.isAccessible = true
            @Suppress("UNCHECKED_CAST")
            val players = field.get(plugin) as? LongSparseArray<Any>
                ?: return null.also { Log.i(TAG, "resolve: videoPlayers type mismatch") }
            val videoPlayer = players.get(playerId.toLong())
                ?: return null.also { Log.i(TAG, "resolve: no player $playerId (size=${players.size()})") }
            val exo = videoPlayer.javaClass.getMethod("getExoPlayer").invoke(videoPlayer)
            exo as? Player
        } catch (t: Throwable) {
            Log.i(TAG, "resolve failed: ${t.javaClass.simpleName}: ${t.message}")
            null
        }
    }

    /** 在 registry 上找 `get(Class)` 并取插件实例；方法名可能被 R8 改名，故按签名找。 */
    private fun firstPlugin(registry: Any, pluginClass: Class<*>): Any? {
        val candidates = findGetters(registry.javaClass)
        for (method in candidates) {
            try {
                method.isAccessible = true
                val value = method.invoke(registry, pluginClass)
                if (value != null) return value
            } catch (_: Throwable) {
                // 换下一个候选
            }
        }
        return null
    }

    /** 收集所有「单参数、参数类型是 Class」的方法（含父类与接口），名字优先 `get`。 */
    private fun findGetters(type: Class<*>): List<java.lang.reflect.Method> {
        val all = LinkedHashSet<java.lang.reflect.Method>()
        var current: Class<*>? = type
        while (current != null && current != Any::class.java) {
            all.addAll(current.declaredMethods)
            all.addAll(current.methods)
            current = current.superclass
        }
        for (iface in type.interfaces) {
            all.addAll(iface.declaredMethods)
            all.addAll(iface.methods)
        }
        return all
            .filter { it.parameterTypes.size == 1 && it.parameterTypes[0] == Class::class.java }
            .sortedBy { if (it.name == "get") 0 else 1 }
    }

    private companion object {
        const val TAG = "M3C"
        const val CHANNEL = "mazha/quality"
        const val VIDEO_PLAYER_PLUGIN = "io.flutter.plugins.videoplayer.VideoPlayerPlugin"
        const val NOT_READY = "player_not_ready"
    }
}
