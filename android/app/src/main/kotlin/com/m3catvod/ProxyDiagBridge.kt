package com.m3catvod

import android.os.Handler
import android.os.Looper
import com.m3catvod.proxy.ProxyDiag
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/**
 * SOURCE-P2-08B2-1：把代理侧的 master / variant / segment 三个事件送到 Flutter。
 *
 * 只送结构（主机 / 状态 / 字节 / 数量 / 标签布尔 / 类型类别），不送 URL、path、query、
 * 签名、Cookie；投递统一 post 到主线程，代理工作线程立刻返回，不阻塞媒体读写。
 */
class ProxyDiagBridge(private val messenger: BinaryMessenger) : EventChannel.StreamHandler {

    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var sink: EventChannel.EventSink? = null

    fun attach() {
        EventChannel(messenger, CHANNEL).setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        ProxyDiag.setSink { evt, host, status, bytes, count, ms, range, hasMap, hasKey, byterange, ctClass ->
            val current = sink ?: return@setSink
            val payload = HashMap<String, Any>(11)
            payload["evt"] = evt
            payload["host"] = host
            payload["status"] = status
            payload["bytes"] = bytes
            payload["count"] = count
            payload["ms"] = ms
            payload["range"] = range
            payload["map"] = hasMap
            payload["key"] = hasKey
            payload["byterange"] = byterange
            payload["ct"] = ctClass
            main.post { current.success(payload) }
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        ProxyDiag.setSink(null)
    }

    companion object {
        const val CHANNEL = "m3catvod/proxy_diag"
    }
}
