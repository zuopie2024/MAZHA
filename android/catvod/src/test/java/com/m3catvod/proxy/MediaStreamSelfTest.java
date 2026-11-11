package com.m3catvod.proxy;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.atomic.AtomicLong;
import java.util.zip.GZIPOutputStream;

/**
 * Batch B2-2a 流式传输自检：纯 JDK、真实 socket、本地上游 MiniServer。
 *
 * <p>覆盖 T01–T20：小/大分片、206/416/200 回退、短读、chunked 重定界、gzip 重发、
 * br 拒绝、html 拒绝、递归拦截、跨 Host 敏感头、私网拦截、HEAD、客户端断开、
 * 写停滞解除、池隔离、停止回收。
 */
public final class MediaStreamSelfTest {

    private static int passed;
    private static int failed;

    public static void main(String[] args) throws Exception {
        MediaStreamProxy.setAllowLoopbackForTest(true);
        HlsProxy.setAllowLoopbackForTest(true);
        ProxyServer.setWriteStallMsForTest(2000);

        Srv upstream = new Srv();
        upstream.start();
        try {
            smallSegment(upstream);
            largeSegmentStreamed(upstream);
            rangeHonored(upstream);
            rangeIgnored(upstream);
            rangeNotSatisfiable(upstream);
            multiRangeIgnored(upstream);
            chunkedReframed(upstream);
            shortReadDetected(upstream);
            gzipRangeRetried(upstream);
            brotliRejected(upstream);
            htmlRejected(upstream);
            recursiveRejected(upstream);
            crossHostCookieTrimmed(upstream);
            sameHostCookieKept(upstream);
            privateTargetBlocked(upstream);
            headHasNoBody(upstream);
            clientAbortReleases(upstream);
            writeStallReleased(upstream);
            manifestSurvivesMediaLoad(upstream);
            stopReleasesAll(upstream);
        } finally {
            upstream.stop();
        }

        System.out.println("----");
        System.out.println(failed == 0
                ? "all " + passed + " assertions passed"
                : failed + " assertion(s) failed, " + passed + " passed");
        if (failed != 0) System.exit(1);
    }

    // ------------------------------------------------------------ T01
    private static void smallSegment(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/ts?size=4096")));
            eq("T01 status", 200, r.status);
            eq("T01 content-type", "video/mp2t", r.header("content-type"));
            eq("T01 content-length", "4096", r.header("content-length"));
            check("T01 payload", same(pattern(4096), r.body));
            check("T01 no transfer-encoding", r.header("transfer-encoding") == null);
            eq("T01 streams", 0, waitIdle(h, 2000));
            eq("T01 connections", 0, waitConnections(h, 2000));
        }
    }

    // ------------------------------------------------------------ T02
    private static void largeSegmentStreamed(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            final int size = 60 * 1024 * 1024;
            System.gc();
            final long base = used();
            final AtomicLong peak = new AtomicLong(base);
            Thread sampler = new Thread(() -> {
                while (!Thread.currentThread().isInterrupted()) {
                    long now = used();
                    if (now > peak.get()) peak.set(now);
                    try {
                        Thread.sleep(15);
                    } catch (InterruptedException e) {
                        return;
                    }
                }
            });
            sampler.setDaemon(true);
            sampler.start();
            final AtomicLong received = new AtomicLong();
            Reply r = h.stream("/proxy?do=segment&url=" + enc(up.url("/ts?size=" + size)),
                    n -> received.addAndGet(n));
            sampler.interrupt();
            sampler.join(500);
            long delta = Math.max(0, peak.get() - base);
            eq("T02 status", 200, r.status);
            eq("T02 declared", String.valueOf(size), r.header("content-length"));
            eq("T02 received", (long) size, received.get());
            System.out.println("T02 heap delta = " + (delta / 1024) + " KiB");
            check("T02 heap delta < 8 MiB", delta < 8L * 1024 * 1024);
        }
    }

    // ------------------------------------------------------------ T03
    private static void rangeHonored(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Map<String, String> heads = new LinkedHashMap<>();
            heads.put("Range", "bytes=100000-100999");
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/range?size=851452")), heads);
            eq("T03 status", 206, r.status);
            eq("T03 content-range", "bytes 100000-100999/851452", r.header("content-range"));
            eq("T03 content-length", "1000", r.header("content-length"));
            eq("T03 bytes", 1000, r.body.length);
            check("T03 first byte", r.body[0] == pat(100000));
            check("T03 last byte", r.body[999] == pat(100999));
        }
    }

    // ------------------------------------------------------------ T04
    private static void rangeIgnored(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Map<String, String> heads = new LinkedHashMap<>();
            heads.put("Range", "bytes=2048-");
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/norange?size=4096")), heads);
            eq("T04 status", 200, r.status);
            eq("T04 full length", "4096", r.header("content-length"));
            check("T04 no content-range", r.header("content-range") == null);
            eq("T04 bytes", 4096, r.body.length);
        }
    }

    // ------------------------------------------------------------ T05
    private static void rangeNotSatisfiable(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Map<String, String> heads = new LinkedHashMap<>();
            heads.put("Range", "bytes=999999-1000000");
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/range416?size=4096")), heads);
            eq("T05 status", 416, r.status);
            check("T05 not 200", r.status != 200);
        }
    }

    // ------------------------------------------------------------ T06
    private static void multiRangeIgnored(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Map<String, String> heads = new LinkedHashMap<>();
            heads.put("Range", "bytes=0-1,5-6");
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/range?size=4096")), heads);
            eq("T06 falls back to 200", 200, r.status);
            eq("T06 full body", 4096, r.body.length);
        }
    }

    // ------------------------------------------------------------ T07
    private static void chunkedReframed(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/chunked?size=5000")));
            eq("T07 status", 200, r.status);
            check("T07 no downstream TE", r.header("transfer-encoding") == null);
            check("T07 no CL (EOF framing)", r.header("content-length") == null);
            eq("T07 bytes", 5000, r.body.length);
            check("T07 payload", same(pattern(5000), r.body));
        }
    }

    // ------------------------------------------------------------ T08
    private static void shortReadDetected(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/short?declared=4096&actual=1000")));
            eq("T08 status", 200, r.status);
            eq("T08 declared", "4096", r.header("content-length"));
            check("T08 truncated (" + r.body.length + " < 4096)", r.body.length < 4096);
        }
    }

    // ------------------------------------------------------------ T09
    private static void gzipRangeRetried(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            int before = up.count("/gzip");
            Map<String, String> heads = new LinkedHashMap<>();
            heads.put("Range", "bytes=0-99");
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/gzip?size=3000")), heads);
            eq("T09 status", 200, r.status);
            check("T09 no content-encoding", r.header("content-encoding") == null);
            check("T09 no content-range", r.header("content-range") == null);
            check("T09 no CL", r.header("content-length") == null);
            eq("T09 decoded bytes", 3000, r.body.length);
            check("T09 decoded payload", same(pattern(3000), r.body));
            check("T09 two upstream hits", up.count("/gzip") - before == 2);
            check("T09 retry carried no Range", up.lastRange("/gzip") == null);
        }
    }

    // ------------------------------------------------------------ T10
    private static void brotliRejected(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            eq("T10 br -> 502", 502, h.get("/proxy?do=segment&url=" + enc(up.url("/br?size=100"))).status);
        }
    }

    // ------------------------------------------------------------ T11
    private static void htmlRejected(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/html")));
            eq("T11 html -> 502", 502, r.status);
            check("T11 no html body", !r.text().contains("<html>"));
        }
    }

    // ------------------------------------------------------------ T12
    private static void recursiveRejected(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            String inner = "http://127.0.0.1:" + h.runtime.port() + "/proxy?do=segment&url=x";
            Reply r = h.get("/proxy?do=segment&url=" + enc(inner));
            eq("T12 recursive -> 400", 400, r.status);
            check("T12 message", r.text().contains("recursive"));
        }
    }

    // ------------------------------------------------------------ T13
    private static void crossHostCookieTrimmed(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            String headers = "Referer: https://other.example.com/list\nCookie: sid=secret\nUser-Agent: M3Test/1.0";
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/echo"))
                    + "&h=" + enc(headers));
            eq("T13 status", 200, r.status);
            check("T13 ua kept", r.text().contains("M3Test/1.0"));
            check("T13 cookie dropped", !r.text().contains("sid=secret"));
        }
    }

    // ------------------------------------------------------------ T14
    private static void sameHostCookieKept(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            String headers = "Referer: " + up.url("/page") + "\nCookie: sid=keep";
            Reply r = h.get("/proxy?do=segment&url=" + enc(up.url("/echo"))
                    + "&h=" + enc(headers));
            eq("T14 status", 200, r.status);
            check("T14 cookie kept", r.text().contains("sid=keep"));
        }
    }

    // ------------------------------------------------------------ T15
    private static void privateTargetBlocked(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Reply r = h.get("/proxy?do=segment&url="
                    + enc("http://169.254.169.254/latest/meta-data/"));
            eq("T15 metadata -> 403", 403, r.status);
        }
    }

    // ------------------------------------------------------------ T16
    private static void headHasNoBody(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Reply r = h.raw("HEAD /proxy?do=segment&url=" + enc(up.url("/ts?size=2048"))
                    + " HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n");
            eq("T16 status", 200, r.status);
            eq("T16 declared", "2048", r.header("content-length"));
            eq("T16 body empty", 0, r.body.length);
        }
    }

    // ------------------------------------------------------------ T17
    private static void clientAbortReleases(Srv up) throws Exception {
        try (Harness h = new Harness()) {
            Socket socket = h.open();
            OutputStream out = socket.getOutputStream();
            out.write(("GET /proxy?do=segment&url="
                    + enc(up.url("/slow?size=8000000&ms=20")) + " HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8));
            out.flush();
            InputStream in = socket.getInputStream();
            byte[] probe = new byte[2048];
            in.read(probe);
            socket.close();
            eq("T17 stream released", 0, waitIdle(h, 6000));
            eq("T17 connection released", 0, h.runtime.activeConnections());
        }
    }

    // ------------------------------------------------------------ T18
    private static void writeStallReleased(Srv up) throws Exception {
        ProxyServer.setWriteStallMsForTest(800);
        try (Harness h = new Harness()) {
            Socket socket = h.open();
            socket.setReceiveBufferSize(4096);
            OutputStream out = socket.getOutputStream();
            out.write(("GET /proxy?do=segment&url="
                    + enc(up.url("/ts?size=" + (60 * 1024 * 1024))) + " HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8));
            out.flush();
            long started = System.currentTimeMillis();
            int left = waitIdle(h, 20000);
            long cost = System.currentTimeMillis() - started;
            eq("T18 stalled stream released", 0, left);
            check("T18 released in " + cost + "ms (<15000)", cost < 15000);
            socket.close();
        } finally {
            ProxyServer.setWriteStallMsForTest(2000);
        }
    }

    // ------------------------------------------------------------ T19
    private static void manifestSurvivesMediaLoad(Srv up) throws Exception {
        ProxyServer.setWriteStallMsForTest(60000);
        try (Harness h = new Harness()) {
            List<Socket> held = new ArrayList<>();
            try {
                for (int i = 0; i < 20; i++) {
                    Socket socket = h.open();
                    socket.setReceiveBufferSize(2048);
                    OutputStream out = socket.getOutputStream();
                    out.write(("GET /proxy?do=segment&url="
                            + enc(up.url("/slow?size=40000000&ms=150")) + " HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
                            .getBytes(StandardCharsets.UTF_8));
                    out.flush();
                    held.add(socket);
                }
                Thread.sleep(900);
                check("T19 media in flight", h.runtime.activeStreams() > 0);
                long started = System.currentTimeMillis();
                Reply r = h.get("/proxy?do=m3u8&url=" + enc(up.url("/playlist")));
                long cost = System.currentTimeMillis() - started;
                eq("T19 manifest status", 200, r.status);
                check("T19 manifest served in " + cost + "ms (<3000)", cost < 3000);
            } finally {
                for (Socket s : held) {
                    try {
                        s.close();
                    } catch (IOException ignored) {
                    }
                }
            }
            eq("T19 media released", 0, waitIdle(h, 10000));
        } finally {
            ProxyServer.setWriteStallMsForTest(2000);
        }
    }

    // ------------------------------------------------------------ T20
    private static void stopReleasesAll(Srv up) throws Exception {
        Harness h = new Harness();
        int port = h.runtime.port();
        Socket socket = h.open();
        OutputStream out = socket.getOutputStream();
        out.write(("GET /proxy?do=segment&url="
                + enc(up.url("/slow?size=40000000&ms=100")) + " HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
                .getBytes(StandardCharsets.UTF_8));
        out.flush();
        Thread.sleep(600);
        h.runtime.stop();
        eq("T20 streams", 0, waitIdle(h, 6000));
        eq("T20 connections", 0, h.runtime.activeConnections());
        eq("T20 watchdogs", 0, waitWatchdogs(h, 4000));
        check("T20 port closed", !canConnect(port));
        try {
            socket.close();
        } catch (IOException ignored) {
        }
    }

    // ------------------------------------------------------------ helpers
    private static int waitIdle(Harness h, long ms) throws InterruptedException {
        long deadline = System.currentTimeMillis() + ms;
        while (System.currentTimeMillis() < deadline && h.runtime.activeStreams() > 0) {
            Thread.sleep(50);
        }
        return h.runtime.activeStreams();
    }

    private static int waitWatchdogs(Harness h, long ms) throws InterruptedException {
        long deadline = System.currentTimeMillis() + ms;
        while (System.currentTimeMillis() < deadline && h.runtime.activeWatchdogs() > 0) {
            Thread.sleep(50);
        }
        return h.runtime.activeWatchdogs();
    }

    private static int waitConnections(Harness h, long ms) throws InterruptedException {
        long deadline = System.currentTimeMillis() + ms;
        while (System.currentTimeMillis() < deadline && h.runtime.activeConnections() > 0) {
            Thread.sleep(50);
        }
        return h.runtime.activeConnections();
    }

    private static boolean canConnect(int port) {
        try (Socket s = new Socket()) {
            s.connect(new InetSocketAddress("127.0.0.1", port), 300);
            return true;
        } catch (IOException e) {
            return false;
        }
    }

    private static String enc(String value) {
        return ProxyUrls.encode(value);
    }

    private static byte pat(long index) {
        return (byte) (index % 251);
    }

    private static byte[] pattern(int size) {
        byte[] out = new byte[size];
        for (int i = 0; i < size; i++) out[i] = pat(i);
        return out;
    }

    private static boolean same(byte[] a, byte[] b) {
        return java.util.Arrays.equals(a, b);
    }

    private static long used() {
        Runtime rt = Runtime.getRuntime();
        return rt.totalMemory() - rt.freeMemory();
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

    // ------------------------------------------------------------ harness
    static final class Harness implements AutoCloseable {
        final ProxyRuntime runtime;

        Harness() {
            runtime = new ProxyRuntime("127.0.0.1", "media-selftest", line -> { });
            check("harness start", runtime.start(0));
        }

        Socket open() throws IOException {
            Socket socket = new Socket();
            socket.connect(new InetSocketAddress("127.0.0.1", runtime.port()), 1500);
            socket.setSoTimeout(30000);
            return socket;
        }

        Reply get(String path) throws IOException {
            return get(path, new LinkedHashMap<>());
        }

        Reply get(String path, Map<String, String> headers) throws IOException {
            return raw(request("GET", path, headers), null);
        }

        Reply stream(String path, Counter counter) throws IOException {
            return raw(request("GET", path, new LinkedHashMap<>()), counter);
        }

        Reply raw(String request) throws IOException {
            return raw(request, null);
        }

        private Reply raw(String request, Counter counter) throws IOException {
            Reply reply = new Reply();
            try (Socket socket = open()) {
                OutputStream out = socket.getOutputStream();
                out.write(request.getBytes(StandardCharsets.UTF_8));
                out.flush();
                readReply(socket.getInputStream(), reply, counter);
            }
            return reply;
        }

        private static String request(String method, String path, Map<String, String> headers) {
            StringBuilder sb = new StringBuilder();
            sb.append(method).append(' ').append(path).append(" HTTP/1.1\r\nHost: 127.0.0.1\r\n");
            for (Map.Entry<String, String> e : headers.entrySet()) {
                sb.append(e.getKey()).append(": ").append(e.getValue()).append("\r\n");
            }
            sb.append("\r\n");
            return sb.toString();
        }

        private static void readReply(InputStream in, Reply reply, Counter counter) throws IOException {
            ByteArrayOutputStream head = new ByteArrayOutputStream();
            int p3 = -1, p2 = -1, p1 = -1, c;
            while ((c = in.read()) >= 0) {
                head.write(c);
                if (p3 == '\r' && p2 == '\n' && p1 == '\r' && c == '\n') break;
                p3 = p2;
                p2 = p1;
                p1 = c;
            }
            String headText = head.toString("UTF-8");
            String[] lines = headText.split("\r\n");
            if (lines.length > 0) {
                String[] parts = lines[0].split(" ");
                if (parts.length >= 2) {
                    try {
                        reply.status = Integer.parseInt(parts[1].trim());
                    } catch (NumberFormatException ignored) {
                    }
                }
            }
            for (int i = 1; i < lines.length; i++) {
                int colon = lines[i].indexOf(':');
                if (colon <= 0) continue;
                reply.headers.put(lines[i].substring(0, colon).trim().toLowerCase(Locale.ROOT),
                        lines[i].substring(colon + 1).trim());
            }
            long declared = -1;
            String cl = reply.headers.get("content-length");
            if (cl != null) {
                try {
                    declared = Long.parseLong(cl);
                } catch (NumberFormatException ignored) {
                }
            }
            ByteArrayOutputStream body = counter == null ? new ByteArrayOutputStream() : null;
            byte[] buf = new byte[64 * 1024];
            long total = 0;
            while (true) {
                if (declared >= 0 && total >= declared) break;
                int want = buf.length;
                if (declared >= 0) want = (int) Math.min(want, declared - total);
                int n = in.read(buf, 0, want);
                if (n < 0) break;
                total += n;
                if (counter != null) counter.add(n);
                else body.write(buf, 0, n);
            }
            if (body != null) reply.body = body.toByteArray();
        }

        @Override
        public void close() {
            runtime.stop();
        }
    }

    interface Counter {
        void add(int n);
    }

    static final class Reply {
        int status;
        final Map<String, String> headers = new LinkedHashMap<>();
        byte[] body = new byte[0];

        String header(String name) {
            return headers.get(name.toLowerCase(Locale.ROOT));
        }

        String text() {
            return new String(body, StandardCharsets.UTF_8);
        }
    }

    // ------------------------------------------------------------ upstream
    static final class Srv {
        private static final byte[] CHUNK = new byte[32 * 1024];
        private final ServerSocket server;
        private final List<Req> requests = new ArrayList<>();

        Srv() throws IOException {
            server = new ServerSocket();
            server.setReuseAddress(true);
            server.bind(new InetSocketAddress("127.0.0.1", 0), 64);
        }

        void start() {
            Thread t = new Thread(() -> {
                while (!server.isClosed()) {
                    try {
                        Socket socket = server.accept();
                        Thread w = new Thread(() -> serve(socket), "mini-upstream");
                        w.setDaemon(true);
                        w.start();
                    } catch (IOException e) {
                        return;
                    }
                }
            }, "mini-accept");
            t.setDaemon(true);
            t.start();
        }

        void stop() {
            try {
                server.close();
            } catch (IOException ignored) {
            }
        }

        String url(String path) {
            return "http://127.0.0.1:" + server.getLocalPort() + path;
        }

        synchronized int count(String path) {
            int n = 0;
            for (Req r : requests) if (r.path.equals(path)) n++;
            return n;
        }

        synchronized String lastRange(String path) {
            for (int i = requests.size() - 1; i >= 0; i--) {
                if (requests.get(i).path.equals(path)) return requests.get(i).range;
            }
            return null;
        }

        private void serve(Socket socket) {
            try (Socket s = socket) {
                InputStream in = s.getInputStream();
                String line = readLine(in);
                if (line == null) return;
                String target = line.split(" ")[1];
                Req req = new Req(target);
                String header;
                while ((header = readLine(in)) != null && !header.isEmpty()) {
                    int colon = header.indexOf(':');
                    if (colon <= 0) continue;
                    String name = header.substring(0, colon).trim().toLowerCase(Locale.ROOT);
                    String value = header.substring(colon + 1).trim();
                    if ("range".equals(name)) req.range = value;
                    else if ("cookie".equals(name)) req.cookie = value;
                    else if ("user-agent".equals(name)) req.ua = value;
                }
                synchronized (this) {
                    requests.add(req);
                }
                OutputStream out = s.getOutputStream();
                String base = req.path;
                Map<String, String> q = query(target);
                if ("/ts".equals(base)) fixed(out, num(q, "size", 1024));
                else if ("/chunked".equals(base)) chunked(out, num(q, "size", 1024));
                else if ("/short".equals(base)) shortBody(out, num(q, "declared", 4096), num(q, "actual", 1000));
                else if ("/range".equals(base)) ranged(out, num(q, "size", 4096), req.range);
                else if ("/norange".equals(base)) fixed(out, num(q, "size", 4096));
                else if ("/range416".equals(base)) notSatisfiable(out, num(q, "size", 4096));
                else if ("/gzip".equals(base)) gzip(out, num(q, "size", 3000));
                else if ("/br".equals(base)) encoded(out, num(q, "size", 100), "br");
                else if ("/html".equals(base)) html(out);
                else if ("/echo".equals(base)) echo(out, req);
                else if ("/playlist".equals(base)) playlist(out);
                else if ("/slow".equals(base)) slow(out, num(q, "size", 1000000), num(q, "ms", 50));
                else notFound(out);
                out.flush();
            } catch (IOException ignored) {
            }
        }

        private void fixed(OutputStream out, int size) throws IOException {
            head(out, 200, "video/mp2t", size, false);
            writePattern(out, 0, size);
        }

        private void ranged(OutputStream out, int size, String range) throws IOException {
            if (range == null) {
                fixed(out, size);
                return;
            }
            String spec = range.trim().toLowerCase(Locale.ROOT).replace("bytes=", "");
            if (spec.indexOf(',') >= 0) {
                fixed(out, size);
                return;
            }
            int dash = spec.indexOf('-');
            long start = Long.parseLong(spec.substring(0, dash).trim());
            long end = spec.substring(dash + 1).trim().isEmpty()
                    ? size - 1 : Long.parseLong(spec.substring(dash + 1).trim());
            if (end >= size) end = size - 1;
            long len = end - start + 1;
            String header = "HTTP/1.1 206 Partial Content\r\nContent-Type: video/mp2t\r\n"
                    + "Content-Range: bytes " + start + "-" + end + "/" + size + "\r\n"
                    + "Content-Length: " + len + "\r\nConnection: close\r\n\r\n";
            out.write(header.getBytes(StandardCharsets.UTF_8));
            writePattern(out, (int) start, (int) len);
        }

        private void notSatisfiable(OutputStream out, int size) throws IOException {
            byte[] body = "range not satisfiable".getBytes(StandardCharsets.UTF_8);
            out.write(("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */" + size
                    + "\r\nContent-Length: " + body.length + "\r\nConnection: close\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8));
            out.write(body);
        }

        private void chunked(OutputStream out, int size) throws IOException {
            out.write(("HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\n"
                    + "Transfer-Encoding: chunked\r\nConnection: close\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8));
            int sent = 0;
            while (sent < size) {
                int n = Math.min(700, size - sent);
                out.write((Integer.toHexString(n) + "\r\n").getBytes(StandardCharsets.UTF_8));
                writePattern(out, sent, n);
                out.write("\r\n".getBytes(StandardCharsets.UTF_8));
                sent += n;
            }
            out.write("0\r\nX-Trailer: done\r\n\r\n".getBytes(StandardCharsets.UTF_8));
        }

        private void shortBody(OutputStream out, int declared, int actual) throws IOException {
            head(out, 200, "video/mp2t", declared, false);
            writePattern(out, 0, actual);
        }

        private void gzip(OutputStream out, int size) throws IOException {
            ByteArrayOutputStream buffer = new ByteArrayOutputStream();
            try (GZIPOutputStream gz = new GZIPOutputStream(buffer)) {
                gz.write(pattern(size));
            }
            byte[] body = buffer.toByteArray();
            out.write(("HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nContent-Encoding: gzip\r\n"
                    + "Content-Length: " + body.length + "\r\nConnection: close\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8));
            out.write(body);
        }

        private void encoded(OutputStream out, int size, String encoding) throws IOException {
            byte[] raw = pattern(size);
            out.write(("HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nContent-Encoding: " + encoding
                    + "\r\nContent-Length: " + raw.length + "\r\nConnection: close\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8));
            out.write(raw);
        }

        private void html(OutputStream out) throws IOException {
            byte[] body = "<html><body>denied</body></html>".getBytes(StandardCharsets.UTF_8);
            out.write(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n"
                    + "Content-Length: " + body.length + "\r\nConnection: close\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8));
            out.write(body);
        }

        private void echo(OutputStream out, Req req) throws IOException {
            byte[] body = ("ua=" + req.ua + "\nref=" + "-\n" + "cookie=" + req.cookie + "\n")
                    .getBytes(StandardCharsets.UTF_8);
            out.write(("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: "
                    + body.length + "\r\nConnection: close\r\n\r\n").getBytes(StandardCharsets.UTF_8));
            out.write(body);
        }

        private void playlist(OutputStream out) throws IOException {
            byte[] body = ("#EXTM3U\n#EXT-X-VERSION:3\n#EXTINF:6.0,\n"
                    + url("/ts?size=1024") + "\n#EXT-X-ENDLIST\n").getBytes(StandardCharsets.UTF_8);
            out.write(("HTTP/1.1 200 OK\r\nContent-Type: application/vnd.apple.mpegurl\r\n"
                    + "Content-Length: " + body.length + "\r\nConnection: close\r\n\r\n")
                    .getBytes(StandardCharsets.UTF_8));
            out.write(body);
        }

        private void slow(OutputStream out, int size, int delayMs) throws IOException {
            head(out, 200, "video/mp2t", size, false);
            int sent = 0;
            while (sent < size) {
                int n = Math.min(8192, size - sent);
                writePattern(out, sent, n);
                out.flush();
                sent += n;
                try {
                    Thread.sleep(delayMs);
                } catch (InterruptedException e) {
                    return;
                }
            }
        }

        private void notFound(OutputStream out) throws IOException {
            byte[] body = "not found".getBytes(StandardCharsets.UTF_8);
            out.write(("HTTP/1.1 404 Not Found\r\nContent-Length: " + body.length
                    + "\r\nConnection: close\r\n\r\n").getBytes(StandardCharsets.UTF_8));
            out.write(body);
        }

        private static void head(OutputStream out, int status, String type, long len, boolean chunked)
                throws IOException {
            String text = "HTTP/1.1 " + status + " OK\r\nContent-Type: " + type + "\r\n"
                    + "Content-Length: " + len + "\r\nConnection: close\r\n\r\n";
            out.write(text.getBytes(StandardCharsets.UTF_8));
        }

        private static void writePattern(OutputStream out, int offset, int len) throws IOException {
            int sent = 0;
            while (sent < len) {
                int n = Math.min(CHUNK.length, len - sent);
                for (int i = 0; i < n; i++) CHUNK[i] = pat(offset + sent + i);
                out.write(CHUNK, 0, n);
                sent += n;
            }
        }

        private static String readLine(InputStream in) throws IOException {
            ByteArrayOutputStream buf = new ByteArrayOutputStream(128);
            int c;
            while ((c = in.read()) >= 0) {
                if (c == '\n') {
                    String s = buf.toString("UTF-8");
                    return s.endsWith("\r") ? s.substring(0, s.length() - 1) : s;
                }
                buf.write(c);
            }
            return buf.size() == 0 ? null : buf.toString("UTF-8");
        }

        private static Map<String, String> query(String target) {
            Map<String, String> out = new LinkedHashMap<>();
            int q = target.indexOf('?');
            if (q < 0) return out;
            for (String pair : target.substring(q + 1).split("&")) {
                int eq = pair.indexOf('=');
                if (eq > 0) out.put(pair.substring(0, eq), pair.substring(eq + 1));
            }
            return out;
        }

        private static int num(Map<String, String> q, String key, int def) {
            try {
                return Integer.parseInt(q.get(key));
            } catch (Exception e) {
                return def;
            }
        }

        static final class Req {
            final String path;
            String range;
            String cookie;
            String ua;

            Req(String target) {
                int q = target.indexOf('?');
                path = q < 0 ? target : target.substring(0, q);
            }
        }
    }
}
