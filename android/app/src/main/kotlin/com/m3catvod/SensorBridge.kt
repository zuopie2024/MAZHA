package com.m3catvod

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/**
 * 陀螺仪/加速度计通道：给「当前订阅」那张流动卡片用。
 *
 * Dart 侧订阅 `com.m3catvod/sensors`，事件形如
 * `{"type":"accel","x":0.1,"y":-0.2,"z":9.7}`。
 * 只有页面可见时才会 onListen（Flutter 的 EventChannel 语义），不常驻耗电。
 */
class SensorBridge(context: Context) : EventChannel.StreamHandler, SensorEventListener {

    private val manager =
        context.applicationContext.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null
    private var lastSentAt = 0L

    fun attach(messenger: BinaryMessenger) {
        EventChannel(messenger, CHANNEL).setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
            manager.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
        manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)?.let {
            manager.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
    }

    override fun onCancel(arguments: Any?) {
        manager.unregisterListener(this)
        sink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        val target = sink ?: return
        // 限流到 ~60Hz，够顺滑又不至于把通道打爆
        val now = System.currentTimeMillis()
        if (now - lastSentAt < 16) {
            return
        }
        lastSentAt = now
        val values = event.values
        target.success(
            mapOf(
                "type" to if (event.sensor.type == Sensor.TYPE_GYROSCOPE) "gyro" else "accel",
                "x" to values[0].toDouble(),
                "y" to values[1].toDouble(),
                "z" to values[2].toDouble(),
            )
        )
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    companion object {
        private const val CHANNEL = "com.m3catvod/sensors"
    }
}
