package com.m3catvod.proxy;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLServerSocket;
import javax.net.ssl.SSLSocket;

/**
 * Batch B0 自检：地址规范化、DNS 绑定、重定向逐跳校验、超时/取消、TLS 校验。
 *
 * <p>全部用例都跑在<b>真实 socket</b> 上（本地 127.0.0.1 监听），不用 mock：
 * 只要 allowLoopbackForTest=true，校验仍会拦掉 169.254/10.x 等，只是额外放行回环。
 */
public final class UpstreamTransportSelfTest {

    private static int passed;
    private static int failed;
    private static int skipped;

    public static void main(String[] args) throws Exception {
        addressRules();
        dnsRules();
        transportBasics();
        redirectRules();
        timeoutRules();
        cancelRules();
        tlsRules();
        publicNetworkRules();
        System.out.println();
        System.out.println("assertions: passed=" + passed + " failed=" + failed + " skipped=" + skipped);
        if (failed > 0) {
            System.out.println("RESULT: FAIL");
            System.exit(1);
        }
        System.out.println("RESULT: PASS");
    }

    // ------------------------------------------------------------- 地址规则

    private static void addressRules() {
        section("IPv4 literals");
        blocked("127.0.0.1");
        blocked("127.1");
        blocked("127.0.0.1:8080");
        blocked("2130706433");
        blocked("0x7f000001");
        blocked("0177.0.0.1");
        blocked("0");
        blocked("0.0.0.0");
        blocked("10.1.2.3");
        blocked("172.16.0.1");
        blocked("172.31.255.255");
        blocked("192.168.1.1");
        blocked("169.254.169.254");
        blocked("100.64.0.1");
        blocked("100.127.255.255");
        blocked("198.18.0.1");
        blocked("192.0.2.1");
        blocked("198.51.100.7");
        blocked("203.0.113.5");
        blocked("224.0.0.1");
        blocked("239.255.255.255");
        blocked("240.0.0.1");
        blocked("255.255.255.255");
        allowed("1.1.1.1");
        allowed("8.8.8.8");
        allowed("93.184.216.34");
        allowed("172.15.0.1");
        allowed("172.32.0.1");
        allowed("100.63.255.255");
        allowed("100.128.0.1");

        section("IPv6 literals");
        blocked("::1");
        blocked("::");
        blocked("fc00::1");
        blocked("fd12:3456:789a::1");
        blocked("fe80::1");
        blocked("ff02::1");
        blocked("2001:db8::1");
        blocked("::ffff:127.0.0.1");
        blocked("::ffff:10.0.0.1");
        blocked("::ffff:169.254.169.254");
        blocked("::ffff:8.8.8.8");
        blocked("64:ff9b::7f00:1");
        blocked("64:ff9b::a9fe:a9fe");
        blocked("64:ff9b:1::1");
        blocked("2002:7f00:0001::1");
        blocked("2002:a9fe:a9fe::1");
        allowed("2606:4700:4700::1111");
        allowed("2001:4860:4860::8888");
        allowed("2002:0808:0808::1");

        section("URLs");
        blockedUrl("http://127.0.0.1/x");
        blockedUrl("http://[::1]/x");
        blockedUrl("http://[::ffff:127.0.0.1]/x");
        blockedUrl("http://localhost/x");
        blockedUrl("http://localhost./x");
        blockedUrl("http://foo.local/x");
        blockedUrl("http://intranet/x");
        blockedUrl("ftp://example.com/x");
        blockedUrl("file:///etc/passwd");
        blockedUrl("javascript:alert(1)");
        blockedUrl("http://user:pass@127.0.0.1/x");
        blockedUrl("http://169.254.169.254/latest/meta-data/");
        allowedUrl("https://example.com/a.m3u8");
        allowedUrl("http://93.184.216.34/a.ts");
    }

    private static void dnsRules() throws Exception {
        section("DNS");
        // 真实 DNS：nip.io 指向 127.0.0.1
        try {
            String reason = expectResolveBlocked("http://127.0.0.1.nip.io/x");
            check("nip.io resolves to loopback and is blocked", reason != null && !reason.isEmpty());
        } catch (Exception e) {
            skip("nip.io check skipped: " + e.getMessage());
        }
        // 多记录里混入禁止地址：用本地地址与公网地址同时校验
        List<InetAddress> mixed = new ArrayList<>();
        mixed.add(InetAddress.getByName("1.1.1.1"));
        mixed.add(InetAddress.getByName("169.254.169.254"));
        String reason = null;
        for (InetAddress a : mixed) {
            String r = ProxySecurity.classify(a);
            if (r != null) reason = r;
        }
        check("mixed A records rejected when any blocked", reason != null);
        // 解析结果与实际连接目标一致：本地服务器只接受 127.0.0.1 的连接
        TestServer server = TestServer.http(200, "ok");
        try {
            UpstreamTransport.Options o = loopbackOptions();
            String url = "http://localhost:" + server.port() + "/probe";
            try (UpstreamTransport.Response resp = UpstreamTransport.get(url, null, o)) {
                eq("peer is loopback for localhost", "127.0.0.1", resp.peer.getHostAddress());
                eq("status from resolved target", 200, resp.status);
            }
        } finally {
            server.close();
        }
    }

    // ------------------------------------------------------------- 传输基础

    private static void transportBasics() throws Exception {
        section("HTTP basics");
        TestServer server = TestServer.http(200, "hello-body");
        try {
            UpstreamTransport.Options o = loopbackOptions();
            try (UpstreamTransport.Response resp =
                         UpstreamTransport.get("http://127.0.0.1:" + server.port() + "/a?b=1", null, o)) {
                eq("status 200", 200, resp.status);
                eq("content-type", "text/plain", resp.header("content-type"));
                eq("body", "hello-body", readAll(resp.body));
                eq("peer pinned", "127.0.0.1", resp.peer.getHostAddress());
                check("request line seen by server", server.lastRequest().startsWith("GET /a?b=1 HTTP/1.1"));
                check("host header includes port", server.lastRequest().contains("Host: 127.0.0.1:" + server.port()));
                check("connection close", server.lastRequest().contains("Connection: close"));
            }
        } finally {
            server.close();
        }

        TestServer chunked = TestServer.raw("HTTP/1.1 200 OK\r\n"
                + "Transfer-Encoding: chunked\r\nContent-Type: text/plain\r\n\r\n"
                + "5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n");
        try {
            try (UpstreamTransport.Response resp = UpstreamTransport.get(
                    "http://127.0.0.1:" + chunked.port() + "/", null, loopbackOptions())) {
                eq("chunked body", "hello world", readAll(resp.body));
            }
        } finally {
            chunked.close();
        }

        TestServer noBody = TestServer.raw("HTTP/1.1 204 No Content\r\n\r\n");
        try {
            try (UpstreamTransport.Response resp = UpstreamTransport.get(
                    "http://127.0.0.1:" + noBody.port() + "/", null, loopbackOptions())) {
                eq("204 status", 204, resp.status);
                eq("204 empty body", "", readAll(resp.body));
            }
        } finally {
            noBody.close();
        }

        TestServer big = TestServer.fixedLength(200, 64 * 1024);
        try {
            try (UpstreamTransport.Response resp = UpstreamTransport.get(
                    "http://127.0.0.1:" + big.port() + "/", null, loopbackOptions())) {
                byte[] data = readAllBytes(resp.body);
                eq("64KB body length", 64 * 1024, data.length);
            }
        } finally {
            big.close();
        }

        TestServer echo = TestServer.echoHeaders();
        try {
            Map<String, String> h = new LinkedHashMap<>();
            h.put("User-Agent", "test-agent");
            h.put("X-Not-Allowed", "should-be-dropped");
            h.put("Referer", "https://example.com/");
            try (UpstreamTransport.Response resp = UpstreamTransport.get(
                    "http://127.0.0.1:" + echo.port() + "/", h, loopbackOptions())) {
                String body = readAll(resp.body);
                check("whitelisted UA forwarded", body.contains("User-Agent: test-agent"));
                check("whitelisted Referer forwarded", body.contains("Referer: https://example.com/"));
                check("non-whitelisted header dropped", !body.contains("X-Not-Allowed"));
            }
        } finally {
            echo.close();
        }
    }

    // ------------------------------------------------------------- 重定向

    private static void redirectRules() throws Exception {
        section("redirects");
        TestServer target = TestServer.http(200, "final");
        TestServer redirect = TestServer.raw("HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:"
                + target.port() + "/final\r\nContent-Length: 0\r\n\r\n");
        try {
            try (UpstreamTransport.Response resp = UpstreamTransport.get(
                    "http://127.0.0.1:" + redirect.port() + "/start", null, loopbackOptions())) {
                eq("followed redirect status", 200, resp.status);
                eq("redirect count", 1, resp.redirectCount);
                eq("final body", "final", readAll(resp.body));
                check("final url is target", resp.finalUrl.contains(":" + target.port() + "/final"));
            }
        } finally {
            redirect.close();
            target.close();
        }

        // 每一跳都重新校验：跳到云元数据必须被拒绝（127.0.0.1 是测试放行，169.254 不是）
        TestServer malicious = TestServer.raw("HTTP/1.1 302 Found\r\nLocation: http://169.254.169.254/latest/meta-data/\r\nContent-Length: 0\r\n\r\n");
        try {
            String err = null;
            try {
                UpstreamTransport.get("http://127.0.0.1:" + malicious.port() + "/x", null, loopbackOptions());
            } catch (ProxySecurity.UpstreamBlockedException e) {
                err = e.getMessage();
            }
            check("redirect to metadata blocked", err != null && err.contains("169.254"));
        } finally {
            malicious.close();
        }

        // 跳到私网 10.x 同样拒绝
        TestServer toPrivate = TestServer.raw("HTTP/1.1 307 Temporary Redirect\r\nLocation: http://10.1.2.3/\r\nContent-Length: 0\r\n\r\n");
        try {
            String err = null;
            try {
                UpstreamTransport.get("http://127.0.0.1:" + toPrivate.port() + "/x", null, loopbackOptions());
            } catch (ProxySecurity.UpstreamBlockedException e) {
                err = e.getMessage();
            }
            check("redirect to private blocked", err != null && err.contains("10.0.0.0/8"));
        } finally {
            toPrivate.close();
        }

        // 循环
        TestServer[] loop = new TestServer[2];
        loop[0] = TestServer.rawLater(() -> "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:" + loop[1].port() + "/b\r\nContent-Length: 0\r\n\r\n");
        loop[1] = TestServer.rawLater(() -> "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:" + loop[0].port() + "/a\r\nContent-Length: 0\r\n\r\n");
        try {
            String err = null;
            try {
                UpstreamTransport.get("http://127.0.0.1:" + loop[0].port() + "/a", null, loopbackOptions());
            } catch (IOException e) {
                err = e.getMessage();
            }
            check("redirect loop detected", err != null && err.contains("redirect loop"));
        } finally {
            loop[0].close();
            loop[1].close();
        }

        // 跳数上限
        TestServer self = TestServer.rawLater(() -> "HTTP/1.1 302 Found\r\nLocation: /again?n=" + System.nanoTime() + "\r\nContent-Length: 0\r\n\r\n");
        try {
            UpstreamTransport.Options o = loopbackOptions();
            o.maxRedirects = 3;
            String err = null;
            try {
                UpstreamTransport.get("http://127.0.0.1:" + self.port() + "/x", null, o);
            } catch (IOException e) {
                err = e.getMessage();
            }
            check("max redirects enforced", err != null && err.contains("too many redirects"));
        } finally {
            self.close();
        }
    }

    // ------------------------------------------------------------- 超时

    private static void timeoutRules() throws Exception {
        section("timeouts");
        // 建连超时：连一个不可路由地址
        UpstreamTransport.Options o1 = new UpstreamTransport.Options();
        o1.connectTimeoutMs = 300;
        long t0 = System.currentTimeMillis();
        String err = null;
        try {
            UpstreamTransport.get("http://10.255.255.1:81/", null, o1);
        } catch (Exception e) {
            err = e.toString();
        }
        long dt = System.currentTimeMillis() - t0;
        check("private target blocked before connect", err != null && err.contains("blocked"));
        check("blocked path is fast (<500ms)", dt < 500);

        // 头部超时：接受连接但永不写响应
        TestServer silent = TestServer.silent();
        try {
            UpstreamTransport.Options o = loopbackOptions();
            o.headerTimeoutMs = 600;
            long start = System.currentTimeMillis();
            String e2 = null;
            try {
                UpstreamTransport.get("http://127.0.0.1:" + silent.port() + "/", null, o);
            } catch (Exception ex) {
                e2 = ex.toString();
            }
            long elapsed = System.currentTimeMillis() - start;
            check("header timeout raised", e2 != null && (e2.contains("header timeout") || e2.contains("SocketTimeout")));
            check("header timeout ~600ms", elapsed >= 500 && elapsed < 3000);
        } finally {
            silent.close();
        }

        // 读空闲超时：发完头后停住
        TestServer stall = TestServer.rawThenStall("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\nabc");
        try {
            UpstreamTransport.Options o = loopbackOptions();
            o.readIdleTimeoutMs = 600;
            try (UpstreamTransport.Response resp = UpstreamTransport.get(
                    "http://127.0.0.1:" + stall.port() + "/", null, o)) {
                String e3 = null;
                try {
                    readAll(resp.body);
                } catch (Exception ex) {
                    e3 = ex.toString();
                }
                check("read idle timeout raised", e3 != null && (e3.contains("SocketTimeout") || e3.contains("timed out")));
            }
        } finally {
            stall.close();
        }
    }

    // ------------------------------------------------------------- 取消

    private static void cancelRules() throws Exception {
        section("cancel");
        TestServer stall = TestServer.rawThenStall("HTTP/1.1 200 OK\r\nContent-Length: 100000\r\n\r\nxy");
        UpstreamTransport.Options o = loopbackOptions();
        o.readIdleTimeoutMs = 30000;
        AtomicReference<String> error = new AtomicReference<>();
        CountDownLatch done = new CountDownLatch(1);
        Thread reader = new Thread(() -> {
            try (UpstreamTransport.Response resp = UpstreamTransport.get(
                    "http://127.0.0.1:" + stall.port() + "/", null, o)) {
                readAll(resp.body);
                error.set("no-error");
            } catch (Exception e) {
                error.set(e.getMessage());
            } finally {
                done.countDown();
            }
        }, "reader");
        reader.start();
        Thread.sleep(400);
        o.cancelled.set(true);
        boolean finished = done.await(3, TimeUnit.SECONDS);
        check("cancelled read returns promptly", finished);
        check("cancel surfaced as cancelled/closed", error.get() != null && !error.get().equals("no-error"));
        stall.close();

        // 客户端提前关闭响应：服务端应看到 EOF，不残留线程
        TestServer big = TestServer.fixedLength(200, 256 * 1024);
        try {
            UpstreamTransport.Response resp = UpstreamTransport.get(
                    "http://127.0.0.1:" + big.port() + "/", null, loopbackOptions());
            resp.body.read();
            resp.close();
            check("server saw client close", big.awaitClientClose(3000));
        } finally {
            big.close();
        }
    }

    // ------------------------------------------------------------- TLS

    private static void tlsRules() throws Exception {
        section("TLS");
        Path dir = Files.createTempDirectory("b0tls");
        File ks = dir.resolve("server.p12").toFile();
        File ts = dir.resolve("trust.p12").toFile();
        try {
            if (!keytool(ks, "localhost", "b0pass")) {
                skip("keytool unavailable, TLS cases skipped");
                return;
            }
            if (!exportTrust(ks, ts, "b0pass")) {
                skip("keytool export unavailable, TLS cases skipped");
                return;
            }
            SSLContext serverCtx = serverContext(ks, "b0pass");
            SSLContext clientCtx = clientContext(ts, "b0pass");

            // 正确主机名：通过
            TestServer tls = TestServer.tls(serverCtx, 200, "secure");
            try {
                UpstreamTransport.Options o = loopbackOptions();
                o.sslContext = clientCtx;
                try (UpstreamTransport.Response resp = UpstreamTransport.get(
                        "https://localhost:" + tls.port() + "/x", null, o)) {
                    eq("TLS status", 200, resp.status);
                    eq("TLS body", "secure", readAll(resp.body));
                    check("TLS flag set", resp.tls);
                    eq("TLS peer", "127.0.0.1", resp.peer.getHostAddress());
                }
            } finally {
                tls.close();
            }

            // 未信任证书：默认 SSLContext 必须失败（不可关闭校验）
            TestServer untrusted = TestServer.tls(serverCtx, 200, "x");
            try {
                String err = null;
                try {
                    UpstreamTransport.get("https://localhost:" + untrusted.port() + "/", null, loopbackOptions());
                } catch (Exception e) {
                    err = e.toString();
                }
                check("untrusted TLS rejected by default context", err != null);
            } finally {
                untrusted.close();
            }

            // 主机名不匹配：证书 CN=localhost，却用 127.0.0.1 访问 → 主机名校验必须失败
            TestServer mismatch = TestServer.tls(serverCtx, 200, "x");
            try {
                UpstreamTransport.Options o = loopbackOptions();
                o.sslContext = clientCtx;
                String err = null;
                try {
                    UpstreamTransport.get("https://127.0.0.1:" + mismatch.port() + "/", null, o);
                } catch (Exception e) {
                    err = e.toString();
                }
                check("hostname verification enforced", err != null);
            } finally {
                mismatch.close();
            }
        } finally {
            deleteDir(dir);
        }
    }

    // ------------------------------------------------------------- 公网真实链路

    /**
     * 真实 DNS + 真实 TCP + 真实 TLS 的公网请求。
     *
     * <p>与本地用例的区别：这里 allowLoopbackForTest=false，走的是
     * {@link ProxySecurity#resolveChecked(String)} + 钉住的 IP 连接，能证明
     * 「校验通过的 IP 就是实际连接的 IP」在公网链路上同样成立。
     */
    private static void publicNetworkRules() {
        section("public network (real DNS/TCP/TLS)");
        UpstreamTransport.Options o = new UpstreamTransport.Options();
        o.connectTimeoutMs = 8000;
        o.headerTimeoutMs = 12000;
        o.readIdleTimeoutMs = 12000;
        try {
            try (UpstreamTransport.Response resp =
                         UpstreamTransport.get("https://example.com/", null, o)) {
                check("https example.com reachable", resp.status >= 200 && resp.status < 400);
                check("https used TLS", resp.tls);
                String addr = resp.peer.getHostAddress();
                check("peer is public", !addr.startsWith("127.") && !addr.startsWith("10.")
                        && !addr.startsWith("192.168.") && !addr.startsWith("169.254."));
                check("body non-empty", resp.body.read() >= 0);
            }
        } catch (Exception e) {
            skip("public https skipped (offline?): " + e);
        }
        try {
            try (UpstreamTransport.Response resp = UpstreamTransport.get("http://example.com/", null, o)) {
                check("http example.com reachable", resp.status >= 200 && resp.status < 400);
            }
        } catch (Exception e) {
            skip("public http skipped (offline?): " + e);
        }
    }

    // ------------------------------------------------------------- 断言

    private static void section(String name) {
        System.out.println();
        System.out.println("## " + name);
    }

    private static void check(String name, boolean ok) {
        if (ok) {
            passed++;
            System.out.println("  PASS  " + name);
        } else {
            failed++;
            System.out.println("  FAIL  " + name);
        }
    }

    private static void eq(String name, Object expected, Object actual) {
        boolean ok = expected == null ? actual == null : expected.equals(actual);
        if (ok) {
            passed++;
            System.out.println("  PASS  " + name);
        } else {
            failed++;
            System.out.println("  FAIL  " + name + " (expected=" + expected + " actual=" + actual + ")");
        }
    }

    private static void skip(String name) {
        skipped++;
        System.out.println("  SKIP  " + name);
    }

    private static void blocked(String host) {
        String reason = classifyHost(host);
        check("blocked " + host, reason != null);
    }

    private static void allowed(String host) {
        String reason = classifyHost(host);
        check("allowed " + host, reason == null);
    }

    private static String classifyHost(String host) {
        String h = host;
        // 只有 IPv4:port 才去掉端口；IPv6 有多个冒号，不能按第一个冒号切
        int colon = h.indexOf(':');
        if (colon > 0 && colon == h.lastIndexOf(':') && h.indexOf(']') < 0) {
            h = h.substring(0, colon);
        }
        byte[] b = ProxySecurity.literalBytes(h);
        return b == null ? "not-a-literal" : ProxySecurity.classify(b);
    }

    private static void blockedUrl(String url) {
        String reason = ProxySecurity.validateUpstream(url);
        check("blocked url " + url, reason != null);
    }

    private static void allowedUrl(String url) {
        String reason = ProxySecurity.validateUpstream(url);
        check("allowed url " + url, reason == null);
    }

    private static String expectResolveBlocked(String url) {
        try {
            ProxySecurity.resolveChecked(url);
            return null;
        } catch (ProxySecurity.UpstreamBlockedException e) {
            return e.getMessage();
        }
    }

    private static UpstreamTransport.Options loopbackOptions() {
        UpstreamTransport.Options o = new UpstreamTransport.Options();
        o.allowLoopbackForTest = true;
        o.connectTimeoutMs = 2000;
        o.headerTimeoutMs = 3000;
        o.readIdleTimeoutMs = 3000;
        return o;
    }

    private static String readAll(InputStream in) throws IOException {
        return new String(readAllBytes(in), StandardCharsets.UTF_8);
    }

    private static byte[] readAllBytes(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        return out.toByteArray();
    }

    // ------------------------------------------------------------- TLS 工具

    private static boolean keytool(File out, String cn, String pass) {
        try {
            Process p = new ProcessBuilder("keytool", "-genkeypair", "-alias", "srv", "-keyalg", "RSA",
                    "-keysize", "2048", "-validity", "3", "-dname", "CN=" + cn,
                    "-storetype", "PKCS12", "-keystore", out.getAbsolutePath(),
                    "-storepass", pass, "-keypass", pass)
                    .redirectErrorStream(true).start();
            return p.waitFor(60, TimeUnit.SECONDS) && p.exitValue() == 0;
        } catch (Exception e) {
            return false;
        }
    }

    private static boolean exportTrust(File ks, File ts, String pass) {
        try {
            Process p = new ProcessBuilder("keytool", "-exportcert", "-alias", "srv",
                    "-keystore", ks.getAbsolutePath(), "-storepass", pass, "-rfc",
                    "-file", ts.getAbsolutePath() + ".pem")
                    .redirectErrorStream(true).start();
            if (!p.waitFor(60, TimeUnit.SECONDS) || p.exitValue() != 0) return false;
            Process p2 = new ProcessBuilder("keytool", "-importcert", "-noprompt", "-alias", "srv",
                    "-file", ts.getAbsolutePath() + ".pem", "-storetype", "PKCS12",
                    "-keystore", ts.getAbsolutePath(), "-storepass", pass, "-keypass", pass)
                    .redirectErrorStream(true).start();
            return p2.waitFor(60, TimeUnit.SECONDS) && p2.exitValue() == 0;
        } catch (Exception e) {
            return false;
        }
    }

    private static SSLContext serverContext(File ks, String pass) throws Exception {
        KeyStore store = KeyStore.getInstance("PKCS12");
        try (InputStream in = Files.newInputStream(ks.toPath())) {
            store.load(in, pass.toCharArray());
        }
        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(store, pass.toCharArray());
        SSLContext ctx = SSLContext.getInstance("TLS");
        ctx.init(kmf.getKeyManagers(), null, null);
        return ctx;
    }

    private static SSLContext clientContext(File ts, String pass) throws Exception {
        KeyStore store = KeyStore.getInstance("PKCS12");
        try (InputStream in = Files.newInputStream(ts.toPath())) {
            store.load(in, pass.toCharArray());
        }
        javax.net.ssl.TrustManagerFactory tmf =
                javax.net.ssl.TrustManagerFactory.getInstance(javax.net.ssl.TrustManagerFactory.getDefaultAlgorithm());
        tmf.init(store);
        SSLContext ctx = SSLContext.getInstance("TLS");
        ctx.init(null, tmf.getTrustManagers(), null);
        return ctx;
    }

    private static void deleteDir(Path dir) {
        try {
            Files.walk(dir).sorted((a, b) -> b.getNameCount() - a.getNameCount())
                    .forEach(p -> {
                        try {
                            Files.deleteIfExists(p);
                        } catch (IOException ignored) {
                        }
                    });
        } catch (IOException ignored) {
        }
    }

    // ------------------------------------------------------------- 本地服务器

    static final class TestServer implements AutoCloseable {
        private final ServerSocket server;
        private final Thread thread;
        private final List<String> requests = new ArrayList<>();
        private volatile boolean clientClosed;

        private TestServer(ServerSocket server) {
            this.server = server;
            this.thread = new Thread(this::serveLoop, "test-server-" + server.getLocalPort());
            this.thread.setDaemon(true);
            this.thread.start();
        }

        int port() {
            return server.getLocalPort();
        }

        String lastRequest() {
            synchronized (requests) {
                return requests.isEmpty() ? "" : requests.get(requests.size() - 1);
            }
        }

        boolean awaitClientClose(long ms) throws InterruptedException {
            long deadline = System.currentTimeMillis() + ms;
            while (System.currentTimeMillis() < deadline) {
                if (clientClosed) return true;
                Thread.sleep(20);
            }
            return clientClosed;
        }

        private void serveLoop() {
            while (!server.isClosed()) {
                try {
                    Socket s = server.accept();
                    String req = readRequest(s);
                    synchronized (requests) {
                        requests.add(req);
                    }
                    handle(s, req);
                } catch (IOException e) {
                    return;
                }
            }
        }

        private void handle(Socket s, String req) throws IOException {
            if (handler != null) {
                handler.handle(s, req);
                return;
            }
            if (rawBytes != null) {
                OutputStream out = s.getOutputStream();
                out.write(rawBytes);
                out.flush();
                s.close();
            }
        }

        private static String readRequest(Socket s) throws IOException {
            InputStream in = s.getInputStream();
            ByteArrayOutputStream buf = new ByteArrayOutputStream();
            int c;
            while ((c = in.read()) >= 0) {
                buf.write(c);
                int n = buf.size();
                if (n >= 4 && buf.toString(StandardCharsets.ISO_8859_1).endsWith("\r\n\r\n")) break;
            }
            return buf.toString(StandardCharsets.ISO_8859_1);
        }

        @FunctionalInterface
        interface Handler {
            void handle(Socket s, String request) throws IOException;
        }

        private Handler handler;
        private byte[] rawBytes;

        private static byte[] bytes(String text) {
            return text.getBytes(StandardCharsets.ISO_8859_1);
        }

        static TestServer http(int status, String body) {
            TestServer s = create();
            s.rawBytes = bytes("HTTP/1.1 " + status + " OK\r\nContent-Type: text/plain\r\n"
                    + "Content-Length: " + body.getBytes(StandardCharsets.UTF_8).length + "\r\n\r\n" + body);
            return s;
        }

        static TestServer raw(String response) {
            TestServer s = create();
            s.rawBytes = bytes(response);
            return s;
        }

        static TestServer rawLater(java.util.function.Supplier<String> supplier) {
            TestServer s = create();
            s.handler = (sock, req) -> {
                byte[] b = bytes(supplier.get());
                sock.getOutputStream().write(b);
                sock.getOutputStream().flush();
                sock.close();
            };
            return s;
        }

        static TestServer echoHeaders() {
            TestServer s = create();
            s.handler = (sock, req) -> {
                byte[] body = req.getBytes(StandardCharsets.UTF_8);
                String resp = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: " + body.length + "\r\n\r\n";
                OutputStream out = sock.getOutputStream();
                out.write(bytes(resp));
                out.write(body);
                out.flush();
                sock.close();
            };
            return s;
        }

        static TestServer fixedLength(int status, int size) {
            TestServer s = create();
            s.handler = (sock, req) -> {
                OutputStream out = sock.getOutputStream();
                out.write(bytes("HTTP/1.1 " + status + " OK\r\nContent-Type: application/octet-stream\r\n"
                        + "Content-Length: " + size + "\r\n\r\n"));
                byte[] chunk = new byte[4096];
                int left = size;
                while (left > 0) {
                    int n = Math.min(left, chunk.length);
                    try {
                        out.write(chunk, 0, n);
                        out.flush();
                    } catch (IOException e) {
                        s.clientClosed = true;
                        return;
                    }
                    left -= n;
                    try {
                        Thread.sleep(2);
                    } catch (InterruptedException ignored) {
                    }
                }
                sock.close();
            };
            return s;
        }

        static TestServer silent() {
            TestServer s = create();
            s.handler = (sock, req) -> {
                try {
                    Thread.sleep(5000);
                } catch (InterruptedException ignored) {
                }
                sock.close();
            };
            return s;
        }

        static TestServer rawThenStall(String head) {
            TestServer s = create();
            s.handler = (sock, req) -> {
                OutputStream out = sock.getOutputStream();
                out.write(bytes(head));
                out.flush();
                try {
                    Thread.sleep(8000);
                } catch (InterruptedException ignored) {
                }
                sock.close();
            };
            return s;
        }

        static TestServer tls(SSLContext ctx, int status, String body) throws IOException {
            SSLServerSocket ss = (SSLServerSocket) ctx.getServerSocketFactory()
                    .createServerSocket(0, 8, InetAddress.getByName("127.0.0.1"));
            TestServer s = new TestServer(ss);
            s.rawBytes = bytes("HTTP/1.1 " + status + " OK\r\nContent-Length: " + body.length() + "\r\n\r\n" + body);
            return s;
        }

        private static TestServer create() {
            try {
                ServerSocket ss = new ServerSocket(0, 16, InetAddress.getByName("127.0.0.1"));
                return new TestServer(ss);
            } catch (IOException e) {
                throw new IllegalStateException(e);
            }
        }

        @Override
        public void close() {
            try {
                server.close();
            } catch (IOException ignored) {
            }
            thread.interrupt();
        }
    }
}

