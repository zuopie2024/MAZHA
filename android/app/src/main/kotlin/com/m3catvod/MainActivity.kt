package com.m3catvod

import android.graphics.Color
import android.os.Bundle
import android.util.Log
import androidx.core.view.WindowCompat
import io.flutter.plugin.common.MethodChannel
import com.m3catvod.legacy.LegacyProbeBridge
import com.m3catvod.kernel.KernelBridge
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
        // P2 S8：统一路由通道（只读；off/probe，on 未授权时桥内直接拒绝）
        // P2 S11：附带 Context，仅用于内核自检（selfTest）在正式构建里留下真实调用链
        KernelBridge(applicationContext).attach(flutterEngine.dartExecutor.binaryMessenger)
        CookieBridge.attach(flutterEngine.dartExecutor.binaryMessenger)
        // SOURCE-03-B: release 构建下 debugPrint 不进 logcat，这里开一条最小诊断通道直写 logcat。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "m3catvod/diag")
            .setMethodCallHandler { call, result ->
                if (call.method == "log") {
                    Log.i("M3C", (call.arguments as? String) ?: "")
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
        // 夸克 TV 设备码授权（原生二维码 + 轮询 + Keystore 加密存 token）
        QuarkTvAuth.attach(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        // 自适应握姿引擎（公开传感器 + 指针 + 窗口尺寸，输出带置信度的交互侧）。
        GripEngine.attach(flutterEngine.dartExecutor.binaryMessenger, this, applicationContext)
        // UI-2C-4 补充：折叠屏物理观测（只读 WindowInfoTracker，正式包不触发）
        FoldProbeBridge(this).attach(flutterEngine.dartExecutor.binaryMessenger)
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
        // PLAYER-FM-587-P1 验证原型：仅当显式传入 --ez m3probe true 时执行，
        // 正式启动路径（无该 extra）不受影响。
        if (intent?.getBooleanExtra("m3probe", false) == true) {
            Media3Probe.run(applicationContext, intent?.getStringExtra("m3probe_url"))
        }
        // 全局沉浸：内容画到系统栏下面，状态栏与手势导航条全透明。
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
    }
}