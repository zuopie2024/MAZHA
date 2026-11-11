import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;

/**
 * B2-2-PLAN-R1 只读实验：验证 4 组"设计假设"，不依赖生产代码。
 *
 *  E1 下游 write 阻塞：SO_TIMEOUT 对 write 无效；close() 能真正解除阻塞
 *  E2 慢速但持续读取的下游：progress-watchdog 不误杀
 *  E3 Range：206 / 上游忽略 Range 返回 200 / 416
 *  E4 上游 chunked 解块 + trailer：下游用 Connection: close + 无 Content-Length
 */
public final class TransportSemanticsProbe {

    private static int pass = 0;
    private static int fail = 0;

    public static void main(String[] args) throws Exception {
        e1WriteBlockAndUnblock();
        e2SlowReaderNoFalseKill();
        e3RangeSemantics();
        e4ChunkedDecodeAndReencode();
        System.out.println();
        System.out.println("=== SUMMARY pass=" + pass + " fail=" + fail + " ===");
        if (fail > 0) System.exit(1);
    }

    // ---------------------------------------------------------------- E1
    private static void e1WriteBlockAndUnblock() throws Exception {
        System.out.println("== E1 write blocking / SO_TIMEOUT / close() ==");
        ServerSocket server = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"));
        final AtomicBoolean stop = new AtomicBoolean(false);
        Thread silentServer = new Thread(() -> {
            try (Socket s = server.accept()) {
                // 故意不读：制造下游不消费
                while (!stop.get()) Thread.sleep(50);
            } catch (Exception ignored) {
            }
        });
        silentServer.setDaemon(true);
        silentServer.start();

        Socket client = new Socket("127.0.0.1", server.getLocalPort());
        client.setSendBufferSize(4096);
        client.setSoTimeout(1000); // 只影响 read；本实验要证明它对 write 无效

        final AtomicReference<Throwable> err = new AtomicReference<>();
        final AtomicBoolean blockedAt3s = new AtomicBoolean(false);
        final AtomicLong written = new AtomicLong();
        Thread writer = new Thread(() -> {
            byte[] chunk = new byte[8192];
            try {
                OutputStream out = client.getOutputStream();
                while (written.get() < 32L * 1024 * 1024) {
                    out.write(chunk);
                    written.addAndGet(chunk.length);
                }
            } catch (Throwable t) {
                err.set(t);
            }
        });
        writer.setDaemon(true);
        long t0 = System.currentTimeMillis();
        writer.start();
        writer.join(3000);
        blockedAt3s.set(writer.isAlive());
        long blockedFor = System.currentTimeMillis() - t0;
        check("write blocks when peer never reads", writer.isAlive(),
                "written=" + written.get() + "B after " + blockedFor + "ms");
        check("SO_TIMEOUT=1000 did not abort write (write timeout is not a thing)",
                err.get() == null || !(err.get() instanceof SocketTimeoutException),
                "err=" + (err.get() == null ? "none" : err.get().getClass().getSimpleName()));

        // 看门狗动作：close() 而不是 setSoTimeout
        long closeAt = System.currentTimeMillis();
        client.close();
        writer.join(2000);
        long unblockMs = System.currentTimeMillis() - closeAt;
        check("socket.close() unblocks the blocked write", !writer.isAlive(), "unblocked in " + unblockMs + "ms");
        Throwable e = err.get();
        check("blocked write fails with SocketException after close",
                e != null && e instanceof SocketException, "err=" + (e == null ? "null" : e.toString()));
        System.out.println("   note: written before block=" + written.get() + "B, unblockLatency=" + unblockMs + "ms");
        stop.set(true);
        server.close();
    }

    // ---------------------------------------------------------------- E2
    private static void e2SlowReaderNoFalseKill() throws Exception {
        System.out.println("== E2 slow-but-progressing downstream ==");
        ServerSocket server = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"));
        final AtomicLong serverRead = new AtomicLong();
        Thread slowServer = new Thread(() -> {
            try (Socket s = server.accept(); InputStream in = s.getInputStream()) {
                byte[] buf = new byte[16 * 1024];
                while (true) {
                    int n = in.read(buf);
                    if (n < 0) break;
                    serverRead.addAndGet(n);
                    Thread.sleep(200); // 每 16 KB 停 200 ms：慢，但一直在前进
                }
            } catch (Exception ignored) {
            }
        });
        slowServer.setDaemon(true);
        slowServer.start();

        Socket client = new Socket("127.0.0.1", server.getLocalPort());
        client.setSendBufferSize(16 * 1024);
        OutputStream out = client.getOutputStream();
        final AtomicLong lastProgress = new AtomicLong(System.currentTimeMillis());
        final AtomicBoolean killed = new AtomicBoolean(false);
        final int idleLimitMs = 3000;
        Thread watchdog = new Thread(() -> {
            while (true) {
                try {
                    Thread.sleep(200);
                } catch (InterruptedException ie) {
                    return;
                }
                long idle = System.currentTimeMillis() - lastProgress.get();
                if (idle > idleLimitMs) {
                    killed.set(true);
                    try {
                        client.close();
                    } catch (IOException ignored) {
                    }
                    return;
                }
            }
        });
        watchdog.setDaemon(true);
        watchdog.start();

        long t0 = System.currentTimeMillis();
        byte[] chunk = new byte[4096];
        int total = 0;
        try {
            while (total < 3 * 1024 * 1024) {
                out.write(chunk);
                total += chunk.length;
                lastProgress.set(System.currentTimeMillis());
            }
            out.flush();
        } catch (IOException io) {
            System.out.println("   writer ended: " + io);
        }
        long elapsed = System.currentTimeMillis() - t0;
        check("progress-based watchdog does not kill a slow reader", !killed.get(),
                "elapsed=" + elapsed + "ms total=" + total + "B");
        check("transfer really was longer than a naive 3s fixed timeout", elapsed > 3000,
                "elapsed=" + elapsed + "ms");
        watchdog.interrupt();
        client.close();
        server.close();
        System.out.println("   serverRead=" + serverRead.get() + "B");
    }

    // ---------------------------------------------------------------- E3
    private static void e3RangeSemantics() throws Exception {
        System.out.println("== E3 Range: 206 / ignore-Range-200 / 416 ==");
        final byte[] payload = new byte[200_000];
        for (int i = 0; i < payload.length; i++) payload[i] = (byte) (i * 31 + (i >> 8));

        ServerSocket server = new ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"));
        final AtomicBoolean stop = new AtomicBoolean(false);
        Thread srv = new Thread(() -> {
            while (!stop.get()) {
                try (Socket s = server.accept()) {
                    handleRange(s, payload);
                } catch (Exception ignored) {
                }
            }
        });
        srv.setDaemon(true);
        srv.start();
        int port = server.getLocalPort();

        // A: 偏移 150000..150999，服务端正确支持 Range
        Probe a = fetch(port, "/honor", 150_000, 1_000);
        check("A honor-range: status 206", a.status == 206, "status=" + a.status);
        check("A content-range matches request",
                "bytes 150000-150999/200000".equals(a.header("content-range")), "cr=" + a.header("content-range"));
        check("A body bytes == payload[150000..150999]",
                Arrays.equals(a.body, Arrays.copyOfRange(payload, 150_000, 151_000)), "len=" + a.body.length);

        // B: 上游忽略 Range → 200 全量；客户端按 DefaultHttpDataSource 语义自行 skip
        Probe b = fetch(port, "/ignore", 150_000, 1_000);
        check("B ignore-range: server returns 200", b.status == 200, "status=" + b.status);
        check("B no Content-Range on 200 (must not fake 206)",
                b.header("content-range") == null, "cr=" + b.header("content-range"));
        byte[] afterSkip = Arrays.copyOfRange(b.body, 150_000, 151_000);
        check("B client-side skip yields identical bytes (Media3 contract)",
                Arrays.equals(afterSkip, Arrays.copyOfRange(payload, 150_000, 151_000)), "len=" + afterSkip.length);

        // C: 416（真实上游 nginx 的 416 不带 Content-Range）
        Probe c = fetch(port, "/416", 150_000, 1_000);
        check("C out-of-range: status 416", c.status == 416, "status=" + c.status);
        check("C 416 without Content-Range is detectable (no false EOF)",
                c.status == 416 && c.header("content-range") == null, "cr=" + c.header("content-range"));

        stop.set(true);
        server.close();
    }

    private static void handleRange(Socket s, byte[] payload) throws IOException {
        BufferedReader in = new BufferedReader(new InputStreamReader(s.getInputStream(), StandardCharsets.ISO_8859_1));
        String requestLine = in.readLine();
        if (requestLine == null) return;
        String path = requestLine.split(" ")[1];
        long from = -1, to = -1;
        String line;
        while ((line = in.readLine()) != null && !line.isEmpty()) {
            if (line.toLowerCase(Locale.ROOT).startsWith("range:")) {
                String v = line.substring(6).trim();
                if (v.startsWith("bytes=")) {
                    String spec = v.substring(6);
                    int dash = spec.indexOf('-');
                    from = Long.parseLong(spec.substring(0, dash));
                    to = Long.parseLong(spec.substring(dash + 1));
                }
            }
        }
        OutputStream out = s.getOutputStream();
        if (path.startsWith("/416")) {
            String head = "HTTP/1.1 416 Requested Range Not Satisfiable\r\n"
                    + "Content-Length: " + payload.length + "\r\n"
                    + "Content-Type: video/mp2t\r\nConnection: close\r\n\r\n";
            out.write(head.getBytes(StandardCharsets.ISO_8859_1));
            out.flush();
            return;
        }
        if (path.startsWith("/ignore")) {
            String head = "HTTP/1.1 200 OK\r\nContent-Length: " + payload.length
                    + "\r\nContent-Type: video/mp2t\r\nConnection: close\r\n\r\n";
            out.write(head.getBytes(StandardCharsets.ISO_8859_1));
            out.write(payload);
            out.flush();
            return;
        }
        // /honor
        if (from < 0 || to < from || from >= payload.length) {
            String head = "HTTP/1.1 416 Requested Range Not Satisfiable\r\n"
                    + "Content-Range: bytes */" + payload.length + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            out.write(head.getBytes(StandardCharsets.ISO_8859_1));
            out.flush();
            return;
        }
        int end = (int) Math.min(to, payload.length - 1);
        int len = end - (int) from + 1;
        String head = "HTTP/1.1 206 Partial Content\r\nContent-Length: " + len
                + "\r\nContent-Range: bytes " + from + "-" + end + "/" + payload.length
                + "\r\nContent-Type: video/mp2t\r\nConnection: close\r\n\r\n";
        out.write(head.getBytes(StandardCharsets.ISO_8859_1));
        out.write(payload, (int) from, len);
        out.flush();
    }

    private static final class Probe {
        int status;
        Map<String, String> headers = new HashMap<>();
        byte[] body = new byte[0];

        String header(String k) {
            return headers.get(k);
        }
    }

    private static Probe fetch(int port, String path, long from, int len) throws IOException {
        Socket s = new Socket("127.0.0.1", port);
        s.setSoTimeout(5000);
        String req = "GET " + path + " HTTP/1.1\r\nHost: 127.0.0.1\r\nRange: bytes=" + from + "-" + (from + len - 1)
                + "\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n";
        s.getOutputStream().write(req.getBytes(StandardCharsets.ISO_8859_1));
        s.getOutputStream().flush();
        BufferedInputStream in = new BufferedInputStream(s.getInputStream());
        Probe p = new Probe();
        String statusLine = readAsciiLine(in);
        p.status = Integer.parseInt(statusLine.split(" ")[1]);
        String line;
        while ((line = readAsciiLine(in)) != null && !line.isEmpty()) {
            int c = line.indexOf(':');
            if (c > 0) p.headers.put(line.substring(0, c).trim().toLowerCase(Locale.ROOT), line.substring(c + 1).trim());
        }
        ByteArrayOutputStream body = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) body.write(buf, 0, n);
        p.body = body.toByteArray();
        s.close();
        return p;
    }

    // ---------------------------------------------------------------- E4
    private static void e4ChunkedDecodeAndReencode() throws Exception {
        System.out.println("== E4 upstream chunked -> downstream framing ==");
        final byte[] payload = new byte[1500];
        for (int i = 0; i < payload.length; i++) payload[i] = (byte) (i & 0xFF);

        ServerSocket server = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"));
        Thread srv = new Thread(() -> {
            try (Socket s = server.accept()) {
                BufferedReader in = new BufferedReader(new InputStreamReader(s.getInputStream(), StandardCharsets.ISO_8859_1));
                while (true) {
                    String l = in.readLine();
                    if (l == null || l.isEmpty()) break;
                }
                OutputStream out = s.getOutputStream();
                out.write(("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Type: video/mp2t\r\n"
                        + "Connection: close\r\n\r\n").getBytes(StandardCharsets.ISO_8859_1));
                out.write("3e8\r\n".getBytes(StandardCharsets.ISO_8859_1)); // 1000
                out.write(payload, 0, 1000);
                out.write("\r\n".getBytes(StandardCharsets.ISO_8859_1));
                out.write("1f4\r\n".getBytes(StandardCharsets.ISO_8859_1)); // 500
                out.write(payload, 1000, 500);
                out.write("\r\n0\r\nX-Trailer: b2r1\r\n\r\n".getBytes(StandardCharsets.ISO_8859_1));
                out.flush();
            } catch (Exception ignored) {
            }
        });
        srv.setDaemon(true);
        srv.start();

        Socket s = new Socket("127.0.0.1", server.getLocalPort());
        s.setSoTimeout(5000);
        s.getOutputStream().write("GET /seg.ts HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".getBytes(StandardCharsets.ISO_8859_1));
        BufferedInputStream raw = new BufferedInputStream(s.getInputStream());
        String status = readAsciiLine(raw);
        Map<String, String> h = new HashMap<>();
        String line;
        while ((line = readAsciiLine(raw)) != null && !line.isEmpty()) {
            int c = line.indexOf(':');
            if (c > 0) h.put(line.substring(0, c).trim().toLowerCase(Locale.ROOT), line.substring(c + 1).trim());
        }
        long t0 = System.currentTimeMillis();
        byte[] decoded = dechunk(raw);
        check("upstream says chunked", "chunked".equalsIgnoreCase(h.get("transfer-encoding")), "te=" + h.get("transfer-encoding"));
        check("dechunked length equals payload", decoded.length == payload.length, "len=" + decoded.length);
        check("dechunked bytes identical", Arrays.equals(decoded, payload), "cmp=" + Arrays.equals(decoded, payload));
        check("trailer consumed (stream exhausted, next read = -1)", raw.read() < 0, "afterDechunk=" + raw.read());

        // 下游：Connection: close + 无 Content-Length（EOF 定界），不转发 Transfer-Encoding
        ServerSocket down = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"));
        Thread downSrv = new Thread(() -> {
            try (Socket c = down.accept()) {
                OutputStream out = c.getOutputStream();
                out.write("HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nConnection: close\r\n\r\n"
                        .getBytes(StandardCharsets.ISO_8859_1));
                out.write(decoded);
                out.flush();
                c.close();
            } catch (Exception ignored) {
            }
        });
        downSrv.setDaemon(true);
        downSrv.start();
        Socket c = new Socket("127.0.0.1", down.getLocalPort());
        c.setSoTimeout(5000);
        c.getOutputStream().write("GET /proxy?do=segment HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".getBytes(StandardCharsets.ISO_8859_1));
        BufferedInputStream din = new BufferedInputStream(c.getInputStream());
        String ds = readAsciiLine(din);
        Map<String, String> dh = new HashMap<>();
        while ((line = readAsciiLine(din)) != null && !line.isEmpty()) {
            int cc = line.indexOf(':');
            if (cc > 0) dh.put(line.substring(0, cc).trim().toLowerCase(Locale.ROOT), line.substring(cc + 1).trim());
        }
        ByteArrayOutputStream got = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = din.read(buf)) > 0) got.write(buf, 0, n);
        check("downstream sends no Transfer-Encoding", dh.get("transfer-encoding") == null, "te=" + dh.get("transfer-encoding"));
        check("downstream sends no Content-Length (EOF-delimited)",
                dh.get("content-length") == null, "cl=" + dh.get("content-length"));
        check("downstream body identical after re-framing",
                Arrays.equals(got.toByteArray(), payload), "len=" + got.size());
        long ms = System.currentTimeMillis() - t0;
        System.out.println("   chunked+reframe elapsed=" + ms + "ms");
        c.close();
        down.close();
        s.close();
        server.close();
    }

    private static byte[] dechunk(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        while (true) {
            String l = readAsciiLine(in);
            if (l == null) break;
            int semi = l.indexOf(';');
            if (semi >= 0) l = l.substring(0, semi);
            l = l.trim();
            if (l.isEmpty()) continue;
            long size = Long.parseLong(l, 16);
            if (size == 0) {
                String t;
                while ((t = readAsciiLine(in)) != null && !t.isEmpty()) { /* trailer 丢弃 */ }
                break;
            }
            long remaining = size;
            while (remaining > 0) {
                int n = in.read(buf, 0, (int) Math.min(buf.length, remaining));
                if (n < 0) throw new EOFException("truncated chunk");
                out.write(buf, 0, n);
                remaining -= n;
            }
            readAsciiLine(in); // 结尾 CRLF
        }
        return out.toByteArray();
    }

    private static String readAsciiLine(InputStream in) throws IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        int c;
        while ((c = in.read()) >= 0) {
            if (c == '\n') {
                String s = b.toString("ISO-8859-1");
                return s.endsWith("\r") ? s.substring(0, s.length() - 1) : s;
            }
            b.write(c);
        }
        return b.size() == 0 ? null : b.toString("ISO-8859-1");
    }

    private static void check(String name, boolean ok, String detail) {
        if (ok) pass++;
        else fail++;
        System.out.println((ok ? "  PASS " : "  FAIL ") + name + "  [" + detail + "]");
    }
}
