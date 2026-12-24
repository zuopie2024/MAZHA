package com.m3catvod.proxy;

import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

/**
 * 应用侧代理运行时：生命周期 / 端口 / 能力注册 / URL 生成契约。
 *
 * <pre>
 * UNINIT ──start()──► BINDING ──bind ok──► READY(port=P)
 *                        │                    │
 *                        └──bind fail──► FAILED ──start()──► BINDING …
 * 任意状态 ──stop()──► STOPPED ──start()──► BINDING
 * </pre>
 *
 * <p>硬约束：
 * <ul>
 *   <li>只绑定 127.0.0.1；</li>
 *   <li>首选 9978，被占用时退回系统分配端口，并记录真实端口；</li>
 *   <li>READY 必须同时满足：socket 已绑定 + accept 线程存活；</li>
 *   <li>{@link #baseUrl()} 只在 READY 且端口 &gt; 0 时非空；</li>
 *   <li>未 READY 时 {@link #urlFor} 抛 {@link ProxyUnavailableException}，绝不返回 {@code :-1}。</li>
 * </ul>
 */
public final class ProxyRuntime {

    public enum State {
        UNINIT, BINDING, READY, FAILED, STOPPED
    }

    /** 首选端口（历史常量）。 */
    public static final int PREFERRED_PORT = 9978;

    /** 日志出口：Android 侧接 Log.i，JVM 测试接 System.out。 */
    public interface LogSink {
        void log(String line);
    }

    private static final LogSink DEFAULT_SINK = line -> System.out.println(line);
    private static volatile ProxyRuntime instance;

    private final Object lock = new Object();
    private final String bindHost;
    private final String label;
    private final LogSink log;

    private volatile State state = State.UNINIT;
    private ProxyServer server;
    private int port = -1;
    private boolean fallbackPort;
    private String failureReason = "";
    private int startCount;
    private int stopCount;
    private long lastStartAtMs;
    private long lastStopAtMs;

    // ---- 资源计数（B2-2a：用于证明"关闭后不遗留 socket / 流 / 看门狗"）
    private final ProxyHeaderTickets headerTickets = new ProxyHeaderTickets();
    private final AtomicInteger activeConnections = new AtomicInteger();
    private final AtomicInteger activeStreams = new AtomicInteger();
    private final AtomicInteger activeWatchdogs = new AtomicInteger();
    private final AtomicLong totalStreams = new AtomicLong();
    private final AtomicLong totalBytes = new AtomicLong();

    public ProxyRuntime() {
        this("127.0.0.1");
    }

    public ProxyRuntime(String bindHost) {
        this(bindHost, "app", DEFAULT_SINK);
    }

    public ProxyRuntime(String bindHost, String label, LogSink log) {
        this.bindHost = bindHost;
        this.label = label;
        this.log = log == null ? DEFAULT_SINK : log;
    }

    /** 应用侧单例（CatVodEngine 用它接线）。 */
    public static ProxyRuntime get() {
        ProxyRuntime local = instance;
        if (local == null) {
            synchronized (ProxyRuntime.class) {
                local = instance;
                if (local == null) {
                    local = new ProxyRuntime();
                    instance = local;
                }
            }
        }
        return local;
    }

    public State state() {
        return state;
    }

    public int port() {
        return port;
    }

    /** 是否用了动态回退端口（9978 被占用）。 */
    public boolean usedFallbackPort() {
        return fallbackPort;
    }

    public String failureReason() {
        return failureReason;
    }

    public int startCount() {
        return startCount;
    }

    public int stopCount() {
        return stopCount;
    }

    public long lastStartAtMs() {
        return lastStartAtMs;
    }

    public long lastStopAtMs() {
        return lastStopAtMs;
    }

    public String bindAddress() {
        return bindHost;
    }

    // ---------------------------------------------------------------- 资源计数

    String headerTicket(String target, java.util.Map<String, String> headers) {
        // 与 stop()/start() 的 clear 串行：停止过程中绝不能再注册出存活票据。
        synchronized (lock) {
            if (!isReady()) throw new ProxyUnavailableException("proxy not ready");
            return headerTickets.register(target, headers);
        }
    }

    java.util.Map<String, String> resolveHeaderTicket(String ticket, String target) {
        return headerTickets.resolve(ticket, target);
    }

    int headerTicketCount() {
        return headerTickets.size();
    }

    void connectionStarted() {
        activeConnections.incrementAndGet();
    }

    void connectionFinished() {
        activeConnections.updateAndGet(v -> v > 0 ? v - 1 : 0);
    }

    void streamStarted() {
        activeStreams.incrementAndGet();
        totalStreams.incrementAndGet();
    }

    void streamFinished() {
        activeStreams.updateAndGet(v -> v > 0 ? v - 1 : 0);
    }

    void watchdogStarted() {
        activeWatchdogs.incrementAndGet();
    }

    void watchdogFinished() {
        activeWatchdogs.updateAndGet(v -> v > 0 ? v - 1 : 0);
    }

    public int activeConnections() {
        return activeConnections.get();
    }

    public int activeStreams() {
        return activeStreams.get();
    }

    public int activeWatchdogs() {
        return activeWatchdogs.get();
    }

    public long totalStreams() {
        return totalStreams.get();
    }

    /** 一条可核对的资源摘要：连接/流/看门狗都应回到 0。 */
    public String resourceSummary() {
        return "active_conn=" + activeConnections.get()
                + " active_stream=" + activeStreams.get()
                + " active_watchdog=" + activeWatchdogs.get()
                + " total_stream=" + totalStreams.get();
    }

    /** 已注册能力（direct/hls_proxy/segment_proxy）。 */
    public Set<String> capabilities() {
        return ProxyDispatch.REGISTERED;
    }

    public boolean isReady() {
        ProxyServer current = server;
        return state == State.READY && port > 0 && current != null && current.isAccepting();
    }

    /** READY 且端口有效才返回地址；其它状态一律 null。 */
    public String baseUrl() {
        return isReady() ? "http://" + bindHost + ":" + port : null;
    }

    /** 幂等启动：READY/BINDING 直接返回，不重复建服务。 */
    public boolean start() {
        return start(PREFERRED_PORT);
    }

    public boolean start(int preferredPort) {
        synchronized (lock) {
            if (state == State.READY && isReady()) {
                log.log("PROXY reuse label=" + label + " state=READY port=" + port);
                return true;
            }
            if (state == State.BINDING) return false;
            state = State.BINDING;
            headerTickets.clear();
            failureReason = "";
            startCount++;
            lastStartAtMs = System.currentTimeMillis();
            ProxyServer candidate = new ProxyServer(bindHost, log, this);
            try {
                int bound;
                try {
                    bound = candidate.start(preferredPort);
                } catch (java.io.IOException bindError) {
                    if (preferredPort <= 0) throw bindError;
                    // 首选端口被占用：退回系统分配端口，绝不假定 9978 一定可用
                    log.log("PROXY bind fallback label=" + label
                            + " preferred=" + preferredPort
                            + " reason=" + bindError.getClass().getSimpleName());
                    bound = candidate.start(0);
                    fallbackPort = true;
                }
                fallbackPort = fallbackPort || (preferredPort > 0 && bound != preferredPort);
                server = candidate;
                port = bound;
                state = candidate.isAccepting() ? State.READY : State.FAILED;
                if (state == State.FAILED) {
                    failureReason = "accept loop not running";
                    releaseLocked();
                    return false;
                }
                log.log("PROXY ready label=" + label
                        + " port=" + bound
                        + " preferred=" + preferredPort
                        + (fallbackPort ? " fallback=1" : " fallback=0")
                        + " bind=" + bindHost
                        + " caps=" + REGISTERED_NAMES);
                return true;
            } catch (Exception e) {
                state = State.FAILED;
                failureReason = e.getClass().getSimpleName()
                        + (e.getMessage() == null ? "" : ": " + e.getMessage());
                port = -1;
                candidate.stop();
                server = null;
                log.log("PROXY failed label=" + label
                        + " preferred=" + preferredPort
                        + " reason=" + failureReason);
                return false;
            }
        }
    }

    /** 停止服务：释放 socket 与线程；重复调用幂等。 */
    public void stop() {
        synchronized (lock) {
            if (state == State.STOPPED || state == State.UNINIT) {
                state = State.STOPPED;
                headerTickets.clear();
                return;
            }
            releaseLocked();
            stopCount++;
            lastStopAtMs = System.currentTimeMillis();
            log.log("PROXY stopped label=" + label + " port=" + port);
        }
    }

    private void releaseLocked() {
        ProxyServer current = server;
        server = null;
        int previousPort = port;
        port = -1;
        fallbackPort = false;
        headerTickets.clear();
        if (current != null) current.stop();
        // stop() 期间可能在途请求收尾时又注册票据；停止完成后绝不能留下存活票据
        headerTickets.clear();
        state = State.STOPPED;
        if (previousPort > 0) log.log("PROXY release label=" + label + " port=" + previousPort);
    }

    /**
     * 生成代理 URL：只有 READY + 能力已注册才允许。
     *
     * @param capability {@code direct} / {@code hls_proxy} / {@code segment_proxy}
     * @param target     目标 URL；{@code direct} 原样返回
     */
    public String urlFor(String capability, String target) {
        if (capability == null) throw new ProxyUnavailableException("proxy capability is null");
        String cap = capability.trim().toLowerCase(Locale.ROOT);
        if (!ProxyDispatch.REGISTERED.contains(cap)) {
            throw new ProxyUnavailableException("proxy capability not registered: " + cap);
        }
        if (ProxyDispatch.CAP_DIRECT.equals(cap)) return target;
        if (!isReady()) {
            throw new ProxyUnavailableException("proxy not ready (state=" + state + ")");
        }
        return "http://" + bindHost + ":" + port + "/proxy?do=" + doOf(cap)
                + "&url=" + ProxyUrls.encode(target);
    }

    private static String doOf(String capability) {
        if (ProxyDispatch.CAP_HLS.equals(capability)) return "m3u8";
        if (ProxyDispatch.CAP_SEGMENT.equals(capability)) return "segment";
        return capability;
    }

    private static final String REGISTERED_NAMES;

    static {
        Set<String> sorted = new LinkedHashSet<>(ProxyDispatch.REGISTERED);
        REGISTERED_NAMES = String.join(",", Collections.unmodifiableSet(sorted));
    }
}
