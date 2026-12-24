package com.m3catvod.proxy;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;

/**
 * P12 Stage 1 回归：代理票据化（URL 不再携带凭据）、总预算截止点、取消与连接生命周期。
 *
 * <p>全部用例走真实本地 loopback socket 与真实 HTTP 请求；不使用 mock transport。
 *
 * <pre>
 * javac -encoding UTF-8 -d out com/m3catvod/proxy/*.java com/m3catvod/proxy/ProxyCredentialBudgetSelfTest.java
 * java -cp out com.m3catvod.proxy.ProxyCredentialBudgetSelfTest
 * </pre>
 */
public final class ProxyCredentialBudgetSelfTest {

    private static final AtomicLong passed = new AtomicLong();
    private static final AtomicLong failed = new AtomicLong();
    private static final List<String> failures = Collections.synchronizedList(new ArrayList<>());

    private static final String SECRET_COOKIE = "sid=SUPERSECRETCOOKIE0123456789";
    private static final String SECRET_AUTH = "Bearer SUPERSECRETTOKEN0123456789";
    private static final String SECRET_LEGACY = "legacy=SECRETLEGACY9876543210";

    public static void main(String[] args) throws Exception {
        HlsProxy.setAllowLoopbackForTest(true);
        MediaStreamProxy.setAllowLoopbackForTest(true);
        DashProxy.setAllowLoopbackForTest(true);

        List<String> logs = Collections.synchronizedList(new ArrayList<>());
        ProxyRuntime runtime = new ProxyRuntime("127.0.0.1", "p12-stage1-selftest", line -> {
            if (line != null) logs.add(line);
        });
        TestUpstream upstream = new TestUpstream();
        try {
            if (!runtime.start(0)) throw new IllegalStateException("runtime start failed");
            credentialTicketFlow(runtime, upstream, logs);
            legacyCompatibility(runtime, upstream);
            invalidAndHostMismatch(runtime, upstream);
            budgetRules(upstream);
            cancellationRules(runtime, upstream);
            lifecycleAndRestart(runtime, upstream);
            queuedTasksReleasedOnStop(runtime, upstream);
            logLeakCheck(logs);
        } finally {
            runtime.stop();
            upstream.close();
        }

        System.out.println("checks=" + (passed.get() + failed.get())
                + " passed=" + passed.get() + " failed=" + failed.get());
        if (!failures.isEmpty()) {
            for (String f : failures) System.out.println("FAIL " + f);
            System.exit(1);
        }
        System.out.println("RESULT: PASS");
    }

    // ---------------------------------------------------------------- P12-1 credentials

    private static void credentialTicketFlow(ProxyRuntime runtime, TestUpstream upstream, List<String> logs)
            throws Exception {
        Map<String, String> headers = new LinkedHashMap<>();
        headers.put("User-Agent", "M3SecretUA/9.9");
        // 同 Host 的 Referer：凭据必须随票据送达同 Host 上游（跨 Host 剥离由既有测试覆盖）
        headers.put("Referer", upstream.base() + "/watch");
        headers.put("Cookie", SECRET_COOKIE);
        headers.put("Authorization", SECRET_AUTH);

        String manifestTarget = upstream.base() + "/manifest.m3u8";
        int manifestBefore = upstream.count("/manifest.m3u8");
        int segmentBefore = upstream.count("/seg.ts");

        String proxied = ProxyUrls.manifestUrl(runtime, manifestTarget, headers);
        URI uri = URI.create(proxied);
        Map<String, String> query = queryOf(uri);
        check("url: hc ticket emitted", query.containsKey("hc") && !query.get("hc").isEmpty());
        check("url: legacy h param absent", !query.containsKey("h"));
        check("url: legacy headers param absent", !query.containsKey("headers"));
        check("url: raw cookie absent", !proxied.contains("SUPERSECRETCOOKIE")
                && !proxied.contains("sid%3D") && !proxied.contains("sid="));
        check("url: raw bearer absent", !proxied.contains("SUPERSECRETTOKEN")
                && !proxied.toLowerCase(Locale.ROOT).contains("bearer"));
        check("url: base64 header block absent", !proxied.contains(Base64.getEncoder().encodeToString(
                ProxyUrls.encodeHeaders(headers).getBytes(StandardCharsets.UTF_8))));

        HttpReply first = httpGet(proxied);
        eq("manifest: proxy status", 200, first.status);
        check("manifest: rewritten playlist has body", first.body.contains("seg.ts"));
        check("manifest: rewritten uri has ticket", first.body.contains("hc="));
        check("manifest: rewritten uri has no raw credential",
                !first.body.contains("SUPERSECRET") && !first.body.contains("&h="));

        Map<String, String> seen = upstream.lastHeaders("/manifest.m3u8");
        eq("upstream: manifest count", manifestBefore + 1, upstream.count("/manifest.m3u8"));
        eq("upstream: cookie delivered", SECRET_COOKIE, seen.get("cookie"));
        eq("upstream: authorization delivered", SECRET_AUTH, seen.get("authorization"));
        eq("upstream: user-agent delivered", "M3SecretUA/9.9", seen.get("user-agent"));
        eq("upstream: referer delivered", upstream.base() + "/watch", seen.get("referer"));

        String segmentUrl = firstNonCommentLine(first.body);
        check("manifest: segment is local proxy", segmentUrl.startsWith("http://127.0.0.1:" + runtime.port() + "/proxy?"));
        HttpReply segment = httpGet(segmentUrl);
        eq("segment: proxy status", 200, segment.status);
        eq("segment: body intact", TestUpstream.SEGMENT_BODY, segment.body);
        eq("upstream: segment count", segmentBefore + 1, upstream.count("/seg.ts"));
        Map<String, String> segSeen = upstream.lastHeaders("/seg.ts");
        eq("upstream: segment cookie delivered", SECRET_COOKIE, segSeen.get("cookie"));
        eq("upstream: segment authorization delivered", SECRET_AUTH, segSeen.get("authorization"));

        String mediaUrl = ProxyUrls.mediaUrl(runtime, upstream.base() + "/media.mp4", headers);
        Map<String, String> mediaQuery = queryOf(URI.create(mediaUrl));
        check("media: hc ticket emitted", mediaQuery.containsKey("hc"));
        check("media: legacy h absent", !mediaQuery.containsKey("h"));
        check("media: no raw cookie in url", !mediaUrl.contains("SUPERSECRETCOOKIE"));
        HttpReply media = httpGet(mediaUrl);
        eq("media: proxy status", 200, media.status);
        eq("media: body intact", TestUpstream.MEDIA_BODY, media.body);
        Map<String, String> mediaSeen = upstream.lastHeaders("/media.mp4");
        eq("upstream: media cookie delivered", SECRET_COOKIE, mediaSeen.get("cookie"));
        eq("upstream: media authorization delivered", SECRET_AUTH, mediaSeen.get("authorization"));

        check("logs: collected", !logs.isEmpty());
    }

    private static void legacyCompatibility(ProxyRuntime runtime, TestUpstream upstream) throws Exception {
        String block = "User-Agent: LegacyUA/1.0\nCookie: " + SECRET_LEGACY
                + "\nAuthorization: Basic bGVnYWN5OnNlY3JldA==\nReferer: " + upstream.base() + "/watch";
        String b64 = Base64.getEncoder().encodeToString(block.getBytes(StandardCharsets.UTF_8));
        String target = upstream.base() + "/manifest.m3u8";
        int before = upstream.count("/manifest.m3u8");
        String legacy = "http://127.0.0.1:" + runtime.port() + "/proxy?do=m3u8&url="
                + ProxyUrls.encode(target) + "&h=" + ProxyUrls.encode(b64);
        HttpReply reply = httpGet(legacy);
        eq("legacy h: accepted for compatibility", 200, reply.status);
        eq("legacy h: real upstream request", before + 1, upstream.count("/manifest.m3u8"));
        Map<String, String> seen = upstream.lastHeaders("/manifest.m3u8");
        eq("legacy h: cookie restored", SECRET_LEGACY, seen.get("cookie"));
        check("legacy h: auth restored", "Basic bGVnYWN5OnNlY3JldA==".equals(seen.get("authorization")));
    }

    private static void invalidAndHostMismatch(ProxyRuntime runtime, TestUpstream upstream) throws Exception {
        String target = upstream.base() + "/manifest.m3u8";
        int before = upstream.count("/manifest.m3u8");

        String unknown = "http://127.0.0.1:" + runtime.port() + "/proxy?do=m3u8&url="
                + ProxyUrls.encode(target) + "&hc=this-ticket-does-not-exist";
        eq("ticket: unknown rejected", 403, httpGet(unknown).status);
        eq("ticket: unknown makes no upstream request", before, upstream.count("/manifest.m3u8"));

        String empty = "http://127.0.0.1:" + runtime.port() + "/proxy?do=m3u8&url="
                + ProxyUrls.encode(target) + "&hc=";
        eq("ticket: empty rejected", 403, httpGet(empty).status);
        eq("ticket: empty makes no upstream request", before, upstream.count("/manifest.m3u8"));

        Map<String, String> headers = new LinkedHashMap<>();
        headers.put("User-Agent", "BoundUA/1.0");
        headers.put("Cookie", SECRET_COOKIE);
        String localhostTarget = "http://localhost:" + upstream.port() + "/manifest.m3u8";
        String localhostUrl = ProxyUrls.manifestUrl(runtime, localhostTarget, headers);
        String ticket = queryOf(URI.create(localhostUrl)).get("hc");
        check("ticket: host-bound ticket generated", ticket != null && !ticket.isEmpty());

        String mismatch = "http://127.0.0.1:" + runtime.port() + "/proxy?do=m3u8&url="
                + ProxyUrls.encode(target) + "&hc=" + ProxyUrls.encode(ticket);
        eq("ticket: other host rejected", 403, httpGet(mismatch).status);
        eq("ticket: host mismatch makes no upstream request", before, upstream.count("/manifest.m3u8"));
    }

    // ---------------------------------------------------------------- P12-2 budget/cancel

    private static void budgetRules(TestUpstream upstream) throws Exception {
        // 慢响应头：总预算必须早于 headerTimeout（5s）结束
        UpstreamTransport.Options head = loopbackOptions(350);
        head.headerTimeoutMs = 5000;
        head.readIdleTimeoutMs = 5000;
        String[] headErr = new String[1];
        long t0 = System.nanoTime();
        try (UpstreamTransport.Response resp = UpstreamTransport.open(upstream.base() + "/slowheaders", null, head)) {
            readAll(resp.body);
        } catch (Exception e) {
            headErr[0] = e.toString();
        }
        long headMs = elapsedMs(t0);
        check("budget: slow headers fail", headErr[0] != null && headErr[0].contains("budget"));
        check("budget: slow headers timing (" + headMs + "ms)", headMs >= 200 && headMs < 1500);

        // 慢响应体：头部立即返回，正文读取仍受同一截止点约束
        UpstreamTransport.Options body = loopbackOptions(350);
        body.headerTimeoutMs = 5000;
        body.readIdleTimeoutMs = 5000;
        String[] bodyErr = new String[1];
        long t1 = System.nanoTime();
        try (UpstreamTransport.Response resp = UpstreamTransport.open(upstream.base() + "/slowbody", null, body)) {
            eq("budget: slow body status", 200, resp.status);
            readAll(resp.body);
        } catch (Exception e) {
            bodyErr[0] = e.toString();
        }
        long bodyMs = elapsedMs(t1);
        check("budget: slow body fail", bodyErr[0] != null && bodyErr[0].contains("budget"));
        check("budget: slow body timing (" + bodyMs + "ms)", bodyMs >= 200 && bodyMs < 1500);

        // 持续有数据也不能重置总预算（idle 5s，总预算 450ms，chunk 每 120ms 到达）
        UpstreamTransport.Options drip = loopbackOptions(450);
        drip.headerTimeoutMs = 5000;
        drip.readIdleTimeoutMs = 5000;
        String[] dripErr = new String[1];
        long t2 = System.nanoTime();
        try (UpstreamTransport.Response resp = UpstreamTransport.open(upstream.base() + "/drip", null, drip)) {
            readAll(resp.body);
        } catch (Exception e) {
            dripErr[0] = e.toString();
        }
        long dripMs = elapsedMs(t2);
        check("budget: drip fail", dripErr[0] != null && dripErr[0].contains("budget"));
        check("budget: drip timing (" + dripMs + "ms)", dripMs >= 300 && dripMs < 1500);

        // 重定向跨跳共享同一个截止点：首跳 302 后第二跳慢响应头仍须按总预算失败
        UpstreamTransport.Options redirect = loopbackOptions(450);
        redirect.headerTimeoutMs = 5000;
        redirect.readIdleTimeoutMs = 5000;
        String[] redirectErr = new String[1];
        long t3 = System.nanoTime();
        try (UpstreamTransport.Response resp = UpstreamTransport.open(
                upstream.base() + "/redirect-slow", null, redirect)) {
            readAll(resp.body);
        } catch (Exception e) {
            redirectErr[0] = e.toString();
        }
        long redirectMs = elapsedMs(t3);
        check("budget: redirect+slow headers fail", redirectErr[0] != null
                && redirectErr[0].contains("budget"));
        check("budget: redirect+slow headers timing (" + redirectMs + "ms)",
                redirectMs >= 300 && redirectMs < 1500);

        // 无总预算时行为不变：正常响应照常读完
        UpstreamTransport.Options plain = loopbackOptions(0);
        try (UpstreamTransport.Response resp = UpstreamTransport.open(upstream.base() + "/manifest.m3u8", null, plain)) {
            eq("budget: zero budget status", 200, resp.status);
            check("budget: zero budget body", readAll(resp.body).startsWith("#EXTM3U"));
        }
    }

    private static void cancellationRules(ProxyRuntime runtime, TestUpstream upstream) throws Exception {
        // 慢响应头取消：阻塞在 readLine，AtomicBoolean 置位后应在一个轮询片内结束
        UpstreamTransport.Options head = loopbackOptions(0);
        head.headerTimeoutMs = 5000;
        head.readIdleTimeoutMs = 5000;
        AtomicReference<String> headErr = new AtomicReference<>();
        CountDownLatch headDone = new CountDownLatch(1);
        Thread headThread = new Thread(() -> {
            try (UpstreamTransport.Response resp = UpstreamTransport.open(upstream.base() + "/slowheaders", null, head)) {
                readAll(resp.body);
                headErr.set("no-error");
            } catch (Exception e) {
                headErr.set(e.toString());
            } finally {
                headDone.countDown();
            }
        }, "p12-cancel-head");
        headThread.start();
        Thread.sleep(300);
        head.cancelled.set(true);
        check("cancel: slow headers return promptly", headDone.await(2, TimeUnit.SECONDS));
        check("cancel: slow headers surfaced", headErr.get() != null
                && headErr.get().toLowerCase(Locale.ROOT).contains("cancel"));

        // 慢响应体取消
        UpstreamTransport.Options body = loopbackOptions(0);
        body.headerTimeoutMs = 5000;
        body.readIdleTimeoutMs = 5000;
        UpstreamTransport.Response response = UpstreamTransport.open(upstream.base() + "/slowbody", null, body);
        AtomicReference<String> bodyErr = new AtomicReference<>();
        CountDownLatch bodyDone = new CountDownLatch(1);
        Thread bodyThread = new Thread(() -> {
            try {
                readAll(response.body);
                bodyErr.set("no-error");
            } catch (Exception e) {
                bodyErr.set(e.toString());
            } finally {
                bodyDone.countDown();
            }
        }, "p12-cancel-body");
        bodyThread.start();
        Thread.sleep(300);
        body.cancelled.set(true);
        check("cancel: slow body return promptly", bodyDone.await(2, TimeUnit.SECONDS));
        check("cancel: slow body surfaced", bodyErr.get() != null
                && bodyErr.get().toLowerCase(Locale.ROOT).contains("cancel"));
        response.close();

        // HlsProxy 真实上游请求上的取消（独立于 ProxyServer 的 token 生命周期）
        Map<String, String> params = new LinkedHashMap<>();
        params.put("do", "m3u8");
        params.put("url", ProxyUrls.encode(upstream.base() + "/slowheaders"));
        ProxyDispatch.CancelToken token = new ProxyDispatch.CancelToken();
        AtomicReference<ProxyDispatch.Result> result = new AtomicReference<>();
        AtomicReference<String> thrown = new AtomicReference<>();
        CountDownLatch hlsDone = new CountDownLatch(1);
        Thread hls = new Thread(() -> {
            try {
                result.set(HlsProxy.handle(params, token, runtime));
            } catch (Throwable t) {
                thrown.set(t.toString());
            } finally {
                hlsDone.countDown();
            }
        }, "p12-cancel-hls");
        long t0 = System.nanoTime();
        hls.start();
        Thread.sleep(300);
        token.cancel();
        check("cancel: HlsProxy returns promptly", hlsDone.await(2, TimeUnit.SECONDS));
        long hlsMs = elapsedMs(t0);
        check("cancel: HlsProxy fails closed", thrown.get() == null && result.get() != null
                && result.get().status >= 400);
        check("cancel: HlsProxy timing (" + hlsMs + "ms)", hlsMs < 1500);
    }

    // ---------------------------------------------------------------- P12-2 lifecycle

    private static void lifecycleAndRestart(ProxyRuntime runtime, TestUpstream upstream) throws Exception {
        Map<String, String> headers = new LinkedHashMap<>();
        headers.put("User-Agent", "RestartUA/1.0");
        headers.put("Cookie", SECRET_COOKIE);
        String target = upstream.base() + "/manifest.m3u8";

        String oldUrl = ProxyUrls.manifestUrl(runtime, target, headers);
        String oldTicket = queryOf(URI.create(oldUrl)).get("hc");
        check("lifecycle: ticket present before stop", oldTicket != null && !oldTicket.isEmpty());
        check("lifecycle: ticket registry non-empty", runtime.headerTicketCount() > 0);
        eq("lifecycle: old url works before stop", 200, httpGet(oldUrl).status);

        runtime.stop();
        check("lifecycle: stopped not ready", !runtime.isReady());
        eq("lifecycle: stop clears ticket registry", 0, runtime.headerTicketCount());
        check("lifecycle: stop joins accept/pool", awaitZero(runtime, 3000));
        check("lifecycle: stop closes accept", !runtime.isReady());
        boolean buildRejected = false;
        try {
            ProxyUrls.manifestUrl(runtime, target, headers);
        } catch (ProxyUnavailableException expected) {
            buildRejected = true;
        }
        check("lifecycle: build after stop fails closed", buildRejected);
        eq("lifecycle: failed build leaves no ticket", 0, runtime.headerTicketCount());

        check("lifecycle: restart binds", runtime.start(0));
        check("lifecycle: restart ready", runtime.isReady());
        eq("lifecycle: restart registry empty", 0, runtime.headerTicketCount());

        int before = upstream.count("/manifest.m3u8");
        String oldAfterRestart = "http://127.0.0.1:" + runtime.port() + "/proxy?do=m3u8&url="
                + ProxyUrls.encode(target) + "&hc=" + ProxyUrls.encode(oldTicket);
        eq("lifecycle: old ticket rejected after restart", 403, httpGet(oldAfterRestart).status);
        eq("lifecycle: rejected ticket no upstream request", before, upstream.count("/manifest.m3u8"));

        String freshUrl = ProxyUrls.manifestUrl(runtime, target, headers);
        HttpReply fresh = httpGet(freshUrl);
        eq("lifecycle: fresh ticket works after restart", 200, fresh.status);
        eq("lifecycle: fresh upstream request", before + 1, upstream.count("/manifest.m3u8"));
    }

    private static void queuedTasksReleasedOnStop(ProxyRuntime runtime, TestUpstream upstream) throws Exception {
        check("queue: ready before stop", runtime.isReady());
        String target = ProxyUrls.encode(upstream.base() + "/slowheaders");
        List<Socket> clients = new ArrayList<>();
        try {
            for (int i = 0; i < 12; i++) {
                Socket s = new Socket("127.0.0.1", runtime.port());
                s.setSoTimeout(1000);
                String req = "GET /proxy?do=m3u8&url=" + target + " HTTP/1.1\r\n"
                        + "Host: 127.0.0.1:" + runtime.port() + "\r\nConnection: close\r\n\r\n";
                s.getOutputStream().write(req.getBytes(StandardCharsets.ISO_8859_1));
                s.getOutputStream().flush();
                clients.add(s);
            }
            // 等 accept 线程把这些连接都提交进池（至少部分排队）
            Thread.sleep(700);
            check("queue: connections admitted before stop", runtime.activeConnections() > 0);
            runtime.stop();
            check("queue: stop returns with counters zero", awaitZero(runtime, 4000));
            eq("queue: stop clears tickets", 0, runtime.headerTicketCount());
            check("queue: not ready after stop", !runtime.isReady());
        } finally {
            for (Socket s : clients) {
                try {
                    s.close();
                } catch (IOException ignored) {
                }
            }
        }
    }

    private static boolean awaitZero(ProxyRuntime runtime, long timeoutMs) throws InterruptedException {
        long deadline = System.currentTimeMillis() + timeoutMs;
        while (System.currentTimeMillis() < deadline) {
            if (runtime.activeConnections() == 0 && runtime.activeStreams() == 0
                    && runtime.activeWatchdogs() == 0) {
                return true;
            }
            Thread.sleep(50);
        }
        return runtime.activeConnections() == 0 && runtime.activeStreams() == 0
                && runtime.activeWatchdogs() == 0;
    }

    private static void logLeakCheck(List<String> logs) {
        String joined;
        synchronized (logs) {
            joined = String.join("\n", logs);
        }
        check("logs: no cookie leaked", !joined.contains("SUPERSECRETCOOKIE")
                && !joined.contains(SECRET_LEGACY));
        check("logs: no authorization leaked", !joined.contains("SUPERSECRETTOKEN")
                && !joined.contains("Bearer")
                && !joined.contains("bGVnYWN5OnNlY3JldA=="));
    }

    // ---------------------------------------------------------------- helpers

    private static UpstreamTransport.Options loopbackOptions(long totalBudgetMs) {
        UpstreamTransport.Options o = new UpstreamTransport.Options();
        o.allowLoopbackForTest = true;
        o.connectTimeoutMs = 1500;
        o.headerTimeoutMs = 5000;
        o.readIdleTimeoutMs = 5000;
        o.totalBudgetMs = totalBudgetMs;
        return o;
    }

    private static long elapsedMs(long startedNanos) {
        return TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - startedNanos);
    }

    private static String readAll(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[2048];
        int n;
        while ((n = in.read(buf)) >= 0) {
            if (n > 0) out.write(buf, 0, n);
        }
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    private static Map<String, String> queryOf(URI uri) {
        Map<String, String> out = new LinkedHashMap<>();
        String raw = uri.getRawQuery();
        if (raw == null || raw.isEmpty()) return out;
        for (String pair : raw.split("&")) {
            int eq = pair.indexOf('=');
            String k = eq < 0 ? pair : pair.substring(0, eq);
            String v = eq < 0 ? "" : pair.substring(eq + 1);
            out.put(ProxyUrls.decodeOnce(k), ProxyUrls.decodeOnce(v));
        }
        return out;
    }

    private static String firstNonCommentLine(String body) {
        for (String line : body.split("\n")) {
            String t = line.trim();
            if (!t.isEmpty() && !t.startsWith("#")) return t;
        }
        return "";
    }

    private static final class HttpReply {
        final int status;
        final String body;

        HttpReply(int status, String body) {
            this.status = status;
            this.body = body;
        }
    }

    private static HttpReply httpGet(String url) throws IOException {
        HttpURLConnection conn = (HttpURLConnection) new URL(url).openConnection();
        conn.setConnectTimeout(3000);
        conn.setReadTimeout(10000);
        conn.setUseCaches(false);
        try {
            int status = conn.getResponseCode();
            InputStream in = status >= 400 ? conn.getErrorStream() : conn.getInputStream();
            String body = in == null ? "" : readAll(in);
            if (in != null) in.close();
            return new HttpReply(status, body);
        } finally {
            conn.disconnect();
        }
    }

    private static void check(String name, boolean ok) {
        if (ok) {
            passed.incrementAndGet();
        } else {
            failed.incrementAndGet();
            failures.add(name);
        }
    }

    private static void eq(String name, Object expected, Object actual) {
        boolean ok = expected == null ? actual == null : expected.equals(actual);
        if (!ok) {
            check(name + " (expected=" + expected + " actual=" + actual + ")", false);
        } else {
            check(name, true);
        }
    }

    /**
     * 真实本地 HTTP 上游：记录每个路径收到的请求头，可返回正常清单/分片，以及
     * 慢头、慢体、慢速 chunk 用于预算/取消测试。
     */
    private static final class TestUpstream implements Closeable {
        static final String SEGMENT_BODY = "SEGMENT-PAYLOAD-0123456789";
        static final String MEDIA_BODY = "MEDIA-PAYLOAD-ABCDEFGHIJKLMNOPQRSTUVWXYZ";
        private static final String MANIFEST = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:2\n"
                + "#EXTINF:1.0,\nseg.ts\n#EXT-X-ENDLIST\n";

        private final ServerSocket serverSocket;
        private final Map<String, List<Map<String, String>>> seen = new ConcurrentHashMap<>();
        private volatile boolean open = true;

        TestUpstream() throws IOException {
            serverSocket = new ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"));
            Thread accept = new Thread(this::acceptLoop, "p12-test-upstream-accept");
            accept.setDaemon(true);
            accept.start();
        }

        int port() {
            return serverSocket.getLocalPort();
        }

        String base() {
            return "http://127.0.0.1:" + port();
        }

        int count(String path) {
            List<Map<String, String>> list = seen.get(path);
            if (list == null) return 0;
            synchronized (list) {
                return list.size();
            }
        }

        Map<String, String> lastHeaders(String path) {
            List<Map<String, String>> list = seen.get(path);
            if (list == null) return new LinkedHashMap<>();
            synchronized (list) {
                return list.isEmpty() ? new LinkedHashMap<>() : list.get(list.size() - 1);
            }
        }

        private void acceptLoop() {
            while (open) {
                Socket s;
                try {
                    s = serverSocket.accept();
                } catch (IOException e) {
                    if (!open) return;
                    continue;
                }
                Thread t = new Thread(() -> handle(s), "p12-test-upstream-conn");
                t.setDaemon(true);
                t.start();
            }
        }

        private void handle(Socket socket) {
            try (Socket s = socket) {
                s.setSoTimeout(3000);
                InputStream in = new BufferedInputStream(s.getInputStream());
                String requestLine = readLine(in);
                if (requestLine == null) return;
                String[] parts = requestLine.split(" ");
                if (parts.length < 2) return;
                String path = URI.create(parts[1]).getPath();
                Map<String, String> headers = new LinkedHashMap<>();
                while (true) {
                    String line = readLine(in);
                    if (line == null || line.isEmpty()) break;
                    int colon = line.indexOf(':');
                    if (colon > 0) {
                        headers.put(line.substring(0, colon).trim().toLowerCase(Locale.ROOT),
                                line.substring(colon + 1).trim());
                    }
                }
                seen.computeIfAbsent(path, k -> Collections.synchronizedList(new ArrayList<>())).add(headers);
                respond(path, s.getOutputStream());
            } catch (IOException ignored) {
            }
        }

        private void respond(String path, OutputStream out) throws IOException {
            if ("/manifest.m3u8".equals(path)) {
                writeFixed(out, 200, "application/vnd.apple.mpegurl", MANIFEST);
            } else if ("/seg.ts".equals(path)) {
                writeFixed(out, 200, "video/mp2t", SEGMENT_BODY);
            } else if ("/media.mp4".equals(path)) {
                writeFixed(out, 200, "video/mp4", MEDIA_BODY);
            } else if ("/redirect-slow".equals(path)) {
                out.write(("HTTP/1.1 302 Found\r\nLocation: /slowheaders\r\nContent-Length: 0\r\n"
                        + "Connection: close\r\n\r\n").getBytes(StandardCharsets.ISO_8859_1));
                out.flush();
            } else if ("/slowheaders".equals(path)) {
                sleepQuietly(3000);
                writeFixed(out, 200, "application/vnd.apple.mpegurl", MANIFEST);
            } else if ("/slowbody".equals(path)) {
                out.write(("HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nContent-Length: 64\r\n"
                        + "Connection: close\r\n\r\n").getBytes(StandardCharsets.ISO_8859_1));
                out.write('X');
                out.flush();
                sleepQuietly(3000);
                try {
                    out.write("REST-OF-BODY".getBytes(StandardCharsets.ISO_8859_1));
                    out.flush();
                } catch (IOException ignored) {
                }
            } else if ("/drip".equals(path)) {
                out.write(("HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\n"
                        + "Transfer-Encoding: chunked\r\nConnection: close\r\n\r\n")
                        .getBytes(StandardCharsets.ISO_8859_1));
                out.flush();
                for (int i = 0; i < 30; i++) {
                    sleepQuietly(120);
                    try {
                        out.write("1\r\nA\r\n".getBytes(StandardCharsets.ISO_8859_1));
                        out.flush();
                    } catch (IOException e) {
                        return;
                    }
                }
                try {
                    out.write("0\r\n\r\n".getBytes(StandardCharsets.ISO_8859_1));
                    out.flush();
                } catch (IOException ignored) {
                }
            } else {
                writeFixed(out, 404, "text/plain", "not found");
            }
        }

        private static void writeFixed(OutputStream out, int status, String contentType, String body) throws IOException {
            byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
            String head = "HTTP/1.1 " + status + " " + (status == 200 ? "OK" : "Not Found") + "\r\n"
                    + "Content-Type: " + contentType + "\r\n"
                    + "Content-Length: " + bytes.length + "\r\n"
                    + "Connection: close\r\n\r\n";
            out.write(head.getBytes(StandardCharsets.ISO_8859_1));
            out.write(bytes);
            out.flush();
        }

        private static void sleepQuietly(long ms) {
            try {
                Thread.sleep(ms);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        }

        private static String readLine(InputStream in) throws IOException {
            ByteArrayOutputStream buf = new ByteArrayOutputStream();
            int c;
            while ((c = in.read()) >= 0) {
                if (c == '\n') {
                    byte[] b = buf.toByteArray();
                    int len = b.length;
                    if (len > 0 && b[len - 1] == '\r') len--;
                    return new String(b, 0, len, StandardCharsets.ISO_8859_1);
                }
                buf.write(c);
                if (buf.size() > 8192) throw new IOException("line too long");
            }
            return buf.size() == 0 ? null : buf.toString(StandardCharsets.ISO_8859_1);
        }

        @Override
        public void close() throws IOException {
            open = false;
            serverSocket.close();
        }
    }
}
