package com.m3catvod.proxy;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * S1：跨 Host 重定向的敏感请求头隔离（F1）真实 Socket 回归。
 *
 * <p>全部用例都走完整链路：HttpURLConnection → 应用侧 ProxyServer（9978 同款实现）→
 * MediaStreamProxy → UpstreamTransport（DNS/IP/TLS 校验 + 逐跳重定向）。
 * 断言依据是<b>上游服务端实际收到的请求头</b>，不是 sanitizeHeaders 的返回值。
 */
public final class RedirectHeaderSelfTest {

    private static int passed;
    private static int failed;

    public static void main(String[] args) throws Exception {
        Srv a = new Srv("A");
        Srv b = new Srv("B");
        ProxyRuntime runtime = new ProxyRuntime("127.0.0.1", "s1-selftest", line -> { });
        MediaStreamProxy.setAllowLoopbackForTest(true);
        try {
            if (!runtime.start(0)) throw new IllegalStateException("proxy runtime failed to start");
            String proxy = "http://127.0.0.1:" + runtime.port();

            routeA(a, b);
            routeB(a, b);

            String sameHostReferer = a.base("127.0.0.1") + "/page";
            String crossReferer = a.base("127.0.0.1") + "/page";

            // T01 直连基线：不经重定向，代理能把分片送回来
            a.respond("/ts", 200, null);
            String[] r1 = fetch(proxy, a.base("127.0.0.1") + "/ts", headerText(
                    "Referer", sameHostReferer,
                    "Cookie", "sid=secret",
                    "User-Agent", "M3Test/1.0"), requestHeaders(sameHostReferer, "sid=secret", null, null));
            check("T01 direct 200", r1[0].equals("200") && r1[1].contains("ok"));
            check("T01a direct cookie kept (same host)",
                    a.names("/ts").contains("cookie") && "sid=secret".equals(a.header("/ts", "cookie")));

            // T02 同 Host 302：原有允许的行为必须保持
            a.respond("/same", 302, "/final");
            a.respond("/final", 200, null);
            String[] r2 = fetch(proxy, a.base("127.0.0.1") + "/same", headerText(
                    "Referer", sameHostReferer,
                    "Cookie", "sid=secret",
                    "Authorization", "Bearer tok"), requestHeaders(sameHostReferer, "sid=secret", "Bearer tok", null));
            check("T02 same-host 302 200", r2[0].equals("200"));
            check("T02a same-host redirect keeps Cookie", "sid=secret".equals(a.header("/final", "cookie")));
            check("T02b same-host redirect keeps Authorization", "Bearer tok".equals(a.header("/final", "authorization")));

            // T03 跨 Host 302：B 不得收到 A 的 Cookie（F1 回归）
            a.respond("/cross", 302, b.base("localhost") + "/final");
            b.respond("/final", 200, null);
            String[] r3 = fetch(proxy, a.base("127.0.0.1") + "/cross", headerText(
                    "Referer", crossReferer,
                    "Cookie", "sid=secret",
                    "Authorization", "Bearer tok",
                    "User-Agent", "M3Test/1.0",
                    "X-Requested-With", "com.m3catvod"), requestHeaders(crossReferer, "sid=secret", "Bearer tok", "leakme"));
            check("T03 cross-host 302 200", r3[0].equals("200"));
            check("T03a cross-host final has no Cookie", !b.names("/final").contains("cookie"));
            check("T03b cross-host final has no Authorization", !b.names("/final").contains("authorization"));

            // T04 多跳 A→B→A：每跳都重新判定（B 无 Cookie；回到 A 后按策略恢复）
            a.respond("/multi", 302, b.base("localhost") + "/chain");
            b.respond("/chain", 302, a.base("127.0.0.1") + "/final3");
            a.respond("/final3", 200, null);
            String[] r4 = fetch(proxy, a.base("127.0.0.1") + "/multi", headerText(
                    "Referer", sameHostReferer,
                    "Cookie", "sid=secret",
                    "Authorization", "Bearer tok"), requestHeaders(sameHostReferer, "sid=secret", "Bearer tok", null));
            check("T04 multi-hop 200", r4[0].equals("200"));
            check("T04a hop2 (B) dropped Cookie", !b.names("/chain").contains("cookie"));
            check("T04b hop2 (B) dropped Authorization", !b.names("/chain").contains("authorization"));
            check("T04c hop3 (A again) Cookie restored per-hop", "sid=secret".equals(a.header("/final3", "cookie")));

            // T05 跨 Host 落在 B 的最终头集合：普通业务头保留、身份头不出现、Referer 仍按既有策略透传
            check("T05a B got User-Agent", b.hasValue("/final", "user-agent", "M3Test/1.0"));
            check("T05b B got X-Requested-With", b.hasValue("/final", "x-requested-with", "com.m3catvod"));
            check("T05c B still receives Referer (documented behaviour)",
                    crossReferer.equals(b.header("/final", "referer")));
            // 客户端发往代理的头（x-extra / cookie 等）不在 h= 里就不得被上游看到
            check("T05d client-only header not forwarded", !b.names("/final").contains("x-extra"));

            // T06 大小写不同的敏感头不得绕过
            a.respond("/cross2", 302, b.base("localhost") + "/final2");
            b.respond("/final2", 200, null);
            fetch(proxy, a.base("127.0.0.1") + "/cross2", headerText(
                    "Referer", crossReferer,
                    "CoOkIe", "sid=secret",
                    "AUTHORIZATION", "Bearer tok"), requestHeaders(crossReferer, "sid=secret", "Bearer tok", null));
            check("T06a mixed-case Cookie dropped", !b.names("/final2").contains("cookie"));
            check("T06b mixed-case Authorization dropped", !b.names("/final2").contains("authorization"));

            // T07 重复敏感头：不得靠重复字段绕过
            a.respond("/cross3", 302, b.base("localhost") + "/final3");
            b.respond("/final3", 200, null);
            String dup = "Referer: " + crossReferer + "\n"
                    + "Cookie: sid=one\n"
                    + "Cookie: sid=two\n"
                    + "Authorization: Bearer one\n"
                    + "Authorization: Bearer two\n";
            fetch(proxy, a.base("127.0.0.1") + "/cross3", dup,
                    requestHeaders(crossReferer, "sid=one", "Bearer one", null));
            check("T07a duplicate Cookie dropped", b.count("/final3", "cookie") == 0);
            check("T07b duplicate Authorization dropped", b.count("/final3", "authorization") == 0);

            // T08 Host 头伪造：始终由目标 URI 生成
            a.respond("/cross4", 302, b.base("localhost") + "/final4");
            b.respond("/final4", 200, null);
            fetch(proxy, a.base("127.0.0.1") + "/cross4", headerText(
                    "Referer", crossReferer,
                    "Host", "evil.example.com",
                    "Cookie", "sid=secret"), requestHeaders(crossReferer, "sid=secret", null, null));
            check("T08a hop1 Host from URI", ("127.0.0.1:" + a.port()).equals(a.header("/cross4", "host")));
            check("T08b hop2 Host from URI", ("localhost:" + b.port()).equals(b.header("/final4", "host")));
            check("T08c forged Host not forwarded", !"evil.example.com".equals(a.header("/cross4", "host")));

            // T09 Proxy-Authorization 永不转发
            a.respond("/cross5", 302, b.base("localhost") + "/final5");
            b.respond("/final5", 200, null);
            fetch(proxy, a.base("127.0.0.1") + "/cross5", headerText(
                    "Referer", crossReferer,
                    "Proxy-Authorization", "Basic c2VjcmV0"), requestHeaders(crossReferer, null, null, null));
            check("T09 Proxy-Authorization never forwarded",
                    !a.names("/cross5").contains("proxy-authorization")
                            && !b.names("/final5").contains("proxy-authorization"));

            // T10 Range 仍由客户端决定（逐跳策略不得误删传输层加的头）
            a.respond("/range", 206, null);
            Map<String, String> rangeReq = requestHeaders(sameHostReferer, null, null, null);
            rangeReq.put("range", "bytes=0-99");
            String[] r10 = fetch(proxy, a.base("127.0.0.1") + "/range", headerText(
                    "Referer", sameHostReferer), rangeReq);
            check("T10a 206 passed through", r10[0].equals("206"));
            check("T10b upstream saw client Range", "bytes=0-99".equals(a.header("/range", "range")));
            check("T10c upstream saw identity", "identity".equals(a.header("/range", "accept-encoding")));
        } finally {
            runtime.stop();
            a.close();
            b.close();
        }

        System.out.println("redirect-header selftest: passed=" + passed + " failed=" + failed);
        if (failed > 0) System.exit(1);
    }

    // ------------------------------------------------------------------ 路由

    private static void routeA(Srv a, Srv b) {
        // 具体 Location 在用例里按端口设置，这里只占位
        a.respond("/page", 200, null);
    }

    private static void routeB(Srv a, Srv b) {
        b.respond("/page", 200, null);
    }

    // ------------------------------------------------------------------ 工具

    private static String headerText(String... pairs) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i + 1 < pairs.length; i += 2) {
            sb.append(pairs[i]).append(": ").append(pairs[i + 1]).append('\n');
        }
        return sb.toString();
    }

    private static Map<String, String> requestHeaders(String referer, String cookie,
                                                      String authorization, String extra) {
        Map<String, String> h = new LinkedHashMap<>();
        h.put(":method", "GET");
        if (referer != null) h.put("referer", referer);
        if (cookie != null) h.put("cookie", cookie);
        if (authorization != null) h.put("authorization", authorization);
        h.put("user-agent", "M3Test/1.0");
        h.put("accept", "*/*");
        h.put("x-requested-with", "com.m3catvod");
        if (extra != null) h.put("x-extra", extra);
        return h;
    }

    /** 经应用侧代理取一次分片，返回 {状态码, 正文}。 */
    private static String[] fetch(String proxyBase, String target, String headerText,
                                  Map<String, String> clientHeaders) throws Exception {
        String url = proxyBase + "/proxy?do=segment"
                + "&url=" + ProxyUrls.encode(target)
                + (headerText.isEmpty() ? "" : "&h=" + ProxyUrls.encode(headerText));
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setInstanceFollowRedirects(false);
        c.setConnectTimeout(5000);
        c.setReadTimeout(15000);
        c.setRequestMethod("GET");
        if (clientHeaders != null) {
            for (Map.Entry<String, String> e : clientHeaders.entrySet()) {
                if (e.getKey().startsWith(":")) continue;
                c.setRequestProperty(e.getKey(), e.getValue());
            }
        }
        int code = c.getResponseCode();
        InputStream in = code >= 400 ? c.getErrorStream() : c.getInputStream();
        String body = in == null ? "" : readAll(in);
        c.disconnect();
        return new String[]{String.valueOf(code), body};
    }

    private static String readAll(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[4096];
        int n;
        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    private static void check(String name, boolean ok) {
        if (ok) {
            passed++;
            System.out.println("PASS " + name);
        } else {
            failed++;
            System.out.println("FAIL " + name);
        }
    }

    // ------------------------------------------------------------------ 上游

    /** 记录服务端实际收到的请求头，并按路由返回 302/200/206。 */
    static final class Srv implements Closeable {
        private final String name;
        private final ServerSocket server;
        private final Thread thread;
        private final Map<String, Integer> status = new ConcurrentHashMap<>();
        private final Map<String, String> location = new ConcurrentHashMap<>();
        private final Map<String, Map<String, String>> single = new ConcurrentHashMap<>();
        private final Map<String, List<String>> many = new ConcurrentHashMap<>();
        private final Map<String, List<String>> values = new ConcurrentHashMap<>();
        private volatile boolean running = true;

        Srv(String name) throws IOException {
            this.name = name;
            this.server = new ServerSocket(0, 16, InetAddress.getByName("127.0.0.1"));
            this.thread = new Thread(this::loop, "s1-upstream-" + name);
            this.thread.setDaemon(true);
            this.thread.start();
        }

        int port() {
            return server.getLocalPort();
        }

        String base(String host) {
            return "http://" + host + ":" + port();
        }

        void respond(String path, int code, String loc) {
            status.put(path, code);
            if (loc != null) location.put(path, loc);
        }

        Map<String, String> headers(String path) {
            Map<String, String> m = single.get(path);
            return m == null ? Collections.emptyMap() : m;
        }

        String header(String path, String name) {
            return headers(path).get(name.toLowerCase(Locale.ROOT));
        }

        List<String> names(String path) {
            List<String> l = many.get(path);
            return l == null ? Collections.emptyList() : l;
        }

        int count(String path, String name) {
            int n = 0;
            for (String each : names(path)) {
                if (each.equalsIgnoreCase(name)) n++;
            }
            return n;
        }

        /** 同名头可能有多行（传输层默认值 + 站点声明值），这里看"任意一行命中"。 */
        boolean hasValue(String path, String name, String expected) {
            List<String> v = values.get(path + "|" + name.toLowerCase(Locale.ROOT));
            if (v == null) return false;
            for (String each : v) {
                if (each.equalsIgnoreCase(expected)) return true;
            }
            return false;
        }

        private void loop() {
            while (running) {
                try {
                    Socket s = server.accept();
                    Thread t = new Thread(() -> handle(s), "s1-upstream-conn-" + name);
                    t.setDaemon(true);
                    t.start();
                } catch (IOException e) {
                    if (running) System.out.println("srv " + name + " accept error: " + e);
                    return;
                }
            }
        }

        private void handle(Socket s) {
            try (Socket socket = s) {
                socket.setSoTimeout(5000);
                BufferedReader r = new BufferedReader(
                        new InputStreamReader(socket.getInputStream(), StandardCharsets.ISO_8859_1));
                String requestLine = r.readLine();
                if (requestLine == null) return;
                String path = requestLine.split(" ")[1];
                Map<String, String> one = new LinkedHashMap<>();
                List<String> list = new ArrayList<>();
                String line;
                while ((line = r.readLine()) != null && !line.isEmpty()) {
                    int colon = line.indexOf(':');
                    if (colon <= 0) continue;
                    String n = line.substring(0, colon).trim().toLowerCase(Locale.ROOT);
                    String v = line.substring(colon + 1).trim();
                    list.add(n);
                    if (!one.containsKey(n)) one.put(n, v);
                    values.computeIfAbsent(path + "|" + n, k -> Collections.synchronizedList(new ArrayList<>()))
                            .add(v);
                }
                single.put(path, one);
                many.put(path, list);

                int code = status.containsKey(path) ? status.get(path) : 404;
                String loc = location.get(path);
                byte[] body = code == 200 ? "ok".getBytes(StandardCharsets.UTF_8) : new byte[0];
                OutputStream out = socket.getOutputStream();
                StringBuilder head = new StringBuilder();
                head.append("HTTP/1.1 ").append(code).append(code == 302 ? " Found" : (code == 206 ? " Partial" : " OK")).append("\r\n");
                if (loc != null) head.append("Location: ").append(loc).append("\r\n");
                if (code == 206) head.append("Content-Range: bytes 0-99/1000\r\n");
                head.append("Content-Type: video/mp2t\r\n");
                head.append("Content-Length: ").append(body.length).append("\r\n");
                head.append("Connection: close\r\n\r\n");
                out.write(head.toString().getBytes(StandardCharsets.ISO_8859_1));
                out.write(body);
                out.flush();
            } catch (IOException ignored) {
            }
        }

        @Override
        public void close() {
            running = false;
            try {
                server.close();
            } catch (IOException ignored) {
            }
        }
    }
}
