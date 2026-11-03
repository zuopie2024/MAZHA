package com.m3catvod

import android.graphics.Color
import android.os.Bundle
import androidx.core.view.WindowCompat
import com.m3catvod.legacy.LegacyProbeBridge
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // CatVodSpider 内核的 MethodChannel 在这里挂上，页面首帧之前就能用。
        CatVodBridge(this).attach(flutterEngine.dartExecutor.binaryMessenger)
        SensorBridge(this).attach(flutterEngine.dartExecutor.binaryMessenger)
        // S6-2 诊断通道（只在 --dart-define=M3_LEGACY_PROBE=true 时被调用，正式包不触发）
        LegacyProbeBridge().attach(flutterEngine.dartExecutor.binaryMessenger)
        CookieBridge.attach(flutterEngine.dartExecutor.binaryMessenger)
        // 夸克 TV 设备码授权（原生二维码 + 轮询 + Keystore 加密存 token）
        QuarkTvAuth.attach(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        // 自适应握姿引擎（公开传感器 + 指针 + 窗口尺寸，输出带置信度的交互侧）。
        GripEngine.attach(flutterEngine.dartExecutor.binaryMessenger, this, applicationContext)
    }

    override fun onResume() {
        super.onResume()
        GripEngine.onResume()
    }

    override fun onPause() {
        GripEngine.onPause()
        super.onPause()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        com.m3catvod.AppHolder.install(application)
        super.onCreate(savedInstanceState)
        // 全局沉浸：内容画到系统栏下面，状态栏与手势导航条全透明。
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
    }
}