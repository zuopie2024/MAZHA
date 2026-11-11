package com.m3catvod.proxy;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Batch A 的 JVM 自检（不依赖 Android，可直接 javac/java 跑）。
 *
 * <p>覆盖任务书第十节的 13 项：正常启动 / 端口冲突回退 / 启动失败无 URL / 幂等 /
 * 停止后无 URL / 重启 / 未知 do 400 / m3u8 已实现（无 url → 400）/ segment 501 / jar+drive 未注册 /
 * 只绑回环 / 头大小限制 / MP4 直连不受影响 / 不干扰外部端口。
 */
public final class ProxyRuntimeSelfTest {

    private static int passed;
    private static int failed;

    public static void main(String[] args) throws Exception {
        startListensOnPreferredPort();
        fallsBackWhenPreferredBusy();
        startFailureProducesNoUrl();
        startIsIdempotent();
        stopClearsUrl();
        restartAfterStop();
        unknownDoReturns400();
        unimplementedDoReturns501();
        unregisteredCapabilitiesRejected();
        bindsLoopbackOnly();
        headerTooLargeReturns431();
        directMp4Unaffected();
        foreignPortsUntouched();
        securityRules();

        System.out.println("----");
        System.out.println(failed == 0
                ? "all " + passed + " assertions passed"
                : failed + " assertion(s) failed, " + passed + " passed");
        if (failed != 0) System.exit(1);
    }

    // ---------------------------------------------------------------- 1
    private static void startListensOnPreferredPort() throws Exception {
        int port = freePort();
        ProxyRuntime runtime = new ProxyRuntime();
        check("start ready", runtime.start(port));
        eq("state READY", ProxyRuntime.State.READY, runtime.state());
        eq("port equals preferred", port, runtime.port());
        check("ready flag", runtime.isReady());
        eq("baseUrl", "http://127.0.0.1:" + port, runtime.baseUrl());
        check("caps has direct", runtime.capabilities().contains(ProxyDispatch.CAP_DIRECT));
        check("caps has hls", runtime.capabilities().contains(ProxyDispatch.CAP_HLS));
        check("caps has segment", runtime.capabilities().contains(ProxyDispatch.CAP_SEGMENT));
        check("no fallback", !runtime.usedFallbackPort());
        Response ck = get(port, "/proxy?do=ck");
        eq("ck status", 200, ck.status);
        eq("ck body", "ok", ck.body);
        runtime.stop();
    }

    // ---------------------------------------------------------------- 2
    private static void fallsBackWhenPreferredBusy() throws Exception {
        ServerSocket blocker = new ServerSocket();
        blocker.setReuseAddress(true);
        blocker.bind(new InetSocketAddress("127.0.0.1", 0), 4);
        int busy = blocker.getLocalPort();
        ProxyRuntime runtime = new ProxyRuntime();
        try {
            check("start with busy port", runtime.start(busy));
            check("dynamic port differs", runtime.port() > 0 && runtime.port() != busy);
            check("fallback flag", runtime.usedFallbackPort());
            eq("state READY", ProxyRuntime.State.READY, runtime.state());
            if (runtime.port() > 0) {
                eq("dynamic port reachable", 200, get(runtime.port(), "/proxy?do=ck").status);
            }
        } finally {
            runtime.stop();
            blocker.close();
        }
    }

    // ---------------------------------------------------------------- 3
    private static void startFailureProducesNoUrl() {
        ProxyRuntime runtime = new ProxyRuntime("192.0.2.1"); // TEST-NET-1，本机不可绑定
        check("start failed", !runtime.start(19979));
        eq("state FAILED", ProxyRuntime.State.FAILED, runtime.state());
        eq("port -1", -1, runtime.port());
        check("baseUrl null", runtime.baseUrl() == null);
        check("reason recorded", !runtime.failureReason().isEmpty());
        check("urlFor throws", throwsUnavailable(runtime, ProxyDispatch.CAP_HLS));
        check("still unready after retry", runtime.baseUrl() == null);
        runtime.stop();
    }

    // ---------------------------------------------------------------- 4
    private static void startIsIdempotent() throws Exception {
        int port = freePort();
        ProxyRuntime runtime = new ProxyRuntime();
        check("first start", runtime.start(port));
        check("second start", runtime.start(port));
        check("third start", runtime.start(port));
        eq("startCount 1", 1, runtime.startCount());
        eq("port stable", port, runtime.port());
        eq("still reachable", 200, get(port, "/proxy?do=ck").status);
        runtime.stop();
    }

    // ---------------------------------------------------------------- 5
    private static void stopClearsUrl() throws Exception {
        int port = freePort();
        ProxyRuntime runtime = new ProxyRuntime();
        runtime.start(port);
        runtime.stop();
        eq("state STOPPED", ProxyRuntime.State.STOPPED, runtime.state());
        eq("port -1", -1, runtime.port());
        check("baseUrl null after stop", runtime.baseUrl() == null);
        check("urlFor throws after stop", throwsUnavailable(runtime, ProxyDispatch.CAP_SEGMENT));
        check("socket released", !canConnect(port));
        runtime.stop(); // 幂等
        eq("stopCount 1", 1, runtime.stopCount());
    }

    // ---------------------------------------------------------------- 6
    private static void restartAfterStop() throws Exception {
        int port = freePort();
        ProxyRuntime runtime = new ProxyRuntime();
        runtime.start(port);
        runtime.stop();
        check("restart ready", runtime.start(port));
        eq("restart state", ProxyRuntime.State.READY, runtime.state());
        eq("restart port", port, runtime.port());
        eq("startCount 2", 2, runtime.startCount());
        eq("restart reachable", 200, get(port, "/proxy?do=ck").status);
        runtime.stop();
    }

    // ---------------------------------------------------------------- 7
    private static void unknownDoReturns400() throws Exception {
        int port = freePort();
        ProxyRuntime runtime = new ProxyRuntime();
        runtime.start(port);
        Response response = get(port, "/proxy?do=whatever");
        eq("unknown do status", 400, response.status);
        check("unknown do body", response.body.contains("unknown do"));
        Response missing = get(port, "/proxy");
        eq("missing do status", 400, missing.status);
        eq("dispatch null", 400, ProxyDispatch.handle(null).status);
        runtime.stop();
    }

    // ---------------------------------------------------------------- 8
    private static void unimplementedDoReturns501() throws Exception {
        int port = freePort();
        ProxyRuntime runtime = new ProxyRuntime();
        runtime.start(port);
        // Batch B1：do=m3u8 已实现；缺 url 时必须是明确的 400，而不是 501
        Response hls = get(port, "/proxy?do=m3u8");
        eq("m3u8 missing url status", 400, hls.status);
        check("m3u8 missing url body", hls.body.contains("missing url"));
        Response hlsBlocked = get(port, "/proxy?do=m3u8&url=http%3A%2F%2F169.254.169.254%2Flatest");
        eq("m3u8 blocked metadata status", 403, hlsBlocked.status);
        Response segment = get(port, "/proxy?do=segment&url=http%3A%2F%2F169.254.169.254%2Flatest");
        eq("segment blocked metadata status", 403, segment.status);
        check("segment explicit", segment.body.contains("blocked"));
        check("never closes connection", hls.status != 0 && segment.status != 0);
        runtime.stop();
    }

    // ---------------------------------------------------------------- 9
    private static void unregisteredCapabilitiesRejected() throws Exception {
        ProxyRuntime runtime = new ProxyRuntime();
        check("jar not registered", !runtime.capabilities().contains(ProxyDispatch.CAP_JAR));
        check("drive not registered", !runtime.capabilities().contains(ProxyDispatch.CAP_DRIVE));
        check("danmu not registered", !runtime.capabilities().contains(ProxyDispatch.CAP_DANMU));
        check("jar urlFor throws", throwsUnavailable(runtime, ProxyDispatch.CAP_JAR));
        int port = freePort();
        runtime.start(port);
        eq("do=jar status", 501, get(port, "/proxy?do=jar&siteKey=x").status);
        eq("do=drive status", 501, get(port, "/proxy?do=drive&url=x").status);
        eq("do=danmu status", 501, get(port, "/proxy?do=danmu&url=x").status);
        eq("jar not implemented flag", false, ProxyDispatch.capabilityImplemented("jar"));
        eq("m3u8 registered and implemented", true,
                ProxyDispatch.capabilityRegistered("m3u8") && ProxyDispatch.capabilityImplemented("m3u8"));
        runtime.stop();
    }

    // ---------------------------------------------------------------- 10
    private static void bindsLoopbackOnly() throws Exception {
        ProxyRuntime runtime = new ProxyRuntime();
        eq("bind address", "127.0.0.1", runtime.bindAddress());
        check("loopback literal", InetAddress.getByName(runtime.bindAddress()).isLoopbackAddress());
        int port = freePort();
        runtime.start(port);
        check("ready on loopback", runtime.baseUrl().startsWith("http://127.0.0.1:"));
        check("no wildcard", !runtime.baseUrl().contains("0.0.0.0"));
        runtime.stop();
    }

    // ---------------------------------------------------------------- 11
    private static void headerTooLargeReturns431() throws Exception {
        int port = freePort();
        ProxyRuntime runtime = new ProxyRuntime();
        runtime.start(port);
        StringBuilder huge = new StringBuilder("GET /proxy?do=ck HTTP/1.1\r\nHost: localhost\r\n");
        for (int i = 0; i < 60; i++) huge.append("X-Pad-").append(i).append(": ").append("a".repeat(90)).append("\r\n");
        huge.append("\r\n");
        Response response = raw(port, huge.toString());
        eq("oversized header status", 431, response.status);
        runtime.stop();
    }

    // ---------------------------------------------------------------- 12
    private static void directMp4Unaffected() throws Exception {
        ProxyRuntime runtime = new ProxyRuntime();
        String mp4 = "https://groupvideo.photo.qq.com/abc/def.mp4?token=xyz";
        eq("direct passthrough", mp4, runtime.urlFor(ProxyDispatch.CAP_DIRECT, mp4));
        int port = freePort();
        runtime.start(port);
        String target = "https://vip.ffzy-plays.com/20261003/x/index.m3u8";
        String proxied = runtime.urlFor(ProxyDispatch.CAP_HLS, target);
        check("proxied uses real port", proxied.startsWith("http://127.0.0.1:" + port + "/proxy?do=m3u8&url="));
        check("proxied has no -1", !proxied.contains(":-1"));
        check("target encoded", proxied.contains("%3A%2F%2F"));
        check("direct still passthrough", mp4.equals(runtime.urlFor(ProxyDispatch.CAP_DIRECT, mp4)));
        runtime.stop();
    }

    // ---------------------------------------------------------------- 13
    private static void foreignPortsUntouched() throws Exception {
        // 模拟 guard 的独立服务：本运行时不得复用、不得改写、不得关闭它
        ServerSocket fakeGuard = new ServerSocket();
        fakeGuard.setReuseAddress(true);
        fakeGuard.bind(new InetSocketAddress("127.0.0.1", 0), 4);
        int guardPort = fakeGuard.getLocalPort();
        Thread guardThread = new Thread(() -> {
            while (!fakeGuard.isClosed()) {
                try (Socket socket = fakeGuard.accept()) {
                    OutputStream out = socket.getOutputStream();
                    out.write("HTTP/1.1 200 OK\r\nContent-Length: 5\r\nConnection: close\r\n\r\nguard"
                            .getBytes(StandardCharsets.UTF_8));
                    out.flush();
                } catch (IOException ignored) {
                    return;
                }
            }
        }, "fake-guard");
        guardThread.setDaemon(true);
        guardThread.start();

        int port = freePort();
        ProxyRuntime runtime = new ProxyRuntime();
        runtime.start(port);
        eq("guard alive after app proxy start", 200, get(guardPort, "/proxy?do=ck").status);
        eq("app proxy own port", port, runtime.port());
        check("no 6678 in baseUrl", !runtime.baseUrl().contains("6678"));
        runtime.stop();
        eq("guard alive after app proxy stop", 200, get(guardPort, "/proxy?do=ck").status);
        fakeGuard.close();
    }

    // ---------------------------------------------------------------- 安全入口
    private static void securityRules() {
        eq("https ok", null, ProxySecurity.validateUpstream("https://v14.wsyzym3u8.com/a.m3u8"));
        eq("http ok", null, ProxySecurity.validateUpstream("http://example.com/a.ts"));
        check("loopback blocked", ProxySecurity.validateUpstream("http://127.0.0.1/a") != null);
        check("localhost blocked", ProxySecurity.validateUpstream("http://localhost/a") != null);
        check("private 10 blocked", ProxySecurity.validateUpstream("http://10.1.2.3/a") != null);
        check("private 172.16 blocked", ProxySecurity.validateUpstream("http://172.20.1.1/a") != null);
        check("private 192.168 blocked", ProxySecurity.validateUpstream("http://192.168.1.1/a") != null);
        check("metadata blocked", ProxySecurity.validateUpstream("http://169.254.169.254/latest") != null);
        check("file scheme blocked", ProxySecurity.validateUpstream("file:///etc/passwd") != null);
        check("empty blocked", ProxySecurity.validateUpstream("") != null);
        check("header whitelist ua", ProxySecurity.headerAllowed("User-Agent"));
        check("header whitelist cookie", ProxySecurity.headerAllowed("cookie"));
        check("header reject x-forwarded", !ProxySecurity.headerAllowed("X-Forwarded-For"));
        Map<String, String> params = new LinkedHashMap<>();
        params.put("do", "m3u8");
        params.put("url", "https://example.com/secret?token=abc");
        String described = ProxySecurity.describeForLog(params);
        check("log hides token", !described.contains("token") && !described.contains("secret"));
        check("log keeps do", described.contains("do=m3u8"));
        eq("header cap", 4096, ProxySecurity.MAX_HEADER_BYTES);
    }

    // ---------------------------------------------------------------- helpers
    private static boolean throwsUnavailable(ProxyRuntime runtime, String capability) {
        try {
            runtime.urlFor(capability, "https://example.com/a");
            return false;
        } catch (ProxyUnavailableException e) {
            return true;
        }
    }

    private static int freePort() throws IOException {
        try (ServerSocket socket = new ServerSocket()) {
            socket.setReuseAddress(true);
            socket.bind(new InetSocketAddress("127.0.0.1", 0), 1);
            return socket.getLocalPort();
        }
    }

    private static boolean canConnect(int port) {
        try (Socket socket = new Socket()) {
            socket.connect(new InetSocketAddress("127.0.0.1", port), 300);
            return true;
        } catch (IOException e) {
            return false;
        }
    }

    private static final class Response {
        int status;
        String body = "";
    }

    private static Response get(int port, String path) throws IOException {
        return raw(port, "GET " + path + " HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n");
    }

    private static Response raw(int port, String request) throws IOException {
        Response response = new Response();
        try (Socket socket = new Socket()) {
            socket.connect(new InetSocketAddress("127.0.0.1", port), 1500);
            socket.setSoTimeout(3000);
            OutputStream out = socket.getOutputStream();
            out.write(request.getBytes(StandardCharsets.UTF_8));
            out.flush();
            InputStream in = socket.getInputStream();
            ByteArrayOutputStream buffer = new ByteArrayOutputStream();
            byte[] chunk = new byte[512];
            int read;
            while ((read = in.read(chunk)) > 0) buffer.write(chunk, 0, read);
            String text = buffer.toString("UTF-8");
            int space = text.indexOf(' ');
            if (space > 0) {
                int end = text.indexOf(' ', space + 1);
                response.status = Integer.parseInt(text.substring(space + 1, end).trim());
            }
            int bodyStart = text.indexOf("\r\n\r\n");
            if (bodyStart >= 0) response.body = text.substring(bodyStart + 4);
        }
        return response;
    }

    private static void check(String name, boolean condition) {
        if (condition) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL " + name);
        }
    }

    private static void eq(String name, Object expected, Object actual) {
        boolean ok = expected == null ? actual == null : expected.equals(actual);
        if (!ok) System.out.println("FAIL " + name + " expected=" + expected + " actual=" + actual);
        check(name, ok);
    }
}
