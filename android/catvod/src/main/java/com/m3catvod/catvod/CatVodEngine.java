package com.m3catvod.catvod;

import android.app.Activity;
import android.content.Context;
import android.util.Log;

import com.github.catvod.Proxy;
import com.github.catvod.Runtime;
import com.github.catvod.crawler.Spider;
import com.m3catvod.catvod.spiderhost.SpiderHostException;
import com.m3catvod.catvod.spiderhost.SpiderHostService;
import com.m3catvod.proxy.ProxyRuntime;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.lang.reflect.Modifier;
import java.net.HttpURLConnection;
import java.net.URI;
import java.net.URL;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

import dalvik.system.DexClassLoader;

/**
 * CatVodSpider 宿主适配层（引擎）。
 *
 * 这一层只做四件事，不碰任何爬虫逻辑：
 * 1. 给内核装上 Android 运行时（{@link Runtime#set}，以及 activity/toast/dialog 回调）；
 * 2. 解析订阅里的 sites，按 key 建站点表；
 * 3. 按 api 前缀反射出 {@link Spider} 子类（`csp_XXX` → com.github.catvod.spider.XXX）；
 * 4. 把内核的 5 个入口原样转发：homeContent / categoryContent / detailContent /
 *    searchContent / playerContent，并做实例缓存。
 *
 * 返回给 Dart 的永远是内核原始 JSON 字符串，不做二次加工。
 */
public final class CatVodEngine {

    private static final String TAG = "M3CatVod";
    private static volatile CatVodEngine instance;

    public static CatVodEngine get() {
        if (instance == null) {
            synchronized (CatVodEngine.class) {
                if (instance == null) {
                    instance = new CatVodEngine();
                }
            }
        }
        return instance;
    }

    private final Map<String, Site> sites = new ConcurrentHashMap<>();
    private final Map<String, Spider> spiders = new ConcurrentHashMap<>();
    /** P13：Dart 侧同步来的各网盘会话（provider → cookie）；只驻留进程内，不写入日志。 */
    private final Map<String, String> panCookies = new ConcurrentHashMap<>();
    /** P13：最近一次进入 playerContent 的真实 Guard 类加载器，用于核对本地代理归属。 */
    /**
     * P13：真实 Guard playerContent 最近返回的回环媒体地址。Guard 的播放器返回
     * 地址与 ProxyOrigin.getUrl() 可能不是同一个本地端口；只允许原生侧确认过的
     * 同一地址放行，避免把任意 localhost 当成可访问媒体。
     */
    private final java.util.concurrent.ConcurrentLinkedDeque<String> guardPlayerUrls =
            new java.util.concurrent.ConcurrentLinkedDeque<>();

    /**
     * P10-H：内置自动探针默认开启；仅兼容性认证构建通过桥接显式关闭，
     * 避免与逐站真实播放认证竞争调度器。正式包保持默认行为不变。
     */
    private volatile boolean autoProbeEnabled = true;

    public void setAutoProbeEnabled(boolean enabled) {
        autoProbeEnabled = enabled;
    }

    /** P13：兼容旧调用方，默认写入夸克会话。 */
    public void setPanCookie(String cookie) {
        setPanCookie("quark", cookie);
    }

    /** P13：Dart 侧在进入通用 player 前同步网盘会话（provider → cookie）。 */
    public void setPanCookie(String provider, String cookie) {
        String key = provider == null ? "" : provider.trim().toLowerCase();
        String next = cookie == null ? "" : cookie.trim();
        if (key.isEmpty()) return;
        String previous = panCookies.getOrDefault(key, "");
        if (next.equals(previous)) return;
        if (next.isEmpty()) {
            panCookies.remove(key);
            Log.i(TAG, "pan cookie cleared provider=" + key);
            return;
        }
        panCookies.put(key, next);
        Log.i(TAG, "pan cookie ready provider=" + key + " len=" + next.length()
                + " pus=" + next.contains("__pus")
                + " puus=" + next.contains("__puus")
                + " uid=" + next.contains("__uid"));
    }

    /** 给 spider 调用做硬超时用的线程池。 */
    private final java.util.concurrent.ExecutorService io =
            java.util.concurrent.Executors.newCachedThreadPool();

    /**
     * 统一调度（SOURCE-P2-03）：前台交互优先、后台探针让路、同一站点串行。
     *
     * <p>原来每次调用都直接 new HandlerThread，探针 48 站 × 7 阶段会同时压出几十条线程，
     * 前台搜索既抢不到同一个 spider 实例、也抢不到连接。这里保留"一次调用一条线程"的既有语义
     * （Spider 实现仍跑在自己线程上），但统一排队、限并发、按站点串行、前台插队。
     */
    private final SpiderTaskScheduler scheduler =
            new SpiderTaskScheduler(6, 1, line -> Log.i(TAG, line));

    /**
     * 前台等待预算（秒）。SOURCE-P2-05-R2：与 Dart 侧单源 9 s 对齐。
     *
     * <p>取 10 s 而不是 9 s，是让 Dart 侧先到点、由 UI 给出明确状态；Java 侧晚 1 s 把这次调用
     * 标记为 abandoned（任务继续跑、key 继续保持占用），随后同 key 的新请求立即得到 busy，
     * 不再排到 orphan 后面干等 12～29 秒。
     */
    private static final int FOREGROUND_BUDGET_SECONDS = 10;

    /**
     * P10-H：首页/分类/详情/播放与解析器是“页面级”交互，Dart 侧实际等待 20 s。
     * 继续沿用 10 s 会把 10~20 s 才返回的真实 TVBox 站点提前标记为 abandoned，
     * UI 只能看到超时。搜索保持 10 s 预算以配合单源 9 s 的聚合搜索。
     */
    private static final int PAGE_BUDGET_SECONDS = 20;

    /**
     * spider 专用线程，**必须带 Looper**。
     *
     * 加固壳会在自己代码里 `new Handler().post(...)` 去弹 Toast；跑在没有 Looper 的线程上
     * 会直接抛异常，跑在主线程上则是整个进程崩。统一挪到这个线程执行，并给它挂一个吞异常的
     * handler —— 壳里的崩溃只死这一条线程，App 还在。
     */
    private android.os.HandlerThread spiderThread;
    private volatile android.os.Handler spiderHandler;
    private Context context;
    private File cacheDir;
    private volatile Activity activity;

    /** 订阅 `spider` 字段指向的 jar 加载出来的 loader（csp_XXX 类在里面）。 */
    private volatile DexClassLoader dexLoader;
    /** 内置的公开 spider 备用包（对付加固包）。 */
    private volatile DexClassLoader fallbackLoader;
    /** gao 的未加固 spider 包（assets/spiders/gao.jar）：里面有能用的 Wogg。 */
    private volatile DexClassLoader gaoLoader;
    private volatile boolean guardLibsTried;

    /** 把加固壳的 .so 当成宿主官方 native lib 加载（jniLibs 里命名为 libftyguard_v7/v8.so）。 */
    private void loadGuardLibs() {
        if (guardLibsTried) return;
        guardLibsTried = true;
        for (String name : new String[] { "ftyguard_v8", "ftyguard_v7" }) {
            try {
                System.loadLibrary(name);
                Log.i(TAG, "guard so load ok: lib" + name + ".so");
            } catch (Throwable e) {
                Log.i(TAG, "guard so load fail: lib" + name + ".so :: " + e.getClass().getSimpleName() + " " + e.getMessage());
            }
        }
    }
    /** 已经装好的 spider jar 地址，重复 setConfig 不重复下载。 */
    private volatile String spiderRef;
    /** P10-E1: verified download/cache manager; loaders remain owned by this engine. */
    private SpiderJarManager jarManager;
    private volatile String spiderRaw = "";
    private final java.util.Map<String, String> jarErrors = new ConcurrentHashMap<>();
    /** Per-site jar loaders, keyed by the site jar spec. */
    private final Map<String, DexClassLoader> siteLoaders = new ConcurrentHashMap<>();
    /** 自检挑出来的「真能出片」的站点（首页会自动切过去）。 */
    private volatile String bestSiteKey = "";

    /** 自检结果：能出片（有 vod_id 且详情带 vod_play_url）的第一个站点。 */
    public String bestSite() {
        return bestSiteKey;
    }

    private CatVodEngine() {
    }

    // ── P2/S6-2：给适配层（com.m3catvod.adapter.LegacyBridge）用的只读访问器 ──
    // 只暴露「有没有这个站点 / 它的 api 是什么 / 实际实例挂在哪个 ClassLoader」，
    // 不暴露 Spider 实例本身，避免适配层把它当旧内核对象传来传去。

    /** 该站点是否已在当前配置里注册。 */
    public boolean hasSite(String key) {
        return key != null && sites.containsKey(key);
    }

    /** 当前配置里的全部站点 key（快照，调用方随便改）。 */
    public java.util.List<String> siteKeys() {
        return new java.util.ArrayList<>(sites.keySet());
    }

    /** 站点的 api 字段（`csp_*` / `.js` / 其它），站点不存在时返回空串。 */
    public String apiOf(String key) {
        Site site = sites.get(key);
        return site == null || site.api == null ? "" : site.api;
    }

    /** 站点的展示名，站点不存在时返回空串。 */
    public String nameOf(String key) {
        Site site = sites.get(key);
        return site == null || site.name == null ? "" : site.name;
    }

    /**
     * 诊断用：该站点 spider 实例的真实类名与 ClassLoader（未实例化时返回 `none`）。
     * 双轨隔离的验证靠它——内核轨与 Legacy 轨的类加载边界必须能说清。
     */
    public String spiderLoaderOf(String key) {
        Spider spider = key == null ? null : spiders.get(key);
        if (spider == null) return "none";
        return spider.getClass().getName() + " loader=" + spider.getClass().getClassLoader();
    }

    public static final class Site {
        public final String key;
        public final String name;
        public final String api;
        public final String ext;
        public final int type;
        public final String jar;

        Site(String key, String name, String api, String ext, int type) {
            this(key, name, api, ext, type, "");
        }

        Site(String key, String name, String api, String ext, int type, String jar) {
            this.key = key;
            this.name = name;
            this.api = api;
            this.ext = ext;
            this.type = type;
            this.jar = jar == null ? "" : jar;
        }
    }

    public synchronized void init(Context context, File cacheDir, Activity activity) {
        this.context = context.getApplicationContext();
        this.cacheDir = cacheDir;
        this.activity = activity;
        this.jarManager = new SpiderJarManager(cacheDir);

        Runtime.set(this.context);
        // jar 里的 Init.init 会去 openOrCreateDatabase("tv")，目录不存在就抛
        // SQLiteCantOpenDatabaseException（实测在 CatVodEngine 初始化阶段刷一屏红字）。
        try {
            File dbDir = new File(this.context.getApplicationInfo().dataDir, "databases");
            if (!dbDir.exists()) //noinspection ResultOfMethodCallIgnored
                dbDir.mkdirs();
        } catch (Throwable ignored) {
        }
        // 有些 spider（含加固包里的）用 System.getProperty("http.agent") 拼请求头，
        // 取不到就把 null 塞进 addHeader → NPE。这里给一个默认值。
        try {
            if (System.getProperty("http.agent") == null) {
                System.setProperty(
                        "http.agent",
                        "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 "
                                + "(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36");
            }
        } catch (Throwable ignored) {
            // 某些 ROM 禁止改系统属性，忽略
        }
        // R0-1：jar 站点会用 Spider.getActivity() 自己弹 android.app.AlertDialog
        // （实测：易搜/四盘 详情就弹「请输入Token」+ 确定 / QRCode / 取消）。
        // 那是**独立的原生模态窗口**，盖在 Flutter 视图上面：窗口在时 body 点击全被它吃掉；
        // 站点 10 s 超时后详情页报错返回，窗口却不会自己关，页面看着正常却点不动
        // （APK 2064/2067 复现：dumpsys window 里出现第二个
        //  com.m3catvod/com.m3catvod.MainActivity 窗口，截图边缘一圈绿框）。
        // 对齐 FongMi：对外一律不给 Activity，让第三方弹窗立即失败，而不是阻塞线程 + 留窗。
        Runtime.setActivity(() -> {
            // M0 定位实验（C3）：只记录「谁在读 Activity」，返回值仍是 null，行为与 R0-1 一致。
            Log.w(TAG, "JAR ACTIVITY BLOCKED: 第三方站点不允许再弹原生窗口");
            Log.w(TAG, "HOST PROBE activity-read thread=" + Thread.currentThread().getName() + "\n" + stackOf(12));
            return null;
        });
        Runtime.setToast(message -> Log.i(TAG, "JAR TOAST: " + message));
        // P12 S2: real Spider dialog bridge (options/callback). The presenter is attached by
        // MainActivity; when absent the service fails synchronously with SPIDER_HOST_UNAVAILABLE.
        Runtime.setDialog((options, callback) ->
                SpiderHostService.get().dialog(options, callback));
        // 应用侧代理（Batch A：生命周期 + 端口绑定 + 能力注册，不做上游转发）。
        // 必须在 loadGuardLibs() 之前起来：guard 运行期会读 Proxy.getUrl()。
        // 失败不阻塞引擎：直连播放与普通搜索继续可用，只是不再生成代理 URL。
        try {
            ProxyRuntime runtime = ProxyRuntime.get();
            boolean ready = runtime.start();
            if (ready) {
                final int proxyPort = runtime.port();
                Proxy.set(proxyPort);
                Log.i(TAG, "PROXY runtime READY port=" + proxyPort
                        + " preferred=" + ProxyRuntime.PREFERRED_PORT
                        + (runtime.usedFallbackPort() ? " fallback=1" : " fallback=0")
                        + " caps=" + runtime.capabilities());
            } else {
                Log.w(TAG, "PROXY runtime FAILED preferred=" + ProxyRuntime.PREFERRED_PORT
                        + " reason=" + runtime.failureReason());
            }
        } catch (Throwable t) {
            Log.w(TAG, "PROXY runtime start failed: " + t);
        }
        loadGuardLibs();
        installFallbackJar();
        installGaoJar();
        Log.i(TAG, "engine ready, cache=" + cacheDir);
    }

    public File getCacheDir() {
        return cacheDir;
    }

    /** 站点表来自订阅合并后的 JSON；`spider` 是订阅里那个 jar 的绝对地址。 */
    public synchronized int setConfig(String configJson, String spider) throws Exception {
        // P10-E：先完成解析与全局 JAR 预加载，再销毁旧配置。任何前置失败都不会
        // 破坏当前站源；旧 Spider 实例仍可继续服务直到新配置原子切换。
        JSONObject root = new JSONObject(configJson);
        JSONArray array = root.optJSONArray("sites");
        java.util.LinkedHashMap<String, Site> nextSites = new java.util.LinkedHashMap<>();
        if (array != null) {
            for (int i = 0; i < array.length(); i++) {
                JSONObject item = array.optJSONObject(i);
                if (item == null) {
                    continue;
                }
                String key = item.optString("key", "");
                if (key.isEmpty()) {
                    continue;
                }
                String api = item.optString("api", "");
                String ext = extOf(item);
                String name = item.optString("name", key);
                int type = item.optInt("type", 0);
                String jar = item.optString("jar", "");
                nextSites.put(key, new Site(key, name, api, ext, type, jar));
            }
        }
        // 订阅里的 hosts（"老域名=新域名"）灌进热替换表，救那些域名写死在 dex 里的源
        JSONArray hosts = root.optJSONArray("hosts");
        java.util.List<String> hostList = new java.util.ArrayList<>();
        if (hosts != null) {
            for (int h = 0; h < hosts.length(); h++) {
                String line = hosts.optString(h, "");
                if (!line.isEmpty()) {
                    hostList.add(line);
                }
            }
        }
        ensureSpiderThread();
        if (spider != null && !spider.isEmpty()) {
            if (!installSpiderJar(spider)) {
                throw new java.io.IOException("全局 spider jar 加载失败，保留旧配置");
            }
            spiderRaw = spider.trim();
        } else {
            // A new config without a global jar must not silently reuse the
            // previous config's DexClassLoader.
            dexLoader = null;
            spiderRef = null;
            spiderRaw = "";
        }

        destroyAll();
        sites.clear();
        siteLoaders.clear();
        sites.putAll(nextSites);
        com.github.catvod.net.HostMap.putAll(hostList);
        // 内核 OkHttp 由 :kernel 提供，域名改写通过 NetHooks 扩展点注入（S3）
        com.github.catvod.net.NetHooks.setHostRewriter(com.github.catvod.net.HostMap::rewrite);
        Log.i(TAG, "config hosts=" + com.github.catvod.net.HostMap.size());
        Log.i(TAG, "config loaded, sites=" + sites.size());
        // 后台自检：哪些站源真的能「首页出条目 → 详情可打开」
        // SOURCE-P2-03：探针是低优先级任务——前台调用插队，必要时整批让路。
        scheduler.resumeBackground();
        Log.i(TAG, scheduler.snapshot());
        if (autoProbeEnabled) {
            new Thread(this::probeSites, "catvod-probe").start();
        } else {
            Log.i(TAG, "config auto probe disabled by compat sweep");
        }
        return sites.size();
    }

    /**
     * 站点的 ext 归一化。
     *
     * <p>TVBox 配置里 ext 有三种写法：字符串、JSON 对象、缺失。
     * 直接 `optString("ext")` 会把对象压成 `{"json":"https://…"}` 这种字面量，
     * 交给 spider.init() 后 OkHttp 就当 URL 解析 → `no scheme` 报错。
     * 这里按类型取：对象优先取 json/url/siteUrl/ext/api 里的字符串值。
     */
    private static String extOf(JSONObject item) {
        Object raw;
        try {
            raw = item.opt("ext");
        } catch (Throwable ignored) {
            return "";
        }
        if (raw == null || raw == JSONObject.NULL) {
            return "";
        }
        if (raw instanceof String) {
            // 字符串原样传递：像 csp_Bili 这种 spider 自己会解析 `{"json":"…"}`，
            // 我们提前拆开反而会让它拿不到字段。
            return ((String) raw).trim();
        }
        if (raw instanceof JSONObject) {
            JSONObject obj = (JSONObject) raw;
            String[] prefer = {"json", "url", "siteUrl", "site_url", "ext", "api", "host"};
            for (String k : prefer) {
                String v = obj.optString(k, "");
                if (!v.isEmpty()) {
                    Log.i(TAG, "ext object -> " + k);
                    return v;
                }
            }
            // 没有可用的 URL 字段：把对象本身序列化回去，交给能认对象的 spider
            return obj.toString();
        }
        if (raw instanceof JSONArray) {
            return raw.toString();
        }
        return String.valueOf(raw);
    }

    /**
     * 站源结构化探测（SOURCE-P1-02）。
     *
     * <p>逐站按 实例化 → init → home → category → search → detail → player 记录结构化结果，
     * 每行一条 `PROBE {json}`，最后一行 `PROBE_SUMMARY …`。判定口径见 {@link ProbeAnalysis}：
     * 首页只返回分类不算失败、空 list 不自动判定站源不可用、详情与播放分开记录。
     *
     * <p>本方法只读：不改站点、不写配置、不影响正在使用的站源调用。
     */
    /** SOURCE-P2-10：一致性校验用——本轮实际发出的 PROBE 记录数。 */
    private int emittedRecords;

    /** SOURCE-P2-10：探针阶段预算（秒）。软超时后用 retry 预算重试一次。 */
    private static final int PROBE_TIMEOUT_SEC = 8;
    private static final int PROBE_RETRY_TIMEOUT_SEC = 20;
    private static final int PROBE_SEARCH_TIMEOUT_SEC = 8;
    private static final int PROBE_PLAYER_TIMEOUT_SEC = 10;
    /** 调度器占用时的让路重试次数与间隔（只影响探针，不改生产调度）。 */
    private static final int PROBE_BUSY_RETRIES = 6;
    /** 静默重探预算（秒）：给慢站一次真正的机会，超过才叫软超时。 */
    private static final int PROBE_RECHECK_TIMEOUT_SEC = 30;
    private static final long PROBE_BUSY_PAUSE_MS = 3000L;

    private void probeSites() {
        int tested = 0;
        // SOURCE-P2-05-R4：PASS/PARTIAL/BLOCKED/FAIL/BUSY 五个格子分开记——BUSY 表示
        // 「这一轮没测到」，既不进 pass 也不进 fail。
        // SOURCE-P2-10：新增 SOFT_TIMEOUT 格子——探针预算内没响应，单独计数，不算失败。
        int[] tally = new int[ProbeAnalysis.TALLY_SIZE];
        int busyStages = 0;
        emittedRecords = 0;
        // SOURCE-P2-10：首页软超时/被占用的站点，收口后做一次「静默重探」。
        java.util.LinkedHashMap<String, Spider> slowSites = new java.util.LinkedHashMap<>();
        bestSiteKey = "";
        long allStart = android.os.SystemClock.elapsedRealtime();
        for (Site site : sites.values()) {
            String api = site.api == null ? "" : site.api;
            if (!api.startsWith("csp_") && !api.endsWith(".js") && !api.startsWith("js")) {
                continue;
            }
            if (scheduler.isBackgroundCancelled()) {
                Log.i(TAG, "PROBE_BG_CANCELLED remaining=" + (sites.size() - tested));
                break;
            }
            if (scheduler.yieldToForeground()) {
                // 前台在排队（或刚跑过）：这一站先缓一下，把执行权让回给用户操作。
                try {
                    // 等后台在跑的调用收尾，避免这一站又和前台撞在同一个 Spider 上。
                    scheduler.awaitBackgroundIdle(8000L);
                    Thread.sleep(300);
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    break;
                }
            }
            tested++;
            ProbeRecord base = new ProbeRecord().site(site.key, site.name, api, site.type);
            String precondition = cloudPrecondition(api);

            // 1) 实例化（含 ext 注入）
            Spider spider = null;
            ProbeRecord instantiate = ProbeRecord.copy(base).stage("instantiate");
            long t0 = android.os.SystemClock.elapsedRealtime();
            instantiate.startedAt = t0;
            try {
                spider = spider(site.key);
                instantiate.status = "PASS";
                instantiate.note = "engine.spider() 完成类加载与 ext 注入";
            } catch (Throwable error) {
                if (ProbeAnalysis.isBusy(error)) {
                    instantiate.status = ProbeAnalysis.BUSY;
                    instantiate.note = ProbeAnalysis.busyNote(error);
                    busyStages++;
                } else {
                    instantiate.status = "FAIL";
                }
                instantiate.fail(error);
            }
            instantiate.durationMs = android.os.SystemClock.elapsedRealtime() - t0;
            emit(instantiate);

            // 2) init
            ProbeRecord init = ProbeRecord.copy(base).stage("init");
            init.status = spider != null ? "PASS" : "NOT_TESTED";
            init.note = spider != null ? "与 instantiate 同一次调用" : "实例化失败，未进入 init";
            emit(init);

            if (spider == null) {
                ProbeAnalysis.tally(instantiate.status, tally);
                emitSkipped(base, "home", "实例化失败");
                emitSkipped(base, "category", "实例化失败");
                emitSkipped(base, "search", "实例化失败");
                emitSkipped(base, "detail", "实例化失败");
                emitSkipped(base, "player", "实例化失败");
                continue;
            }

            // 3) homeContent
            final Spider homeSpider = spider;
            ProbeRecord home = ProbeRecord.copy(base).stage("home");
            home.startedAt = android.os.SystemClock.elapsedRealtime();
            yieldStage();
            ProbeCall homeCall = probeCall(site.key, PROBE_TIMEOUT_SEC, true,
                    () -> homeSpider.homeContent(true));
            String homeRaw = homeCall.raw;
            Throwable homeError = homeCall.error;
            home.durationMs = homeCall.ms;
            ProbeAnalysis.Shape homeShape = ProbeAnalysis.inspect(homeRaw);
            applyShape(home, homeShape);
            home.status = ProbeAnalysis.homeStatus(homeShape, homeError, precondition);
            if (homeError != null) {
                home.fail(homeError);
                if (ProbeAnalysis.BUSY.equals(home.status)) {
                    home.note = ProbeAnalysis.busyNote(homeError) + retrySuffix(homeCall);
                    busyStages++;
                } else {
                    home.note = ProbeAnalysis.isTimeout(homeError)
                            ? "probe timeout" + retrySuffix(homeCall)
                            : "";
                }
            } else {
                home.note = homeNote(homeShape, precondition) + retrySuffix(homeCall);
            }
            emit(home);
            ProbeAnalysis.tally(home.status, tally);
            if (ProbeAnalysis.SOFT_TIMEOUT.equals(home.status)
                    || ProbeAnalysis.BUSY.equals(home.status)) {
                slowSites.put(site.key, homeSpider);
            }

            boolean homeUsable = "PASS".equals(home.status) || "PARTIAL".equals(home.status)
                    || ProbeAnalysis.SOFT_TIMEOUT.equals(home.status);
            // 分类型站源首页只有 class、没有 vod_id：后续阶段改用分类第一页作为数据源，
            // 避免把「首页没有条目」误当成「没有详情/播放可测」。
            String categoryRaw = null;

            // 4) categoryContent —— 必须用站点自己声明的分类参数
            String tid = firstField(homeRaw, "type_id");
            ProbeRecord category = ProbeRecord.copy(base).stage("category");
            if (!homeUsable || tid.isEmpty()) {
                category.status = "NOT_APPLICABLE";
                category.note = tid.isEmpty() ? "首页没有可用的分类参数" : "首页不可用，未进入分类";
                emit(category);
            } else {
                final String ctid = tid;
                category.startedAt = android.os.SystemClock.elapsedRealtime();
                yieldStage();
                ProbeCall categoryCall = probeCall(site.key, PROBE_TIMEOUT_SEC, true,
                        () -> homeSpider.categoryContent(ctid, "1", true, new HashMap<>()));
                categoryRaw = categoryCall.raw;
                category.durationMs = categoryCall.ms;
                ProbeAnalysis.Shape categoryShape = ProbeAnalysis.inspect(categoryRaw);
                applyShape(category, categoryShape);
                category.status = ProbeAnalysis.categoryStatus(categoryShape, categoryCall.error, true);
                if (categoryCall.error != null) {
                    category.fail(categoryCall.error);
                    if (ProbeAnalysis.BUSY.equals(category.status)) {
                        category.note = ProbeAnalysis.busyNote(categoryCall.error);
                        busyStages++;
                    }
                } else {
                    category.note = "tid=" + ctid + retrySuffix(categoryCall);
                }
                emit(category);
            }

            String itemSource = firstVodId(homeRaw).isEmpty() && categoryRaw != null
                    ? categoryRaw : homeRaw;
            String firstId = firstVodId(itemSource);

            // 5) searchContent —— SOURCE-P2-10：多个不同类型的测试词各测一次，
            // 单一关键词命中 0 条不再直接判「没有搜索能力」。
            String keyword = firstField(itemSource, "vod_name");
            ProbeRecord search = ProbeRecord.copy(base).stage("search");
            if (!homeUsable) {
                search.status = "NOT_APPLICABLE";
                search.note = "首页不可用，未进入搜索";
                emit(search);
            } else {
                List<String> keywords = probeKeywords(keyword);
                int passes = 0;
                int partials = 0;
                int soft = 0;
                int failures = 0;
                StringBuilder notes = new StringBuilder();
                long searchStart = android.os.SystemClock.elapsedRealtime();
                search.startedAt = searchStart;
                for (int i = 0; i < keywords.size(); i++) {
                    final String key = keywords.get(i);
                    yieldStage();
                    ProbeCall call = probeCall(site.key, PROBE_SEARCH_TIMEOUT_SEC, i == 0,
                            () -> homeSpider.searchContent(key, true, "1"));
                    ProbeAnalysis.Shape shape = ProbeAnalysis.inspect(call.raw);
                    String status;
                    int hits = 0;
                    if (call.error != null) {
                        if (ProbeAnalysis.isBusy(call.error)) {
                            status = ProbeAnalysis.BUSY;
                            busyStages++;
                        } else if (ProbeAnalysis.isTimeout(call.error)) {
                            status = ProbeAnalysis.SOFT_TIMEOUT;
                            soft++;
                        } else {
                            status = "FAIL";
                            failures++;
                        }
                    } else {
                        status = ProbeAnalysis.searchStatus(shape, null, true);
                        hits = shape == null ? 0 : shape.vodIdCount;
                        if ("PASS".equals(status)) {
                            passes++;
                        } else if ("SOFT_TIMEOUT".equals(status)) {
                            soft++;
                        } else if ("FAIL".equals(status)) {
                            failures++;
                        } else {
                            partials++;
                        }
                    }
                    if (notes.length() > 0) {
                        notes.append('|');
                    }
                    notes.append(ProbeAnalysis.searchNote(key, hits, call.ms, status));
                }
                search.durationMs = android.os.SystemClock.elapsedRealtime() - searchStart;
                search.status = ProbeAnalysis.searchStatusAggregate(
                        keywords.size(), passes, partials, soft, failures);
                search.note = notes.toString();
                emit(search);
            }

            // 6) detailContent
            ProbeRecord detail = ProbeRecord.copy(base).stage("detail");
            String detailRaw = null;
            if (firstId.isEmpty()) {
                detail.status = "NOT_APPLICABLE";
                detail.note = "首页与分类都没有 vod_id，无法取详情";
                emit(detail);
            } else {
                final String vid = firstId;
                detail.startedAt = android.os.SystemClock.elapsedRealtime();
                yieldStage();
                ProbeCall detailCall = probeCall(site.key, PROBE_TIMEOUT_SEC, true,
                        () -> homeSpider.detailContent(List.of(vid)));
                detailRaw = detailCall.raw;
                detail.durationMs = detailCall.ms;
                ProbeAnalysis.Shape detailShape = ProbeAnalysis.inspect(detailRaw);
                applyShape(detail, detailShape);
                detail.status = ProbeAnalysis.detailStatus(detailShape, detailCall.error);
                if (detailCall.error != null) {
                    detail.fail(detailCall.error);
                    if (ProbeAnalysis.BUSY.equals(detail.status)) {
                        detail.note = ProbeAnalysis.busyNote(detailCall.error);
                        busyStages++;
                    }
                } else {
                    detail.note = "vod_id=" + ProbeAnalysis.clip(vid, 40) + retrySuffix(detailCall);
                }
                emit(detail);
            }

            // 7) playerContent —— 只记录「返回 / 可解析」两级，播放器侧一律 NOT_TESTED
            ProbeRecord player = ProbeRecord.copy(base).stage("player");
            String flag = firstField(detailRaw, "vod_play_from");
            if (firstId.isEmpty() || flag.isEmpty()) {
                player.status = "NOT_APPLICABLE";
                player.note = "详情没有可用的播放线路";
                emit(player);
            } else {
                final String playFlag = flag;
                final String vid = firstId;
                player.startedAt = android.os.SystemClock.elapsedRealtime();
                yieldStage();
                ProbeCall playCall = probeCall(site.key, PROBE_PLAYER_TIMEOUT_SEC, true,
                        () -> homeSpider.playerContent(playFlag, vid, new ArrayList<>()));
                ProbeAnalysis.Shape playShape = ProbeAnalysis.inspect(playCall.raw);
                player.durationMs = playCall.ms;
                applyShape(player, playShape);
                player.status = ProbeAnalysis.playerStatus(playShape, playCall.error);
                player.note = ProbeAnalysis.playerMarkers(playShape, playCall.error)
                        + retrySuffix(playCall);
                if (playCall.error != null) {
                    player.fail(playCall.error);
                    if (ProbeAnalysis.BUSY.equals(player.status)) {
                        player.note = ProbeAnalysis.busyNote(playCall.error);
                        busyStages++;
                    }
                }
                emit(player);
            }

            if (bestSiteKey.isEmpty() && "PASS".equals(home.status)
                    && "PASS".equals(detail.status)) {
                bestSiteKey = site.key;
                Log.i(TAG, "probe picked: " + site.key + " [" + site.name + "]");
            }
        }
        // SOURCE-P2-10：慢站静默重探——等调度器与在途调用收尾后，用更长预算再测一次首页。
        // 只写 PROBE_RECHECK 行（不计入 336 条 PROBE 记录），用于区分「软超时」与「真实失败」。
        if (!slowSites.isEmpty()) {
            try {
                Thread.sleep(15000L);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
            }
            for (java.util.Map.Entry<String, Spider> entry : slowSites.entrySet()) {
                final Spider reSpider = entry.getValue();
                ProbeCall recheck = probeCall(entry.getKey(), PROBE_RECHECK_TIMEOUT_SEC, false,
                        () -> reSpider.homeContent(true));
                ProbeAnalysis.Shape shape = ProbeAnalysis.inspect(recheck.raw);
                String status = ProbeAnalysis.homeStatus(shape, recheck.error, "");
                Log.i(TAG, "PROBE_RECHECK {\"site_key\":\"" + ProbeAnalysis.clip(entry.getKey(), 40)
                        + "\",\"stage\":\"home\",\"status\":\"" + status
                        + "\",\"ms\":" + recheck.ms
                        + ",\"has_vod_id\":" + (shape != null && shape.hasVodId)
                        + ",\"exception\":\""
                        + (recheck.error == null ? "" : ProbeAnalysis.clip(recheck.error.getClass().getSimpleName(), 40))
                        + "\"}");
            }
        }
        long elapsed = android.os.SystemClock.elapsedRealtime() - allStart;
        int expected = tested * 7;
        Log.i(TAG, "PROBE_SUMMARY tested=" + tested + " pass=" + tally[ProbeAnalysis.TALLY_PASS]
                + " partial=" + tally[ProbeAnalysis.TALLY_PARTIAL]
                + " blocked=" + tally[ProbeAnalysis.TALLY_BLOCKED]
                + " fail=" + tally[ProbeAnalysis.TALLY_FAIL]
                + " busy=" + tally[ProbeAnalysis.TALLY_BUSY]
                + " soft_timeout=" + tally[ProbeAnalysis.TALLY_SOFT_TIMEOUT]
                + " busy_stages=" + busyStages
                + " records=" + emittedRecords
                + " expected=" + expected
                + " elapsed_ms=" + elapsed);
        Log.i(TAG, "PROBE_CONSISTENCY records=" + emittedRecords + " expected=" + expected
                + " ok=" + (emittedRecords == expected));
        Log.i(TAG, "probe done, tested=" + tested);
    }

    /** 探针单阶段调用结果：原始返回、异常、总耗时、是否做过软超时重试。 */
    private static final class ProbeCall {
        String raw;
        Throwable error;
        long ms;
        boolean retried;
        int retrySeconds;
        int busyRetries;
        long busyWaitMs;
    }

    /**
     * 执行一次探针调用；**软超时只重试一次**（更长预算），仍失败则保留超时错误。
     *
     * <p>SOURCE-P2-10：8 秒预算对慢站太短（光影就是典型），一轮超时不能证明站源不可用，
     * 因此超时后用 {@link #PROBE_RETRY_TIMEOUT_SEC} 再等一次，并在 note 里记 {@code retry=20s}。
     */
    private ProbeCall probeCall(String key, int seconds, boolean allowRetry,
                                java.util.concurrent.Callable<String> task) {
        ProbeCall out = new ProbeCall();
        long started = android.os.SystemClock.elapsedRealtime();
        try {
            out.raw = withTimeout(key, false, task, seconds);
        } catch (Throwable error) {
            out.error = error;
        }
        // SOURCE-P2-10：调度器占用是「公共运行时噪声」，不是站点能力。
        // 让路后重试，把 BUSY 尽量还原成站点真实状态。
        while (allowRetry && out.error != null && ProbeAnalysis.isBusy(out.error)
                && out.busyRetries < PROBE_BUSY_RETRIES) {
            try {
                Thread.sleep(PROBE_BUSY_PAUSE_MS);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                break;
            }
            out.busyRetries++;
            out.busyWaitMs += PROBE_BUSY_PAUSE_MS;
            try {
                out.raw = withTimeout(key, false, task, seconds);
                out.error = null;
            } catch (Throwable error) {
                out.error = error;
            }
        }
        if (out.error != null && allowRetry && ProbeAnalysis.isTimeout(out.error)
                && !ProbeAnalysis.isBusy(out.error)) {
            out.retried = true;
            out.retrySeconds = PROBE_RETRY_TIMEOUT_SEC;
            try {
                out.raw = withTimeout(key, false, task, PROBE_RETRY_TIMEOUT_SEC);
                out.error = null;
            } catch (Throwable error) {
                out.error = error;
            }
        }
        out.ms = android.os.SystemClock.elapsedRealtime() - started;
        return out;
    }

    private static String retrySuffix(ProbeCall call) {
        if (call == null) {
            return "";
        }
        StringBuilder out = new StringBuilder();
        if (call.retried) {
            out.append(";retry=").append(call.retrySeconds).append('s');
        }
        if (call.busyRetries > 0) {
            out.append(";busy_wait=").append(call.busyRetries).append('/')
                    .append(call.busyWaitMs).append("ms");
        }
        return out.toString();
    }

    /**
     * 探针搜索词：站点首页片名（若可用）+ 通用中文词 + ASCII 词，三类各一。
     *
     * <p>只用于验证「搜索能力是否存在」，不改站源实现、不影响真实搜索。
     */
    private static List<String> probeKeywords(String siteKeyword) {
        List<String> out = new ArrayList<>(3);
        if (siteKeyword != null && !siteKeyword.trim().isEmpty()) {
            out.add(siteKeyword.trim());
        }
        out.add("电影");
        out.add("naruto");
        return out;
    }

    private static String cloudPrecondition(String api) {
        String lower = api == null ? "" : api.toLowerCase();
        if (lower.contains("mydrive") || lower.contains("cloud")) {
            return "cloud-drive: 需要网盘登录";
        }
        return "";
    }

    private static String homeNote(ProbeAnalysis.Shape shape, String precondition) {
        if (shape == null || shape.length == 0) {
            return precondition.isEmpty() ? "返回为空" : precondition;
        }
        if (shape.vodIdCount > 0) {
            return "首页有 " + shape.vodIdCount + " 条";
        }
        if (shape.hasClass) {
            return "仅返回分类（" + shape.classCount + " 个），无 vod_id";
        }
        if (shape.hasList) {
            return "返回空列表";
        }
        return precondition.isEmpty()
                ? (shape.jsonLike ? "返回空容器" : "结构异常")
                : precondition;
    }

    private static void applyShape(ProbeRecord record, ProbeAnalysis.Shape shape) {
        if (record == null || shape == null) {
            return;
        }
        record.returnLength = shape.length;
        record.hasClass = shape.hasClass;
        record.classCount = shape.classCount;
        record.hasList = shape.hasList;
        record.listCount = shape.listCount;
        record.hasVodId = shape.hasVodId;
        record.vodIdCount = shape.vodIdCount;
        record.rawPreview = shape.preview;
    }

    private void emit(ProbeRecord record) {
        emittedRecords++;
        Log.i(TAG, "PROBE " + record.toJson());
    }

    private void emitSkipped(ProbeRecord base, String stage, String why) {
        ProbeRecord record = ProbeRecord.copy(base).stage(stage);
        record.status = "NOT_TESTED";
        record.note = why;
        emit(record);
    }

    /** 取 JSON 里某个字符串字段的第一个值。 */
    private static String firstField(String json, String field) {
        if (json == null || field == null || field.isEmpty()) {
            return "";
        }
        String needle = "\"" + field + "\":\"";
        int at = json.indexOf(needle);
        if (at < 0) {
            return "";
        }
        int start = at + needle.length();
        int end = json.indexOf('"', start);
        return end > start ? json.substring(start, end) : "";
    }

    private int countVodIds(String json) {
        if (json == null) {
            return 0;
        }
        int count = 0;
        int index = 0;
        while ((index = json.indexOf("\"vod_id\"", index)) >= 0) {
            count++;
            index += 8;
        }
        return count;
    }

    /**
     * 取第一个**非空**的 `vod_id` 字符串值。
     *
     * <p>不少站点会先给出 `"vod_id":""` 再给 `"type_id":"…"`，旧的实现会把
     * `type_id` 当成 id 传给详情接口（探针里能看到 `vod_id=type_id`）。这里逐个
     * 候选校验：必须是引号包裹、非空、且不含 JSON 结构字符。
     */
    private String firstVodId(String json) {
        if (json == null) {
            return "";
        }
        int from = 0;
        while (true) {
            int at = json.indexOf("\"vod_id\"", from);
            if (at < 0) {
                return "";
            }
            int colon = json.indexOf(':', at);
            if (colon < 0) {
                return "";
            }
            int start = json.indexOf('"', colon + 1);
            if (start < 0) {
                return "";
            }
            int end = json.indexOf('"', start + 1);
            if (end < 0) {
                return "";
            }
            String value = json.substring(start + 1, end).trim();
            boolean placeholder = value.equals("type_id") || value.equals("type_name")
                    || value.equals("vod_id") || value.equals("list") || value.equals("class");
            if (!placeholder && !value.isEmpty()
                    && value.indexOf(':') < 0 && value.indexOf(',') < 0
                    && value.indexOf('{') < 0 && value.indexOf('[') < 0) {
                return value;
            }
            from = end + 1;
        }
    }

    /** 建（或重建）spider 专用线程：带 Looper，并吞掉壳里抛出的未捕获异常。 */
    private synchronized void ensureSpiderThread() {
        if (spiderHandler != null) {
            return;
        }
        spiderThread = new android.os.HandlerThread("catvod-spider");
        spiderThread.setUncaughtExceptionHandler((thread, error) ->
                Log.w(TAG, "spider thread swallowed: " + error));
        spiderThread.start();
        spiderHandler = new android.os.Handler(spiderThread.getLooper());
    }

    /**
     * spider 自己不做超时（很多老 spider 的 OkHttp 没设 readTimeout），
     * 源站挂了会一直挂着转圈。这里统一包一层硬超时，把「源站不可达」变成可读错误。
     *
     * <p>实际执行交给 {@link SpiderTaskScheduler}：前台交互插队、后台探针让路、同一站点串行。
     * 超时只放弃等待，不强杀正在跑的调用（JVM 无法安全中断第三方 Spider），该站点在任务真正
     * 结束前保持占用，避免"超时后又被并发进入"。
     */
    private String withTimeout(String key, boolean foreground,
            java.util.concurrent.Callable<String> task, int seconds) throws Exception {
        return scheduler.call(key, foreground, task, seconds);
    }

    /** 带 taskId 的版本：Dart 侧用同一个 id 精确取消，日志也靠它串联。 */
    private String withTimeout(String taskId, String key, boolean foreground,
            java.util.concurrent.Callable<String> task, int seconds) throws Exception {
        return scheduler.call(taskId, key, foreground, task, seconds);
    }

    /** 取消一个正在排队/正在执行的 spider 任务（不提前释放槽位）。 */
    public void cancelTask(String taskId, String reason) {
        scheduler.cancel(taskId, reason);
    }

    /** 当前调度器快照，用于生命周期诊断。 */
    public String taskSnapshot() {
        return scheduler.snapshot();
    }

    /**
     * 探针在每一阶段开始前调用：只要前台在排队或刚用过，就让出并等后台在跑的调用收尾。
     */
    private void yieldStage() {
        if (!scheduler.yieldToForeground()) {
            return;
        }
        scheduler.awaitBackgroundIdle(8000L);
    }

    public String home(String key) throws Exception {
        String raw = withTimeout(key, true, () -> spider(key).homeContent(true), PAGE_BUDGET_SECONDS);
        if (raw != null) {
            int classAt = raw.indexOf("\"class\"");
            int listAt = raw.indexOf("\"list\"");
            String classSample = classAt >= 0
                    ? raw.substring(classAt, Math.min(classAt + 260, raw.length()))
                    : "<no class key>";
            String sample = listAt >= 0
                    ? raw.substring(listAt, Math.min(listAt + 200, raw.length()))
                    : "<no list key>";
            Log.i(TAG, "home[" + key + "] " + raw.length() + "B class: " + classSample
                    + " | list@ " + sample);
        } else {
            Log.i(TAG, "home[" + key + "] null");
        }
        return raw;
    }

    public String category(
            String key,
            String tid,
            String page,
            boolean quick,
            Map<String, String> filters
    ) throws Exception {
        HashMap<String, String> extend = filters == null
                ? new HashMap<>()
                : new HashMap<>(filters);
        try {
            String raw = withTimeout(key, true,
                    () -> spider(key).categoryContent(tid, page, quick, extend),
                    PAGE_BUDGET_SECONDS);
            Log.i(TAG, "category[" + key + "] tid=" + tid + " pg=" + page
                    + " quick=" + quick + " extend=" + extend + " -> " + (raw == null
                    ? "null"
                    : raw.length() + "B: " + raw.substring(0, Math.min(240, raw.length()))));
            return raw;
        } catch (Throwable error) {
            Log.w(TAG, "category[" + key + "] tid=" + tid + " failed: " + error);
            throw error;
        }
    }

    public String detail(String key, List<String> ids) throws Exception {
        String raw = withTimeout(key, true, () -> spider(key).detailContent(ids), PAGE_BUDGET_SECONDS);
        String patched = fillMissingPlayUrl(raw, ids, siteRootOf(key));
        Log.i(TAG, "detail[" + key + "] ids=" + ids + " -> " + (raw == null
                ? "null"
                : raw.length() + "B: " + raw.substring(0, Math.min(400, raw.length()))));
        return patched;
    }

    /**
     * 云盘类源（玩偶/多多等 Wogg、Pan 系）的常见形态：
     * `vod_play_from` 有若干线路，但 `vod_play_url` 是空串——选集要等 spider 在
     * playerContent 里按 flag 现拉。这里给每条线路补一个占位选集，
     * 让详情页能显示线路并点得动「立即观看」，episodeId 用原始 vod_id。
     */


    /** 站点根地址：ext 本身是 URL 时直接用；云盘类站点 ext 是 JSON，查已知站点表。 */
    private String siteRootOf(String key) {
        Site site = sites.get(key);
        String ext = site == null ? null : site.ext;
        if (ext != null && (ext.startsWith("http://") || ext.startsWith("https://"))) {
            return ext.endsWith("/") ? ext.substring(0, ext.length() - 1) : ext;
        }
        Map<String, String> known = new HashMap<>();
        known.put("玩偶", "https://www.wogg.net");
        known.put("WoGG", "https://www.wogg.net");
        return known.get(key);
    }
    // ── E1：云盘类线路的真实分享链接（设备侧取，PC 侧被 403）────────────────
    private static final java.util.regex.Pattern PAN_SHARE = java.util.regex.Pattern.compile(
            "https?://(?:pan\\.quark\\.cn/s/|pan\\.baidu\\.com/s/|www\\.aliyundrive\\.com/s/|www\\.alipan\\.com/s/)[A-Za-z0-9_\\-]+");

    /** 设备侧抓详情页 HTML（UA 用 okhttp，多数站点只拦浏览器 UA 的反向），抽网盘分享链接。 */
    private static String panShareOf(String siteRoot, String vodPath) {
        if (siteRoot == null || siteRoot.isEmpty() || vodPath == null || vodPath.isEmpty()) {
            return null;
        }
        String url = vodPath.startsWith("http") ? vodPath
                : siteRoot + (vodPath.startsWith("/") ? vodPath : "/" + vodPath);
        java.net.HttpURLConnection conn = null;
        try {
            conn = (java.net.HttpURLConnection) new java.net.URL(url).openConnection();
            conn.setConnectTimeout(6000);
            conn.setReadTimeout(9000);
            conn.setRequestProperty("User-Agent", "okhttp/3.15");
            conn.setRequestProperty("Referer", siteRoot + "/");
            conn.setRequestProperty("Accept", "*/*");
            if (conn.getResponseCode() / 100 != 2) {
                Log.i(TAG, "PAN fetch " + url + " -> HTTP " + conn.getResponseCode());
                return null;
            }
            java.io.ByteArrayOutputStream bos = new java.io.ByteArrayOutputStream();
            java.io.InputStream in = conn.getInputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0 && bos.size() < 2_000_000) {
                bos.write(buf, 0, n);
            }
            in.close();
            String html = new String(bos.toByteArray(), "UTF-8");
            java.util.regex.Matcher m = PAN_SHARE.matcher(html);
            if (m.find()) {
                // P2-08A5：分享链接含分享 ID，可再次打开该资源；只输出主机与 ID 长度。
                Log.i(TAG, "PAN share found: " + PanLog.shareSummary(m.group())
                        + " (page " + html.length() + "B)");
                return m.group();
            }
            Log.i(TAG, "PAN share none (page " + html.length() + "B) " + url);
        } catch (Throwable error) {
            Log.i(TAG, "PAN fetch failed: " + url + " :: " + error);
        } finally {
            if (conn != null) {
                conn.disconnect();
            }
        }
        return null;
    }
    private static String fillMissingPlayUrl(String raw, List<String> ids, String siteRoot) {
        if (raw == null || raw.isEmpty() || ids == null || ids.isEmpty()) {
            return raw;
        }
        try {
            com.google.gson.JsonObject root = com.google.gson.JsonParser
                    .parseString(raw).getAsJsonObject();
            com.google.gson.JsonArray list = root.has("list")
                    ? root.getAsJsonArray("list") : null;
            if (list == null || list.size() == 0) {
                return raw;
            }
            final String firstId = ids.get(0);
            boolean changed = false;
            for (int i = 0; i < list.size(); i++) {
                com.google.gson.JsonObject vod = list.get(i).getAsJsonObject();
                String from = vod.has("vod_play_from") && !vod.get("vod_play_from").isJsonNull()
                        ? vod.get("vod_play_from").getAsString() : "";
                String url = vod.has("vod_play_url") && !vod.get("vod_play_url").isJsonNull()
                        ? vod.get("vod_play_url").getAsString() : "";
                if (from.isEmpty() || !url.trim().isEmpty()) {
                    continue;
                }
                // P10-B1：多 ID 详情时每条缺 play_url 的 vod 应使用自己的 ID，
                // 不能都拿 ids[0]。优先 vod_id（必须属于本次请求），否则按位置映射，
                // 结果数不一致（部分失败）时退回首 ID 保持旧兼容。
                String vodId = firstId;
                if (vod.has("vod_id") && !vod.get("vod_id").isJsonNull()) {
                    String candidate = vod.get("vod_id").getAsString();
                    if (ids.contains(candidate)) {
                        vodId = candidate;
                    } else if (list.size() == ids.size()) {
                        vodId = ids.get(i);
                    }
                } else if (list.size() == ids.size()) {
                    vodId = ids.get(i);
                }
                String share = panShareOf(siteRoot, vodId);
                StringBuilder sb = new StringBuilder();
                String[] flags = from.split("\\$\\$\\$");
                for (int f = 0; f < flags.length; f++) {
                    if (f > 0) {
                        sb.append("$$$");
                    }
                    String flag = flags[f].trim();
                    if (flag.isEmpty()) {
                        continue;
                    }
                    String label = flag.contains("#") ? flag.substring(0, flag.indexOf('#')) : flag;
                    // 真实分享链接优先；拿不到才退回占位 id（保持可点，但会走云盘兜底）
                    sb.append(label).append('$').append(share != null ? share : vodId);
                }
                if (sb.length() > 0) {
                    vod.addProperty("vod_play_url", sb.toString());
                    changed = true;
                }
            }
            if (changed) {
                Log.i(TAG, "detail play_url empty -> filled from lines");
                return root.toString();
            }
        } catch (Throwable ignored) {
            // 解析失败就原样返回，不影响其它源
        }
        return raw;
    }

    public String search(String key, String keyword, boolean quick) throws Exception {
        return search(key, keyword, quick, null);
    }

    public String search(String key, String keyword, boolean quick, String taskId) throws Exception {
        String first = withTimeout(taskId, key, true,
                () -> spider(key).searchContent(keyword, quick), FOREGROUND_BUDGET_SECONDS);
        // 很多源 quick=true 时只回首页命中，空结果时按 TVBox 的做法再要一次全量
        if (isEmptySearch(first) && quick) {
            String second = withTimeout(taskId, key, true,
                    () -> spider(key).searchContent(keyword, false), FOREGROUND_BUDGET_SECONDS);
            if (!isEmptySearch(second)) {
                Log.i(TAG, "search retry(quick=false) hit: " + key);
                return second;
            }
        }
        return first;
    }

    private static boolean isEmptySearch(String raw) {
        if (raw == null) {
            return true;
        }
        String body = raw.trim();
        if (body.isEmpty()) {
            return true;
        }
        try {
            com.google.gson.JsonElement parsed =
                    com.google.gson.JsonParser.parseString(body);
            if (parsed.isJsonObject()) {
                com.google.gson.JsonElement list = parsed.getAsJsonObject().get("list");
                return list == null || !list.isJsonArray() || list.getAsJsonArray().isEmpty();
            }
        } catch (Throwable ignored) {
        }
        return body.length() < 8;
    }


    /**
     * P13：真实 Guard 壳把网盘登录态保存在自身加载器里的单例中；把 MAZHA 的
     * 各网盘 web 会话同步进去，避免 playerContent 再触发壳内原生扫码弹窗。
     */
    private void injectGuardPanCookie(Spider spider) {
        if (spider == null) return;
        if (!spider.getClass().getSimpleName().endsWith("Guard")) return;
        String quarkCookie = panCookies.getOrDefault("quark", "");
        String ucCookie = panCookies.getOrDefault("uc", "");
        String baiduCookie = panCookies.getOrDefault("baidu", "");
        try {
            Object real = spider;
            for (Class<?> c = spider.getClass(); c != null && c != Spider.class && c != Object.class; c = c.getSuperclass()) {
                for (Field field : c.getDeclaredFields()) {
                    if (Modifier.isStatic(field.getModifiers())) continue;
                    if (!Spider.class.isAssignableFrom(field.getType())) continue;
                    field.setAccessible(true);
                    Object value = field.get(spider);
                    if (value instanceof Spider && value != spider) {
                        real = value;
                        break;
                    }
                }
                if (real != spider) break;
            }
            ClassLoader loader = real.getClass().getClassLoader();
            if (loader == null) loader = Thread.currentThread().getContextClassLoader();
            if (loader == null) {
                Log.i(TAG, "guard cookie skip: no classloader site=" + spider.getClass().getName());
                return;
            }
            if (!quarkCookie.isEmpty()) {
                try {
                    Class<?> jClass = Class.forName("com.github.catvod.spider.merge.J", true, loader);
                    Object j = jClass.getMethod("g1").invoke(null);
                    if (j != null) {
                        try {
                            Method cS = jClass.getMethod("cS", String.class, List.class);
                            cS.invoke(j, quarkCookie, new ArrayList<>(Arrays.asList("夸父原", "夸父智")));
                        } catch (Throwable error) {
                            Log.i(TAG, "guard cookie cS failed: " + error.getClass().getSimpleName());
                        }
                        Field w = jClass.getField("W");
                        w.set(j, quarkCookie);
                        Field ee = jClass.getField("ee");
                        ee.set(j, quarkCookie);
                        Object valid = jClass.getMethod("v").invoke(j);
                        Log.i(TAG, "guard quark cookie injected site=" + spider.getClass().getSimpleName()
                                + " real=" + real.getClass().getSimpleName()
                                + " W.len=" + String.valueOf(w.get(j)).length()
                                + " ee.len=" + String.valueOf(ee.get(j)).length()
                                + " valid=" + valid);
                    }
                } catch (Throwable error) {
                    Log.i(TAG, "guard quark cookie inject failed site=" + spider.getClass().getSimpleName()
                            + " :: " + error.getClass().getSimpleName() + " " + error.getMessage());
                }
            }
            if (!ucCookie.isEmpty()) {
                try {
                    Class<?> lfClass = Class.forName("com.github.catvod.spider.merge.lF", true, loader);
                    Object lf = lfClass.getMethod("Zm").invoke(null);
                    if (lf != null) {
                        Field gc = lfClass.getField("Gc");
                        gc.set(lf, "");
                        try {
                            lfClass.getMethod("C7", String.class, List.class)
                                    .invoke(lf, ucCookie,
                                            new ArrayList<>(Arrays.asList("优汐智", "优汐无限")));
                        } catch (Throwable error) {
                            Log.i(TAG, "guard uc C7 failed: " + error.getClass().getSimpleName());
                        }
                        if (String.valueOf(gc.get(lf)).isEmpty()) {
                            gc.set(lf, ucCookie);
                        }
                        Field ow = lfClass.getField("OW");
                        Log.i(TAG, "guard uc cookie injected site=" + spider.getClass().getSimpleName()
                                + " real=" + real.getClass().getSimpleName()
                                + " Gc.len=" + String.valueOf(gc.get(lf)).length()
                                + " OW.len=" + String.valueOf(ow.get(lf)).length());
                    }
                } catch (Throwable error) {
                    Log.i(TAG, "guard uc cookie inject failed site=" + spider.getClass().getSimpleName()
                            + " :: " + error.getClass().getSimpleName() + " " + error.getMessage());
                }
            }
            if (!baiduCookie.isEmpty()) {
                try {
                    Class<?> baidu = Class.forName("com.github.catvod.spider.Cloud_baidu", true, loader);
                    Field zh = baidu.getDeclaredField("zH");
                    zh.setAccessible(true);
                    zh.set(null, baiduCookie);
                    try {
                        Field flag = baidu.getDeclaredField("i");
                        flag.setAccessible(true);
                        flag.setBoolean(null, true);
                    } catch (Throwable ignored) {
                    }
                    Class<?> stateClass = Class.forName("com.github.catvod.spider.merge.N0", true, loader);
                    Object state = stateClass.getMethod("Nl").invoke(null);
                    Class<?> sessionClass = Class.forName("com.github.catvod.spider.merge.B1", true, loader);
                    Object session = sessionClass.getConstructor().newInstance();
                    String bduss = cookieValue(baiduCookie, "BDUSS", "BDUSS_BFESS");
                    String stoken = cookieValue(baiduCookie, "STOKEN");
                    setPrivateField(sessionClass, session, "yq", bduss);
                    setPrivateField(sessionClass, session, "N", stoken);
                    setPrivateField(sessionClass, session, "SN", cookieValue(baiduCookie, "BAIDUID"));
                    setPrivateField(sessionClass, session, "i", cookieValue(baiduCookie, "devuid"));
                    setPrivateField(sessionClass, session, "tF", cookieValue(baiduCookie, "bdstoken", "BDSTOKEN"));
                    setPrivateField(sessionClass, session, "zH", cookieValue(baiduCookie, "PTOKEN", "ptoken"));
                    Field w = stateClass.getField("W");
                    w.set(state, session);
                    Log.i(TAG, "guard baidu cookie injected site=" + spider.getClass().getSimpleName()
                            + " real=" + real.getClass().getSimpleName()
                            + " zH.len=" + baiduCookie.length()
                            + " bduss=" + !bduss.isEmpty()
                            + " stoken=" + !stoken.isEmpty());
                } catch (Throwable error) {
                    Log.i(TAG, "guard baidu cookie inject failed site=" + spider.getClass().getSimpleName()
                            + " :: " + error.getClass().getSimpleName() + " " + error.getMessage());
                }
            }
        } catch (Throwable error) {
            Log.i(TAG, "guard cookie inject failed site=" + spider.getClass().getSimpleName()
                    + " :: " + error.getClass().getSimpleName() + " " + error.getMessage());
        }
    }

    private static String cookieValue(String cookie, String... names) {
        if (cookie == null || cookie.isEmpty()) return "";
        for (String part : cookie.split(";")) {
            int split = part.indexOf('=');
            if (split <= 0) continue;
            String key = part.substring(0, split).trim();
            for (String name : names) {
                if (name.equalsIgnoreCase(key)) return part.substring(split + 1).trim();
            }
        }
        return "";
    }

    private static void setPrivateField(Class<?> type, Object target, String name, String value)
            throws Exception {
        if (value.isEmpty()) return;
        Field field = type.getDeclaredField(name);
        field.setAccessible(true);
        field.set(target, value);
    }

    private static boolean isLoopbackHttp(String url) {
        try {
            URI target = new URI(url);
            String host = target.getHost();
            return "http".equalsIgnoreCase(target.getScheme()) && host != null
                    && ("127.0.0.1".equals(host) || "localhost".equalsIgnoreCase(host));
        } catch (Throwable ignored) {
            return false;
        }
    }

    /** P13：记住真实 Guard 本次 playerContent 返回的回环媒体地址（有界，不落盘）。 */
    private void rememberGuardPlayerUrl(String raw, Spider spider) {
        if (spider == null || !spider.getClass().getSimpleName().endsWith("Guard")) return;
        if (raw == null || raw.isEmpty()) return;
        try {
            JSONObject root = new JSONObject(raw);
            String url = root.optString("url", "").trim();
            if (!isLoopbackHttp(url)) return;
            guardPlayerUrls.remove(url);
            guardPlayerUrls.addFirst(url);
            while (guardPlayerUrls.size() > 32) guardPlayerUrls.pollLast();
        } catch (Throwable ignored) {
        }
    }

    /** P13：只有本次真实 Guard playerContent 返回过的精确回环地址才可放行。 */
    public boolean isGuardProxyUrl(String url) {
        if (url == null || url.trim().isEmpty()) return false;
        String targetUrl = url.trim();
        if (!isLoopbackHttp(targetUrl)) return false;
        boolean match = guardPlayerUrls.contains(targetUrl);
        Log.i(TAG, "guard proxy check " + LogSafe.describe(targetUrl)
                + " base=returned match=" + match);
        return match;
    }

    public String player(String key, String flag, String id, List<String> vipFlags)
            throws Exception {
        // P2-08A：id 常是整条播放 URL（含 hash/sign 等临时凭据），只输出结构描述。
        Log.i(TAG, LogSafe.playerRequest(key, flag, id, vipFlags));
        try {
            Spider current = spider(key);
            String raw = withTimeout(key, true, () -> {
                injectGuardPanCookie(current);
                return current.playerContent(flag, id,
                        vipFlags == null ? new ArrayList<>() : vipFlags);
            }, PAGE_BUDGET_SECONDS);
            rememberGuardPlayerUrl(raw, current);
            // P2-08A：不再打印 playerContent 原文（内含 url），只留长度与结构。
            Log.i(TAG, LogSafe.playerResult(key, raw));
            return raw;
        } catch (Throwable t) {
            Throwable cause = t;
            StringBuilder chain = new StringBuilder();
            while (cause != null && chain.length() < 400) {
                chain.append(cause.getClass().getName()).append(": ")
                        .append(cause.getMessage()).append(" | ");
                cause = cause.getCause();
            }
            Log.e(TAG, "player[" + key + "] failed: " + t.getClass().getName()
                    + " :: " + t.getMessage() + " :: stack=" + chain);
            StackTraceElement[] st = t.getStackTrace();
            if (st != null) {
                for (int i = 0; i < Math.min(4, st.length); i++) {
                    Log.e(TAG, "player[" + key + "] at " + st[i]);
                }
            }
            throw t;
        }
    }

    /** P10-E6: 直播 Spider 入口，返回配置声明的直播清单文本（JSON/M3U/TXT）。 */
    public String liveContent(String key, String flag) throws Exception {
        String raw = withTimeout(key, true,
                () -> spider(key).liveContent(flag == null ? "" : flag),
                PAGE_BUDGET_SECONDS);
        if (raw == null) return "";
        Log.i(TAG, "live[" + key + "] " + raw.length() + "B");
        return raw;
    }

    /**
     * P10-E5: invoke the global spider jar's CatVod JSON extension parser.
     * FongMi contract: Json<key>.parse(jxs, url) and
     * Mix<key>.parse(jxs, name, flag, url), both returning org.json.JSONObject.
     */
    public String parseJsonExt(String key, String flag, String name, String url,
                               String jxsJson, boolean mix) throws Exception {
        final String parserKey = key == null ? "" : key.trim();
        if (parserKey.isEmpty()) throw new IllegalArgumentException("解析器 key 为空");
        final String target = url == null ? "" : url;
        final String source = jxsJson == null || jxsJson.isEmpty() ? "{}" : jxsJson;
        try {
            return withTimeout("parse:" + parserKey, true, () -> {
                if (dexLoader == null) {
                    throw new IllegalStateException("尚未加载全局 spider JAR，无法使用 JAR 扩展解析器");
                }
                JSONObject root = new JSONObject(source);
                Class<?> clazz = loadSpiderClass("com.github.catvod.parser."
                        + (mix ? "Mix" : "Json") + parserKey, null);
                Object result;
                if (mix) {
                    LinkedHashMap<String, java.util.HashMap<String, String>> jxs =
                            new LinkedHashMap<>();
                    java.util.Iterator<String> it = root.keys();
                    while (it.hasNext()) {
                        String itemKey = it.next();
                        JSONObject item = root.optJSONObject(itemKey);
                        if (item == null) continue;
                        java.util.HashMap<String, String> value = new java.util.HashMap<>();
                        java.util.Iterator<String> fields = item.keys();
                        while (fields.hasNext()) {
                            String field = fields.next();
                            value.put(field, item.optString(field, ""));
                        }
                        jxs.put(itemKey, value);
                    }
                    java.lang.reflect.Method method = clazz.getMethod("parse",
                            LinkedHashMap.class, String.class, String.class, String.class);
                    result = method.invoke(null, jxs, name == null ? "" : name,
                            flag == null ? "" : flag, target);
                } else {
                    LinkedHashMap<String, String> jxs = new LinkedHashMap<>();
                    java.util.Iterator<String> it = root.keys();
                    while (it.hasNext()) {
                        String itemKey = it.next();
                        jxs.put(itemKey, root.optString(itemKey, ""));
                    }
                    java.lang.reflect.Method method = clazz.getMethod("parse",
                            LinkedHashMap.class, String.class);
                    result = method.invoke(null, jxs, target);
                }
                return result == null ? "" : result.toString();
            }, PAGE_BUDGET_SECONDS);
        } catch (java.lang.reflect.InvocationTargetException error) {
            Throwable cause = error.getCause();
            if (cause instanceof Exception) throw (Exception) cause;
            if (cause instanceof Error) throw (Error) cause;
            throw new IllegalStateException("JAR 解析器执行失败: " + cause, cause);
        }
    }

    public synchronized void destroyAll() {
        // P12 S2: no dialog survives an engine teardown; pending JS/JAR callers get a stable error.
        try {
            SpiderHostService.get().cancelAll(SpiderHostException.LIFECYCLE_CANCELLED);
        } catch (Throwable t) {
            Log.w(TAG, "spider host cancelAll failed: " + t);
        }
        for (Spider spider : spiders.values()) {
            try {
                spider.destroy();
            } catch (Throwable t) {
                Log.w(TAG, "destroy failed: " + t);
            }
        }
        spiders.clear();
    }

    /**
     * 下载订阅里的 spider jar 并用 DexClassLoader 挂上。
     *
     * TVBox 的 `csp_XXX` 站点并不是宿主内置的，而是各订阅自己发的 jar 里的类；
     * 早先只做 `Class.forName` 会直接 ClassNotFound（真机上报 SP360 就是这样）。
     */
    private boolean installSpiderJar(String raw) {
        String cacheKey = raw == null ? "" : raw.trim();
        if (cacheKey.equals(spiderRef) && dexLoader != null) {
            return true;
        }
        try {
            if (jarManager == null) {
                jarManager = new SpiderJarManager(cacheDir);
            }
            // 统一交给 manager：它同时理解 URL;md5;HASH 与可选的 ;sha256;HASH。
            SpiderJarManager.Result result = jarManager.ensure(raw, null, null);
            if (result == null || !result.ok || result.file == null) {
                String error = result == null ? "no-result" : String.valueOf(result.error);
                Log.w(TAG, "spider jar rejected: " + error);
                jarErrors.put("global:" + cacheKey, classifyJarFailure(error));
                return false;
            }
            jarErrors.remove("global:" + cacheKey);
            File jar = result.file;
            File dexOut = new File(cacheDir, "dex");
            //noinspection ResultOfMethodCallIgnored
            dexOut.mkdirs();
            sealReadOnly(jar);
            DexClassLoader candidate = new DexClassLoader(
                    jar.getAbsolutePath(),
                    dexOut.getAbsolutePath(),
                    null,
                    context.getClassLoader());
            // 先完整初始化候选 loader，成功之前不改 dexLoader，旧站点继续可用。
            try {
                Class.forName("com.orhanobut.logger.Logger", true, CatVodEngine.class.getClassLoader());
            } catch (Throwable t) {
                Log.w(TAG, "logger missing: " + t);
            }
            initJarContext(candidate);
            seedAllContextFields(jar, candidate);
            seedStaticContext(candidate);
            seedAllContextFields(jar, candidate);
            dexLoader = candidate;
            spiderRef = cacheKey;
            Log.i(TAG, "spider jar ready: url=" + result.url + " md5="
                    + (result.md5 == null ? "none" : result.md5)
                    + " sha256=" + result.sha256
                    + " size=" + jar.length() + " bytes cache=" + result.fromCache);
            return true;
        } catch (Throwable t) {
            // manager 已保留旧缓存；这里更不替换正在使用的 dexLoader。
            Log.w(TAG, "spider jar failed: " + t);
            jarErrors.put("global:" + cacheKey, classifyJarFailure(String.valueOf(t)));
            return false;
        }
    }

    /** 只按真实 URL 下载到临时文件；任何非 2xx 都抛出可读异常。 */
    private void downloadJar(String url, File target) throws IOException {
        deleteQuietly(target);
        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
        connection.setConnectTimeout(15000);
        connection.setReadTimeout(30000);
        connection.setInstanceFollowRedirects(true);
        connection.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android) M3CatVod");
        try {
            int code = connection.getResponseCode();
            if (code / 100 != 2) {
                throw new IOException("HTTP " + code);
            }
            try (InputStream input = connection.getInputStream();
                 FileOutputStream output = new FileOutputStream(target)) {
                byte[] buffer = new byte[8192];
                int read;
                while ((read = input.read(buffer)) != -1) {
                    output.write(buffer, 0, read);
                }
                output.flush();
                output.getFD().sync();
            }
        } finally {
            connection.disconnect();
        }
    }

    private static void copyFile(File from, File to) throws IOException {
        try (InputStream input = new FileInputStream(from);
             OutputStream output = new FileOutputStream(to)) {
            byte[] buffer = new byte[8192];
            int read;
            while ((read = input.read(buffer)) != -1) {
                output.write(buffer, 0, read);
            }
            output.flush();
            if (output instanceof FileOutputStream) {
                ((FileOutputStream) output).getFD().sync();
            }
        }
    }

    private static void deleteQuietly(File file) {
        if (file == null) {
            return;
        }
        try {
            //noinspection ResultOfMethodCallIgnored
            file.delete();
        } catch (Throwable ignored) {
            // 清理失败不影响主流程
        }
    }

    /**
     * 把 spider jar 里 assets/*.so 解到私有目录并 System.load。
     *
     * 饭太硬这类「加固 jar」的 csp_ 类在静态初始化时会用 ftyguard_v7/v8，
     * 这些 .so 只存在于 jar 的 assets 里；不解出来并加载，类初始化必然失败。
     */
    private void loadBundledNativeLibs(File jar) {
        try {
            if (!jar.isFile() || jar.length() == 0) {
                return;
            }
            boolean is64 = android.os.Build.SUPPORTED_64_BIT_ABIS.length > 0;
            File libDir = new File(cacheDir, "spiderlib");
            //noinspection ResultOfMethodCallIgnored
            libDir.mkdirs();
            try (java.util.zip.ZipFile zip = new java.util.zip.ZipFile(jar)) {
                java.util.Enumeration<? extends java.util.zip.ZipEntry> entries = zip.entries();
                while (entries.hasMoreElements()) {
                    java.util.zip.ZipEntry entry = entries.nextElement();
                    String name = entry.getName();
                    if (!name.startsWith("assets/") || !name.endsWith(".so")) {
                        continue;
                    }
                    // v8 = arm64，v7 = armv7；只加载当前架构那份
                    boolean arm64Lib = name.contains("_v8");
                    boolean armv7Lib = name.contains("_v7");
                    if ((is64 && armv7Lib) || (!is64 && arm64Lib)) {
                        continue;
                    }
                    File target = new File(libDir, new File(name).getName());
                    try (java.io.InputStream input = zip.getInputStream(entry);
                         java.io.OutputStream output = new java.io.FileOutputStream(target)) {
                        byte[] buffer = new byte[8192];
                        int read;
                        while ((read = input.read(buffer)) != -1) {
                            output.write(buffer, 0, read);
                        }
                    }
                    System.load(target.getAbsolutePath());
                    Log.i(TAG, "spider native lib loaded: " + target.getName());
                }
            }
        } catch (Throwable error) {
            Log.w(TAG, "spider native libs failed: " + error);
        }
    }

    /**
     * 对齐 TVBox `JarLoader.loadClassLoader`：jar 加载后必须反射调用
     * `com.github.catvod.spider.Init.init(Context)`，否则 Local/加密/加固壳都没初始化，
     * 站点一 new 就 NPE（我们之前踩的就是这个）。
     */
    private void initJarContext(DexClassLoader loader) {
        if (loader == null) {
            return;
        }
        try {
            Class<?> initClass = loader.loadClass("com.github.catvod.spider.Init");
            try {
                java.lang.reflect.Method init = initClass.getMethod("init", Context.class);
                // 对齐 FongMi：Init.init 收的是 Application，不是 Activity。
                // 传 Activity 时 jar 内部按 Application 取值会拿到 null，
                // 之后拼请求头（addHeader(name, null)）直接 NPE —— WoGG 就是这么崩的。
                Object host = context;
                init.invoke(null, host);
                Log.i(TAG, "spider Init.init(application) ok: " + host.getClass().getName());
                seedStaticContext(loader);
                // 把 Init 暴露的其它入口/字段打出来：用于定位 spider 依赖的宿主值
                StringBuilder names = new StringBuilder();
                for (java.lang.reflect.Method method : initClass.getDeclaredMethods()) {
                    names.append(method.getName()).append('(')
                            .append(method.getParameterCount()).append(") ");
                }
                for (java.lang.reflect.Field field : initClass.getDeclaredFields()) {
                    try {
                        field.setAccessible(true);
                        names.append(field.getName()).append('=')
                                .append(field.get(null)).append(' ');
                    } catch (Throwable ignored) {
                        names.append(field.getName()).append("=? ");
                    }
                }
                Log.i(TAG, "Init surface: " + names);
            } catch (NoSuchMethodException noInit) {
                Log.i(TAG, "spider jar has Init but no init(Context)");
            }
        } catch (Throwable error) {
            // 内置类（无 Init）或加固壳初始化失败：记录下来，站点创建时会再报一次
            Throwable root = error;
while (root instanceof java.lang.reflect.InvocationTargetException && root.getCause() != null) root = root.getCause();
Log.w(TAG, "spider Init.init skipped: " + root + " @ " + firstFrame(root));
            if (root instanceof Error) Log.w(TAG, "spider Init.init root is Error: " + root.getClass().getName());
        }
    }

    private static String classifyJarFailure(String error) {
        String e = error == null ? "" : error.toLowerCase(java.util.Locale.ROOT);
        if (e.contains("invalid-spec")) return "invalid_spec";
        if (e.contains("checksum") || e.contains("md5-mismatch") || e.contains("sha256-mismatch")) {
            return "checksum";
        }
        if (e.contains("not-a-jar-zip")) return "not_jar";
        if (e.contains("cache-dir")) return "cache_io";
        if (e.contains("cancelled")) return "cancelled";
        if (e.contains("classnotfound") || e.contains("noclassdeffound")) {
            return "missing_dependency";
        }
        if (e.contains("dexclassloader") || e.contains("dex2oat") || e.contains("optimized")) {
            return "dex_load";
        }
        return "io";
    }

    /** P10-F F2: query downloaded jar versions, cache hits and classified errors. */
    public synchronized Map<String, Object> spiderJarStatus() {
        java.util.List<Map<String, Object>> jars = new java.util.ArrayList<>();
        if (jarManager != null) {
            for (SpiderJarManager.Result r : jarManager.snapshot()) {
                Map<String, Object> item = new java.util.LinkedHashMap<>();
                item.put("url", r.url);
                item.put("ok", r.ok);
                item.put("md5", r.md5);
                item.put("sha256", r.sha256);
                item.put("bytes", r.bytes);
                item.put("fromCache", r.fromCache);
                item.put("error", r.error);
                item.put("path", r.file == null ? "" : r.file.getAbsolutePath());
                jars.add(item);
            }
        }
        Map<String, Object> out = new java.util.LinkedHashMap<>();
        out.put("jars", jars);
        out.put("errors", new java.util.LinkedHashMap<>(jarErrors));
        out.put("globalSpec", spiderRaw);
        out.put("sites", sites.size());
        return out;
    }

    /**
     * Force-download and re-verify every configured jar. Active loaders are
     * intentionally untouched until the caller reapplies the config, so a
     * failed refresh keeps the running spider version.
     */
    public synchronized Map<String, Object> refreshSpiderJars() {
        if (jarManager == null) {
            jarManager = new SpiderJarManager(cacheDir);
        }
        java.util.LinkedHashSet<String> specs = new java.util.LinkedHashSet<>();
        if (spiderRaw != null && !spiderRaw.isEmpty()) specs.add(spiderRaw);
        for (Site s : sites.values()) {
            if (s.jar != null && !s.jar.trim().isEmpty()) specs.add(s.jar.trim());
        }
        for (String spec : specs) {
            try {
                SpiderJarManager.Result r = jarManager.ensure(spec, null, null, true);
                if (r == null || !r.ok) {
                    jarErrors.put("refresh:" + spec, classifyJarFailure(
                            r == null ? "no-result" : r.error));
                } else {
                    jarErrors.remove("refresh:" + spec);
                }
            } catch (Throwable t) {
                jarErrors.put("refresh:" + spec, classifyJarFailure(String.valueOf(t)));
            }
        }
        Map<String, Object> out = spiderJarStatus();
        out.put("refreshedSpecs", specs.size());
        out.put("applied", false);
        return out;
    }

    /** P10-F F2: delete cached jar files; next setConfig downloads them again. */
    public synchronized int clearSpiderJarCache() {
        int removed = jarManager == null ? 0 : jarManager.evictAll();
        jarErrors.clear();
        return removed;
    }

    private synchronized DexClassLoader loadSiteLoader(Site site) throws Exception {
        if (site.jar == null || site.jar.trim().isEmpty()) {
            return null;
        }
        String spec = site.jar.trim();
        DexClassLoader cached = siteLoaders.get(spec);
        if (cached != null) {
            return cached;
        }
        if (jarManager == null) {
            jarManager = new SpiderJarManager(cacheDir);
        }
        SpiderJarManager.Result result = jarManager.ensure(spec, null, null);
        if (!result.ok || result.file == null) {
            String error = String.valueOf(result.error);
            jarErrors.put("site:" + site.key, classifyJarFailure(error));
            throw new IOException("站点 jar 下载/校验失败：" + error);
        }
        jarErrors.remove("site:" + site.key);
        File dexOut = new File(cacheDir, "dex-site");
        //noinspection ResultOfMethodCallIgnored
        dexOut.mkdirs();
        sealReadOnly(result.file);
        DexClassLoader loader = new DexClassLoader(
                result.file.getAbsolutePath(),
                dexOut.getAbsolutePath(),
                null,
                context.getClassLoader());
        initJarContext(loader);
        seedAllContextFields(result.file, loader);
        seedStaticContext(loader);
        seedAllContextFields(result.file, loader);
        siteLoaders.put(spec, loader);
        Log.i(TAG, "site jar ready: " + site.name + " sha256=" + result.sha256
                + " bytes=" + result.file.length());
        return loader;
    }

    private synchronized Spider spider(String key) throws Exception {
        Spider cached = spiders.get(key);
        if (cached != null) {
            return cached;
        }
        Site site = sites.get(key);
        if (site == null) {
            throw new IllegalStateException("站点未加载：" + key);
        }
        Spider spider = create(site);
        spider.siteKey = site.key;
        // 宿主注入 Net：不少 spider（含 js 源）直接用 Spider.net 发请求
        spider.net = new com.github.catvod.net.Net();
        spider.init(context, adaptExt(spider.getClass().getSimpleName(), site.ext));
        spiders.put(key, spider);
        return spider;
    }

    /**
     * 每个 spider 对 ext 的期待不一样，这里按类名做最小适配。
     *
     * <p>已知：`Bili` 的 ext 是 `{"json":"https://…"}` 形式，它自己会直接拿 ext
     * 当 URL 发请求，所以要先取出 `json` 字段；其它 spider 原样传递。
     * 不做全局拆分——像 `Wogg` 之类会自己解析 ext 的对象字段。
     */
    private static String adaptExt(String simpleName, String ext) {
        if (ext == null || ext.isEmpty()) {
            return ext;
        }
        String name = simpleName == null ? "" : simpleName;
        if (name.startsWith("Bili") && ext.trim().startsWith("{")) {
            try {
                JSONObject obj = new JSONObject(ext.trim());
                String url = obj.optString("json", "");
                if (url.isEmpty()) {
                    url = obj.optString("url", "");
                }
                if (!url.isEmpty()) {
                    Log.i(TAG, "adaptExt " + name + " -> json url");
                    return url;
                }
            } catch (Throwable ignored) {
            }
        }
        return ext;
    }

    /**
     * 站点类型分发：
     * - `csp_XXX`：先查宿主 classpath（CatVodSpider 源码里的类），再查订阅 spider jar；
     * - 以 `.js` 结尾或 `js:` 开头：交给 {@link JsSpider}（QuickJS 执行）；
     * - 其余（裸 JSON API、xml 源）：不在 CatVodSpider 内核范围内，明确抛错让 UI 换源。
     */
    private Spider create(Site site) throws Exception {
        String api = site.api == null ? "" : site.api.trim();
        if (api.startsWith("csp_")) {
            String simple = api.substring(4);
            int dollar = simple.indexOf('$');
            if (dollar > 0) {
                simple = simple.substring(0, dollar);
            }
            // TVBox 的约定：`csp_Foo` 既可能是类 csp_Foo，也可能是类 Foo（dex 里通常不带前缀）。
            // 加固包 csp_FooGuard 再额外试 Foo / FooGuard 的非加固版本。
            java.util.LinkedHashSet<String> candidates = new java.util.LinkedHashSet<>();
            String bare = simple.startsWith("csp_") ? simple.substring(4) : simple;
            final boolean guarded = bare.endsWith("Guard");
            if (guarded) {
                bare = bare.substring(0, bare.length() - "Guard".length());
                // P13-R2: csp_XXXGuard 必须先加载真正的加固壳。壳会在
                // Init.init(Application) 后从订阅 jar 的 classloader 资源里
                // 解出配套 native 库并委托到加密实现；过去先试裸名会被
                // gao/fallback 里的旧同名类截胡（如 Wogg -> 旧 Ali），
                // 既丢详情里的真实播放参数，也绕过真实扫码交互协议。
                candidates.add(simple);
                candidates.add("csp_" + bare + "Guard");
                candidates.add(bare);
                candidates.add("csp_" + bare);
            } else {
                candidates.add(simple);
                candidates.add(bare);
                candidates.add("csp_" + bare);
            }
            DexClassLoader siteLoader = loadSiteLoader(site);
            Throwable lastError = null;
            String className;
            for (String candidate : candidates) {
                className = "com.github.catvod.spider." + candidate;
                Class<?> clazz;
                try {
                    clazz = loadSpiderClass(className, siteLoader);
                } catch (ClassNotFoundException notFound) {
                    lastError = notFound;
                    if (guarded) {
                        Log.i(TAG, "GUARD-EXT " + site.name + " api=" + site.api
                                + " ext=" + String.valueOf(site.ext));
                    }
                    continue;
                }
                try {
                    return (Spider) clazz.getDeclaredConstructor().newInstance();
                } catch (Throwable error) {
                    lastError = error;
                    Throwable cause = error;
                    while (cause.getCause() != null && cause.getCause() != cause) {
                        cause = cause.getCause();
                    }
                    String detail = String.valueOf(cause.getMessage());
                    // 加固类（*Guard）在别的 App 里一定是坏的：不管报 JNI_ERR 还是它自己的 NPE，
                    // 都继续试下一个候选（未加固裸名 / 备用包里的同名实现）。
                    if (candidate.endsWith("Guard")
                            || detail.contains("JNI_ERR")
                            || cause instanceof UnsatisfiedLinkError) {
                        Log.w(TAG, "candidate blocked: " + candidate + " -> " + detail + " ext=" + String.valueOf(site.ext).substring(0, Math.min(90, String.valueOf(site.ext).length())));
                        continue;
                    }
                    throw new IllegalStateException(
                            "站点「" + site.name + "」初始化失败：" + detail, error);
                }
            }
            Throwable root = lastError;
            while (root != null && root.getCause() != null && root.getCause() != root) {
                root = root.getCause();
            }
            String rootText = root == null ? "" : String.valueOf(root.getMessage());
            if (rootText.contains("JNI_ERR") || root instanceof UnsatisfiedLinkError) {
                throw new IllegalStateException(
                        "站点「" + site.name + "」只有加固版 spider（guard 原生库拒绝在本 App 加载），"
                                + "换一个普通站源或 js 源", lastError);
            }
            throw new IllegalStateException(
                    "站点「" + site.name + "」的 spider 加载失败：" + rootText, lastError);
        }
        if (api.endsWith(".js") || api.startsWith("js:") || api.startsWith("js_")) {
            return new HybridJsSpider(api, site.ext);
        }
        throw new UnsupportedOperationException(
                "站点「" + site.name + "」的源类型不在 CatVodSpider 内核里：" + api);
    }

    /**
     * 依次在三个地方找类：
     * ① 内置（源码里的类 / 已打进 APK 的类）
     * ② 订阅自带的 spider jar
     * ③ 内置的「公开 spider 备用包」assets/spiders/fallback.jar
     *
     * 第 ③ 条是为了对付加固包：订阅里的 csp_FooGuard 在别的 App 里必挂，
     * 而公开包里往往有同名未加固实现（比如 WoGG），能直接顶上。
     */
    /** 把 assets/spiders/gao.jar 解到私有目录并建加载器；里面是未加固的 Wogg / Ali 等实现。 */
    private void installGaoJar() {
        try {
            File dir = new File(cacheDir, "gao");
            if (!dir.exists()) //noinspection ResultOfMethodCallIgnored
                dir.mkdirs();
            File jar = new File(dir, "gao.jar");
            if (!jar.exists() || jar.length() < 1024) {
                java.io.InputStream in = context.getAssets().open("spiders/gao.jar");
                java.io.FileOutputStream out = new java.io.FileOutputStream(jar);
                byte[] buf = new byte[8192];
                int n;
                while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                out.close();
                in.close();
            }
            File dexOut = new File(cacheDir, "gaodex");
            if (!dexOut.exists()) //noinspection ResultOfMethodCallIgnored
                dexOut.mkdirs();
            sealReadOnly(jar);
            DexClassLoader loader = new DexClassLoader(
                    jar.getAbsolutePath(), dexOut.getAbsolutePath(), null, context.getClassLoader());
            try {
                Class<?> init = loader.loadClass("com.github.catvod.spider.Init");
                java.lang.reflect.Method m = init.getMethod("init", Context.class);
                m.invoke(null, context);
                Log.i(TAG, "gao Init.init ok");
            } catch (Throwable ignored) {
            }
            gaoLoader = loader;
            Log.i(TAG, "gao jar ready: " + jar.length() + " bytes");
        } catch (Throwable t) {
            Log.w(TAG, "gao jar failed: " + t);
        }
    }

    /**
     * 订阅里的 `*Guard` 类（加固壳运行时 defineClass）在 dex 里根本不存在，
     * 未加固的同名实现（Wogg / WoGG）可以顶上。这里做一次别名映射。
     */
    /**
     * 加固类 → 未加固实现的映射表。
     *
     * <p>订阅里的 `csp_XxxGuard` 只有加固包才跑得起来（guard `.so` 校验签名，
     * 本 App 一加载就 `JNI_ERR`），但 gao.jar / fallback.jar 里常有同一产品的
     * 未加固版本。这里把「已知同名/同产品」的对应关系列出来，加载时优先用
     * 未加固的那份顶上。
     *
     * <p>注意：ext 是加密串的 guard 站（T4 / AppSx / App99 / UuSs / Seedhub …）
     * 即使换到同名类也跑不通——密钥在加固包里，所以这里不列。
     */
    private static final java.util.Map<String, String> GUARD_ALIAS =
            new java.util.HashMap<String, String>();

    static {
        GUARD_ALIAS.put("DouDou", "DouDou");
        GUARD_ALIAS.put("Doubao", "DouDou");
        GUARD_ALIAS.put("Libvio", "Libvio");
        GUARD_ALIAS.put("Bttwoo", "Bttwoo");
        GUARD_ALIAS.put("Jpys", "Jpys");
        GUARD_ALIAS.put("AppTT", "AppTT");
        GUARD_ALIAS.put("Auete", "Auete");
        GUARD_ALIAS.put("SixV", "Xb6v");
        GUARD_ALIAS.put("Dm84", "Dm84");
        GUARD_ALIAS.put("Kanqiu", "Kanqiu");
        GUARD_ALIAS.put("JPJ", "Jianpian");
        GUARD_ALIAS.put("Alllive", "Alllive");
        GUARD_ALIAS.put("FirstAid", "FirstAid");
        GUARD_ALIAS.put("KkSs", "KkSs");
        GUARD_ALIAS.put("Push", "Push");
        GUARD_ALIAS.put("XPath", "XPathMac");
        GUARD_ALIAS.put("S_zps", "PanSearch");
        GUARD_ALIAS.put("Wogg", "Wogg");
    }

    private static String aliasClassName(String className) {
        String simple = className.substring(className.lastIndexOf('.') + 1);
        if (simple.startsWith("csp_")) simple = simple.substring(4);
        if (simple.endsWith("Guard")) simple = simple.substring(0, simple.length() - 5);
        String mapped = GUARD_ALIAS.get(simple);
        if (mapped != null) {
            return "com.github.catvod.spider." + mapped;
        }
        if (simple.toLowerCase(java.util.Locale.ROOT).startsWith("wogg")) {
            return "com.github.catvod.spider.Wogg";
        }
        return null;
    }
    private Class<?> loadSpiderClass(String className, DexClassLoader siteLoader) throws ClassNotFoundException {
        // A requested *Guard class must first resolve its real subscription wrapper.
        // The wrapper's Init.init() path loads the encrypted payload from the same
        // jar; only if that exact class is absent do we fall back to legacy aliases.
        // P13-R2: a subscription spider jar is usually configured globally via
        // `spider`, not per-site.  In that case siteLoader is null while the
        // real *Guard wrapper lives in dexLoader and initJarContext(dexLoader)
        // has already run.  Try every subscription loader before any legacy
        // alias, otherwise gao's old Wogg hides the interactive guard wrapper.
        if (className.endsWith("Guard")) {
            DexClassLoader[] guardLoaders = {siteLoader, dexLoader, fallbackLoader};
            String[] guardSources = {"site", "primary", "fallback"};
            for (int i = 0; i < guardLoaders.length; i++) {
                DexClassLoader loader = guardLoaders[i];
                if (loader == null) continue;
                try {
                    Class<?> guard = loader.loadClass(className);
                    Log.i(TAG, "GUARD exact " + className + " (" + guardSources[i] + ")");
                    return guard;
                } catch (ClassNotFoundException ignored) {
                }
            }
        }
        // Wogg must come from the gao jar: the copy inside the subscription jar still
        // points at wogg.xxooo.cf (now resolves to [::]). gao's one uses www.wogg.net.
        {
            String preferred = aliasClassName(className);
            DexClassLoader gaoFirst = gaoLoader;
            if (preferred != null) {
                if (gaoFirst != null) {
                    try {
                        Class<?> hit = gaoFirst.loadClass(preferred);
                        Log.i(TAG, "ALIAS " + className + " -> " + preferred + " (gao)");
                        return hit;
                    } catch (ClassNotFoundException ignored) {
                    }
                }
                // gao 里没有：继续走普通三级查找，但先把别名记下来，
                // fallback.jar 里往往有同名未加固实现。
                Log.i(TAG, "ALIAS " + className + " -> " + preferred + " (fallback?)");
            }
        }
        if (siteLoader != null) {
            try {
                return siteLoader.loadClass(className);
            } catch (ClassNotFoundException ignored) {
            }
        }
        try {
            return Class.forName(className);
        } catch (ClassNotFoundException notBuiltIn) {
            ClassNotFoundException last = notBuiltIn;
            DexClassLoader primary = dexLoader;
            if (primary != null) {
                try {
                    return primary.loadClass(className);
                } catch (ClassNotFoundException notInPrimary) {
                    last = notInPrimary;
                }
            }
            DexClassLoader fallback = fallbackLoader;
            if (fallback != null) {
                try {
                    return fallback.loadClass(className);
                } catch (ClassNotFoundException notInFallback) {
                    last = notInFallback;
                }
            }
            throw new ClassNotFoundException(
                    className + "（内置 / 订阅 jar / 备用包里都没有）", last);
        }
    }

    /**
     * 加固/混淆过的 spider 常把 Context 存成自己的静态字段，宿主不塞就会在后台线程
     * `Toast.makeText(null, …)` 直接崩主线程（我们踩过：merge.Nl）。
     * 这里把几个已知承载类的静态 Context / Activity 字段补上。
     */
    private void seedStaticContext(DexClassLoader loader) {
        String[] candidates = {
                "com.github.catvod.spider.Init",
                "com.github.catvod.spider.merge.Nl",
                "com.github.catvod.spider.merge.Nh",
                "com.github.catvod.spider.merge.k",
                "com.github.catvod.crawler.Spider",
        };
        for (String name : candidates) {
            try {
                Class<?> clazz = Class.forName(name, true, loader);
                for (java.lang.reflect.Field field : clazz.getDeclaredFields()) {
                    if (!java.lang.reflect.Modifier.isStatic(field.getModifiers())) {
                        continue;
                    }
                    Class<?> type = field.getType();
                    if (!Context.class.isAssignableFrom(type)
                            && !android.app.Activity.class.isAssignableFrom(type)
                            && !android.app.Application.class.isAssignableFrom(type)) {
                        continue;
                    }
                    try {
                        field.setAccessible(true);
                        if (field.get(null) == null) {
                            field.set(null, context);
                            Log.i(TAG, "seeded context: " + name + "." + field.getName());
                        }
                    } catch (Throwable ignored) {
                        // 字段类型对不上就跳过
                    }
                }
            } catch (Throwable ignored) {
                // 这个类不存在，正常
            }
        }
    }

    /**
     * 扫描 spider jar 里的所有类，把「静态且为 null 的 Context/Activity 字段」补成应用 context。
     *
     * 加固壳经常把 context 存在自己的静态字段里，宿主不塞就会在后台
     * `Toast.makeText(null, …)` 崩主线程（实测 merge.Nl 就是）。
     */
    private void seedAllContextFields(java.io.File jar, DexClassLoader loader) {
        int seeded = 0;
        dalvik.system.DexFile dex = null;
        try {
            dex = new dalvik.system.DexFile(jar);
            java.util.Enumeration<String> names = dex.entries();
            while (names.hasMoreElements()) {
                String name = names.nextElement();
                try {
                    Class<?> clazz = Class.forName(name, false, loader);
                    for (java.lang.reflect.Field field : clazz.getDeclaredFields()) {
                        if (!java.lang.reflect.Modifier.isStatic(field.getModifiers())) {
                            continue;
                        }
                        Class<?> type = field.getType();
                        final boolean isContextLike = Context.class.isAssignableFrom(type)
                                || android.app.Activity.class.isAssignableFrom(type)
                                || android.app.Application.class.isAssignableFrom(type);
                        // 顺带把所有 static String 的 null 字段填成空串：
                        // 部分 spider（WoGG 等）会把静态字符串拿去拼请求头，
                        // null 传进 OkHttp 的 addHeader 会 NPE，整站直接不可用。
                        final boolean isStringLike = type == String.class;
                        if (!isContextLike && !isStringLike) {
                            continue;
                        }
                        try {
                            field.setAccessible(true);
                            if (field.get(null) == null) {
                                field.set(null, isContextLike ? context : "");
                                seeded++;
                            }
                        } catch (Throwable ignored) {
                            // final / 类型不匹配就跳过
                        }
                    }
                } catch (Throwable ignored) {
                    // 单个类加载失败（缺依赖）不影响其它类
                }
            }
        } catch (Throwable error) {
            Log.w(TAG, "seed context scan failed: " + error);
        } finally {
            try {
                if (dex != null) {
                    dex.close();
                }
            } catch (Throwable ignored) {
                // 关闭失败无所谓
            }
        }
        Log.i(TAG, "seeded static context fields: " + seeded);
    }

    /** 把内置的公开 spider 备用包落到私有目录并建 loader。 */
    private void installFallbackJar() {
        try {
            File jar = new File(cacheDir, "fallback-spider.jar");
            if (!jar.isFile() || jar.length() == 0) {
                try (java.io.InputStream input = context.getAssets()
                        .open("spiders/fallback.jar");
                     java.io.OutputStream output = new java.io.FileOutputStream(jar)) {
                    byte[] buffer = new byte[8192];
                    int read;
                    while ((read = input.read(buffer)) != -1) {
                        output.write(buffer, 0, read);
                    }
                }
            }
            File dexOut = new File(cacheDir, "dex-fallback");
            //noinspection ResultOfMethodCallIgnored
            dexOut.mkdirs();
            sealReadOnly(jar);
            fallbackLoader = new DexClassLoader(
                    jar.getAbsolutePath(),
                    dexOut.getAbsolutePath(),
                    null,
                    context.getClassLoader());
            initJarContext(fallbackLoader);
            Log.i(TAG, "fallback spider jar ready (" + jar.length() + " bytes)");
        } catch (Throwable error) {
            Log.w(TAG, "fallback spider jar failed: " + error);
        }
    }

    /**
     * targetSdk 34 起，DexClassLoader 拒绝加载「应用自己可写」的 dex（
     * SecurityException: Writable dex file）。缓存目录里的 jar 天生可写，
     * 拷完必须去掉写权限，否则 gao/fallback/spider 三个包全部挂不上。
     */
    private static void sealReadOnly(File jar) {
        try {
            //noinspection ResultOfMethodCallIgnored
            jar.setReadOnly();
        } catch (Throwable ignored) {
        }
    }

    /** M0 定位实验（C3）：把当前线程调用栈前 depth 帧拼成一行行文本，用于「谁在读 Activity」。 */
    private static String stackOf(int depth) {
        StackTraceElement[] frames = Thread.currentThread().getStackTrace();
        StringBuilder sb = new StringBuilder();
        int shown = 0;
        for (StackTraceElement frame : frames) {
            String cls = frame.getClassName();
            if (cls.equals(Thread.class.getName()) || cls.equals(CatVodEngine.class.getName())) continue;
            sb.append("HOST PROBE   at ").append(cls).append('.').append(frame.getMethodName())
                    .append('(').append(frame.getFileName()).append(':').append(frame.getLineNumber()).append(")\n");
            if (++shown >= depth) break;
        }
        return sb.toString().trim();
    }

    private static String firstFrame(Throwable t) {        StackTraceElement[] st = t.getStackTrace();
        return st.length == 0 ? "-" : st[0].toString();
    }}