package com.m3catvod

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.util.Log
import androidx.core.view.WindowCompat
import io.flutter.plugin.common.MethodChannel
import com.m3catvod.legacy.LegacyProbeBridge
import com.m3catvod.kernel.KernelBridge
import com.m3catvod.catvod.spiderhost.SpiderHostService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {

    /** D P3：SAF 备份交付（系统选择器导出/选取）。 */
    private val documents: DocumentBridge by lazy { DocumentBridge(this) }

    /** P12 S2: native presenter for FongMi Spider Runtime dialog/openWeb. */
    private var spiderHostUi: SpiderHostUi? = null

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
        // P2-08B2-1：代理诊断事件（master/variant/segment），只送结构不送地址
        ProxyDiagBridge(flutterEngine.dartExecutor.binaryMessenger).attach()
        // P2-08B2-2：诊断 JSONL 导出 → 系统分享面板（FileProvider，只读授权）
        ShareBridge(flutterEngine.dartExecutor.binaryMessenger, applicationContext).attach()
        // 自适应握姿引擎（公开传感器 + 指针 + 窗口尺寸，输出带置信度的交互侧）。
        GripEngine.attach(flutterEngine.dartExecutor.binaryMessenger, this, applicationContext)
        // UI-2C-4 补充：折叠屏物理观测（只读 WindowInfoTracker，正式包不触发）
        FoldProbeBridge(this).attach(flutterEngine.dartExecutor.binaryMessenger)
        // P9.1-C：进度条拖动预览帧（单线程串行 + 负缓存；节流策略在 Dart 侧）
        FrameThumbBridge().attach(flutterEngine.dartExecutor.binaryMessenger)
        // P3-4：九级语义触觉的 Android 侧（VibrationEffect 组合 + 系统开关自检）。
        HapticsBridge(applicationContext).attach(flutterEngine.dartExecutor.binaryMessenger)
        // P5-3-4-alpha: quality mode probe (read overrides + clear video override, fail-closed).
        // See docs/roadmap/P5_3_4_ALPHA_DESIGN.md section 5 and QualityProbeBridge comments.
        QualityProbeBridge(flutterEngine).attach(flutterEngine.dartExecutor.binaryMessenger)
        // P10-C1：只读读取 Media3 PlaybackException（真实 HTTP 状态码/错误符号）。
        PlaybackErrorBridge(flutterEngine).attach(flutterEngine.dartExecutor.binaryMessenger)
        // D P3：备份交付走系统文件选择器（用户自选位置，可再次选取恢复）
        documents.attach(flutterEngine.dartExecutor.binaryMessenger)
        // P5-4-R4: 播放器亮度手势的设备真实屏幕亮度（窗口级覆盖，退出还原）。
        ScreenBrightnessBridge(this).attach(flutterEngine.dartExecutor.binaryMessenger)
        // R0-1：第三方站点（jar/JS）会在本进程里创建**原生窗口**（Token/验证码），盖住 Flutter 视图：
        // 页面看着正常，点击却被那个窗口吃掉；蜘蛛 10 s 超时后窗口也不会自己关。
        // 本探针只取证（窗口数量/类名/title/所属 Activity），不做拦截——理由见 AppWindowProbe 注释。
        AppWindowGuard.start()
        // P12 S2: Spider dialog / openWeb presenter (real Activity required, fail-closed without it).
        val hostUi = SpiderHostUi(this)
        spiderHostUi = hostUi
        SpiderHostService.get().setPresenter(hostUi)
    }

    override fun onDestroy() {
        val hostUi = spiderHostUi
        if (hostUi != null) {
            SpiderHostService.get().detachPresenter(hostUi)
            hostUi.release()
        }
        spiderHostUi = null
        super.onDestroy()
    }

    /**
     * M0-4 观察点（只读）：第三方 Dialog 用「自己的 context」取 WINDOW_SERVICE，
     * 其 base 链指向本 Activity —— 在这里换成一个「打调用栈后原样转发」的 WindowManager，
     * 就能拿到 Dialog 真正 addView 的调用栈，且不改变任何行为。
     */
    override fun getSystemService(name: String): Any? {
        val base = super.getSystemService(name)
        if (!WindowAddProbe.ENABLED) return base
        return if (name == android.content.Context.WINDOW_SERVICE && base is android.view.WindowManager) {
            WindowAddProbe.wrap(this, base)
        } else {
            base
        }
    }

    override fun onResume() {
        super.onResume()
        GripEngine.onResume()
    }

    override fun onPause() {
        GripEngine.onPause()
        super.onPause()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (documents.onActivityResult(requestCode, resultCode, data)) {
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        com.m3catvod.AppHolder.install(application)
        super.onCreate(savedInstanceState)
        // M0 定位实验（只观察）：记录 inflate 调用栈、Activity 实例、窗口 owner/token/控件树。
        // 不接管任何视图（Factory2 全部返回 null），不改变第三方 Dialog 行为。
        HostSourceProbe.install(this)
        // M0-4：先做「反射可见性」取证（只报能不能拿到 Method 对象，不调用、不拦截）。
        WindowAddProbe.checkReflectionOnce()
        // ZXing 运行时可见性取证（release 下 R8 会裁掉运行期按名字引用的库，见 docs/ZXING_*）
        com.m3catvod.kernel.ZxingRuntimeProbe.run(this)
        // 全局沉浸：内容画到系统栏下面，状态栏与手势导航条全透明。
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
    }
}
