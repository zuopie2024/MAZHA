package com.m3catvod.proxy;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import javax.net.ssl.SNIHostName;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;

/**
 * 受控上游 HTTP/1.1 传输（Batch B0）。
 *
 * <p>三条硬约束：
 * <ol>
 *   <li><b>连接目标由校验结果决定</b>：DNS 只解析一次（{@link ProxySecurity#resolveChecked}），
 *       之后直接 {@code socket.connect(已验证IP)}；HTTP 客户端不再有机会自行解析域名。</li>
 *   <li><b>TLS 不降级</b>：使用系统默认 {@link SSLContext}，设置
 *       {@code endpointIdentificationAlgorithm=HTTPS} 与 SNI，证书链与主机名校验全部保留。</li>
 *   <li><b>重定向逐跳校验</b>：自动重定向关闭，302 的每一跳都重新走 scheme/host/DNS/IP 校验。</li>
 * </ol>
 *
 * <p>本类只做传输，不认识 HLS；Batch B/C 在此之上做清单重写与分片转发。
 */
public final class UpstreamTransport {

    private UpstreamTransport() {
    }

    /** 传输参数。媒体流不要设 {@code totalBudgetMs}，用 {@code readIdleTimeoutMs} 控制。 */
    public static final class Options {
        public int connectTimeoutMs = 8000;
        public int headerTimeoutMs = 10000;
        public int readIdleTimeoutMs = 15000;
        /** 0 表示不限制总时长（媒体流）；清单请求可设 15000。 */
        public long totalBudgetMs = 0L;
        public int maxRedirects = 5;
        /** 仅测试：允许 127.0.0.1/::1 目标。生产路径永远为 false。 */
        public boolean allowLoopbackForTest = false;
        /** 仅测试：注入信任本地证书的 SSLContext；生产为 null（系统默认）。 */
        public SSLContext sslContext;
        public AtomicBoolean cancelled = new AtomicBoolean(false);
        public String userAgent = "M3CatVodProxy/1.0";

        public Options copy() {
            Options o = new Options();
            o.connectTimeoutMs = connectTimeoutMs;
            o.headerTimeoutMs = headerTimeoutMs;
            o.readIdleTimeoutMs = readIdleTimeoutMs;
            o.totalBudgetMs = totalBudgetMs;
            o.maxRedirects = maxRedirects;
            o.allowLoopbackForTest = allowLoopbackForTest;
            o.sslContext = sslContext;
            o.cancelled = cancelled;
            o.userAgent = userAgent;
            return o;
        }
    }

    /** 正文定界方式：上游用什么边界，调用方据此决定下游怎么定界。 */
    public enum Framing {
        /** 有 Content-Length：正文恰为 N 字节。 */
        LENGTH,
        /** Transfer-Encoding: chunked：已在本地解块，正文是媒体字节。 */
        CHUNKED,
        /** 无长度信息：读到 EOF 为止。 */
        EOF
    }

    /** 响应：状态、头、正文流、实际连接的对端地址。 */
    public static final class Response implements Closeable {
        public final int status;
        public final String finalUrl;
        public final Map<String, String> headers;
        public final InputStream body;
        public final InetAddress peer;
        public final boolean tls;
        public final int redirectCount;
        /** 上游声明的正文长度（仅 LENGTH 有值，否则 -1）。 */
        public final long declaredLength;
        public final Framing framing;

        private final Socket socket;
        private final AtomicBoolean closed = new AtomicBoolean(false);

        Response(int status, String finalUrl, Map<String, String> headers, InputStream body,
                 InetAddress peer, boolean tls, int redirectCount, Socket socket,
                 long declaredLength, Framing framing) {
            this.status = status;
            this.finalUrl = finalUrl;
            this.headers = Collections.unmodifiableMap(headers);
            this.body = body;
            this.peer = peer;
            this.tls = tls;
            this.redirectCount = redirectCount;
            this.socket = socket;
            this.declaredLength = declaredLength;
            this.framing = framing;
        }

        public String header(String name) {
            return headers.get(name.toLowerCase(Locale.ROOT));
        }

        /** 上游是否用了压缩编码（gzip/br/deflate）。 */
        public boolean compressed() {
            String ce = header("content-encoding");
            if (ce == null) return false;
            String v = ce.trim().toLowerCase(Locale.ROOT);
            return !v.isEmpty() && !"identity".equals(v);
        }

        /**
         * 立即打断上游连接（用于取消/看门狗），不等待正文读完。
         *
         * <p>与 close() 的区别：这里只关 socket，让阻塞中的 read 立刻抛
         * {@code SocketException: Socket closed}；两者都幂等，重复调用安全。
         */
        public void abort() {
            closeQuietly(socket);
        }

        @Override
        public void close() {
            if (!closed.compareAndSet(false, true)) return;
            try {
                if (body != null) body.close();
            } catch (IOException ignored) {
            }
            closeQuietly(socket);
        }
    }

    /**
     * 发起一次受控请求（GET）。
     *
     * @param url          目标 URL
     * @param extraHeaders 允许透传的头（未知头会被丢弃）
     * @param options      超时 / 重定向 / 取消
     */
    public static Response get(String url, Map<String, String> extraHeaders, Options options)
            throws IOException, ProxySecurity.UpstreamBlockedException {
        return open(url, extraHeaders, options);
    }

    /**
     * 流式打开一个上游响应（Batch B2-2a）。
     *
     * <p>与 {@link #get(String, Map, Options)} 是同一套连接与校验逻辑：只解析一次 DNS、
     * 钉住已验证的 IP、逐跳校验重定向、保留 TLS 主机名校验。区别只在语义：
     * 调用方拿到 {@link Response} 后自己决定读多少、什么时候关，本方法<b>不预先读取正文</b>，
     * 因此不会把大分片物化进内存。
     *
     * <p>所有权：返回的 {@code Response} 同时持有上游 socket 与正文流，调用方必须在
     * {@code finally} 里 {@link Response#close()}；取消时用 {@link Response#abort()}。
     */
    public static Response open(String url, Map<String, String> extraHeaders, Options options)
            throws IOException, ProxySecurity.UpstreamBlockedException {
        return open(url, extraHeaders, options, null);
    }

    /**
     * 逐跳请求头策略：每一跳（含重定向后的新目标）在写出请求前调用一次。
     *
     * <p>存在的理由：重定向会改变目标 Host，而"哪些头能带到新 Host"必须在**每一跳**重新判定。
     * 只做一次首跳裁剪，跨 Host 302 之后就会把上一跳的身份头继承过去（F1）。
     * 实现方只应依据 {@code target} 收紧头集合，不得放宽白名单（白名单仍在
     * {@link ProxySecurity#headerAllowed(String)} 与写出端复核）。
     */
    public interface HeaderPolicy {
        Map<String, String> apply(URI target, Map<String, String> headers);
    }

    /**
     * 同 {@link #open(String, Map, Options)}，但每一跳都按 {@code policy} 重新计算请求头。
     *
     * <p>{@code policy} 为 null 表示沿用调用方给的整张表（旧行为）。非 null 时，
     * 表在**每次**写入请求前重算，绝不把上一跳的结果当作下一跳的输入。
     */
    public static Response open(String url, Map<String, String> extraHeaders, Options options,
                                HeaderPolicy policy)
            throws IOException, ProxySecurity.UpstreamBlockedException {
        Options o = options == null ? new Options() : options;
        String current = url;
        Set<String> visited = new LinkedHashSet<>();
        int hops = 0;
        while (true) {
            if (o.cancelled.get()) throw new IOException("cancelled");
            if (!visited.add(current)) throw new IOException("redirect loop: " + safeUrl(current));
            URI uri = parse(current);
            if (uri == null) throw new ProxySecurity.UpstreamBlockedException("invalid url");
            List<InetAddress> targets = resolveFor(uri, o);
            int port = uri.getPort() > 0 ? uri.getPort() : ("https".equalsIgnoreCase(uri.getScheme()) ? 443 : 80);
            boolean tls = "https".equalsIgnoreCase(uri.getScheme());
            Socket socket = openPinned(targets, port, o);
            try {
                if (tls) socket = startTls(socket, uri.getHost(), port, o);
                // 逐跳重算：绝不把上一跳裁剪后的表直接当作下一跳的输入
                Map<String, String> hopHeaders = extraHeaders;
                if (policy != null) {
                    hopHeaders = policy.apply(uri, extraHeaders);
                    if (hopHeaders == null) hopHeaders = java.util.Collections.emptyMap();
                }
                writeRequest(socket, uri, port, hopHeaders, o, tls);
                // 只建一次缓冲流：头部与响应体共用，否则缓冲区里预读的 body 会丢
                InputStream buffered = new BufferedInputStream(socket.getInputStream(), 8192);
                Head head = readHead(buffered, socket, o);
                if (isRedirect(head.status) && head.header("location") != null) {
                    if (hops >= o.maxRedirects) throw new IOException("too many redirects: " + hops);
                    String next = resolveLocation(uri, head.header("location"));
                    socket.close();
                    hops++;
                    current = next;
                    continue;
                }
                Body body = bodyStream(buffered, socket, head, o);
                return new Response(head.status, current, head.headers, body.stream,
                        socket.getInetAddress(), tls, hops, socket, body.length, body.framing);
            } catch (IOException | RuntimeException e) {
                closeQuietly(socket);
                throw e;
            }
        }
    }

    // -------------------------------------------------------------- 连接

    private static List<InetAddress> resolveFor(URI uri, Options o)
            throws ProxySecurity.UpstreamBlockedException {
        String host = uri.getHost();
        if (host == null) throw new ProxySecurity.UpstreamBlockedException("missing host");
        if (o.allowLoopbackForTest) {
            // 测试专用：只额外放行 127.0.0.0/8 与 ::1，其它禁止网段仍然拦截；
            // 仍然只解析一次，后续连接只用这里的地址。
            try {
                InetAddress[] all = InetAddress.getAllByName(host);
                if (all == null || all.length == 0) throw new ProxySecurity.UpstreamBlockedException("unresolvable host");
                List<InetAddress> list = new ArrayList<>(all.length);
                for (InetAddress address : all) {
                    String reason = ProxySecurity.classify(address.getAddress(), true);
                    if (reason != null) throw new ProxySecurity.UpstreamBlockedException(reason + " (" + host + ")");
                    list.add(address);
                }
                return list;
            } catch (ProxySecurity.UpstreamBlockedException e) {
                throw e;
            } catch (Exception e) {
                throw new ProxySecurity.UpstreamBlockedException("unresolvable host");
            }
        }
        String basic = ProxySecurity.validateUpstream(uri.toString());
        if (basic != null) throw new ProxySecurity.UpstreamBlockedException(basic);
        return ProxySecurity.resolveChecked(uri.toString());
    }

    /** 依次尝试已校验地址；连上后再核对 peer 就是被校验的那个 IP。 */
    private static Socket openPinned(List<InetAddress> targets, int port, Options o) throws IOException {
        IOException last = null;
        for (InetAddress target : targets) {
            Socket socket = new Socket();
            try {
                socket.connect(new InetSocketAddress(target, port), o.connectTimeoutMs);
                socket.setSoTimeout(o.headerTimeoutMs);
                socket.setTcpNoDelay(true);
                InetAddress peer = socket.getInetAddress();
                if (peer == null || !peer.equals(target)) {
                    throw new IOException("peer mismatch: expected " + target.getHostAddress()
                            + " got " + (peer == null ? "null" : peer.getHostAddress()));
                }
                return socket;
            } catch (IOException e) {
                closeQuietly(socket);
                last = e;
            }
        }
        throw last == null ? new IOException("no address") : last;
    }

    private static Socket startTls(Socket raw, String host, int port, Options o) throws IOException {
        SSLContext ctx = o.sslContext;
        if (ctx == null) ctx = defaultContext();
        SSLSocketFactory factory = ctx.getSocketFactory();
        SSLSocket ssl = (SSLSocket) factory.createSocket(raw, host, port, true);
        SSLParameters params = ssl.getSSLParameters();
        params.setEndpointIdentificationAlgorithm("HTTPS");
        if (!isIpLiteral(host)) {
            params.setServerNames(Collections.singletonList(new SNIHostName(host)));
        }
        ssl.setSSLParameters(params);
        ssl.setSoTimeout(o.headerTimeoutMs);
        ssl.startHandshake();
        return ssl;
    }

    private static SSLContext defaultContext() throws IOException {
        try {
            return SSLContext.getDefault();
        } catch (Exception e) {
            throw new IOException("no default SSLContext", e);
        }
    }

    // -------------------------------------------------------------- 请求

    private static void writeRequest(Socket socket, URI uri, int port,
                                     Map<String, String> extra, Options o, boolean tls) throws IOException {
        StringBuilder sb = new StringBuilder(256);
        String path = uri.getRawPath() == null || uri.getRawPath().isEmpty() ? "/" : uri.getRawPath();
        if (uri.getRawQuery() != null) path = path + "?" + uri.getRawQuery();
        sb.append("GET ").append(path).append(" HTTP/1.1\r\n");
        String hostHeader = uri.getHost();
        boolean defaultPort = (!tls && port == 80) || (tls && port == 443);
        sb.append("Host: ").append(hostHeader).append(defaultPort ? "" : ":" + port).append("\r\n");
        sb.append("Connection: close\r\n");
        sb.append("Accept: */*\r\n");
        if (o.userAgent != null && !o.userAgent.isEmpty()) sb.append("User-Agent: ").append(o.userAgent).append("\r\n");
        if (extra != null) {
            for (Map.Entry<String, String> e : extra.entrySet()) {
                String name = e.getKey();
                if (name == null || e.getValue() == null) continue;
                if (!ProxySecurity.headerAllowed(name)) continue;   // 未授权头直接丢弃
                String lower = name.toLowerCase(Locale.ROOT);
                if (lower.equals("host") || lower.equals("connection") || lower.equals("content-length")) continue;
                sb.append(name).append(": ").append(sanitizeHeader(e.getValue())).append("\r\n");
            }
        }
        sb.append("\r\n");
        OutputStream out = socket.getOutputStream();
        out.write(sb.toString().getBytes(StandardCharsets.ISO_8859_1));
        out.flush();
    }

    private static String sanitizeHeader(String value) {
        StringBuilder sb = new StringBuilder(value.length());
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            if (c == '\r' || c == '\n') continue;
            sb.append(c);
        }
        return sb.toString();
    }

    // -------------------------------------------------------------- 响应

    private static final class Head {
        int status;
        final Map<String, String> headers = new LinkedHashMap<>();

        String header(String name) {
            return headers.get(name.toLowerCase(Locale.ROOT));
        }
    }

    private static Head readHead(InputStream in, Socket socket, Options o) throws IOException {
        String statusLine = readLine(in, socket, o);
        if (statusLine == null) throw new EOFException("empty response");
        String[] parts = statusLine.split(" ", 3);
        if (parts.length < 2 || !parts[0].startsWith("HTTP/")) throw new IOException("bad status line");
        Head head = new Head();
        try {
            head.status = Integer.parseInt(parts[1]);
        } catch (NumberFormatException e) {
            throw new IOException("bad status code");
        }
        int total = 0;
        while (true) {
            String line = readLine(in, socket, o);
            if (line == null) throw new EOFException("truncated headers");
            if (line.isEmpty()) break;
            total += line.length();
            if (total > ProxySecurity.MAX_HEADER_BYTES) throw new IOException("response headers too large");
            int colon = line.indexOf(':');
            if (colon <= 0) continue;
            String name = line.substring(0, colon).trim().toLowerCase(Locale.ROOT);
            String value = line.substring(colon + 1).trim();
            String prev = head.headers.get(name);
            head.headers.put(name, prev == null ? value : prev + ", " + value);
        }
        // 头部读完：之后按「读取空闲」控制，而不是继续用头部超时
        socket.setSoTimeout(o.readIdleTimeoutMs);
        return head;
    }

    private static String readLine(InputStream in, Socket socket, Options o) throws IOException {
        ByteArrayOutputStream buf = new ByteArrayOutputStream(128);
        long deadline = System.currentTimeMillis() + o.headerTimeoutMs;
        while (true) {
            if (o.cancelled.get()) throw new IOException("cancelled");
            int remaining = (int) Math.max(1, deadline - System.currentTimeMillis());
            socket.setSoTimeout(remaining);
            int c;
            try {
                c = in.read();
            } catch (SocketTimeoutException e) {
                throw new SocketTimeoutException("header timeout");
            }
            if (c < 0) return buf.size() == 0 ? null : buf.toString(StandardCharsets.ISO_8859_1);
            if (c == '\n') {
                String s = buf.toString(StandardCharsets.ISO_8859_1);
                return s.endsWith("\r") ? s.substring(0, s.length() - 1) : s;
            }
            buf.write(c);
            if (buf.size() > ProxySecurity.MAX_HEADER_BYTES) throw new IOException("header line too long");
        }
    }

    private static boolean isRedirect(int status) {
        return status == 301 || status == 302 || status == 303 || status == 307 || status == 308;
    }

    private static String resolveLocation(URI base, String location) throws IOException {
        try {
            URI next = base.resolve(location.trim());
            if (next.getScheme() == null) throw new IOException("relative location without base");
            return next.toString();
        } catch (IllegalArgumentException e) {
            throw new IOException("bad location");
        }
    }

    /** 正文流 + 它的定界方式（上游怎么定界，调用方就怎么决定下游定界）。 */
    private static final class Body {
        final InputStream stream;
        final long length;
        final Framing framing;

        Body(InputStream stream, long length, Framing framing) {
            this.stream = stream;
            this.length = length;
            this.framing = framing;
        }
    }

    private static Body bodyStream(InputStream in, Socket socket, Head head, Options o) throws IOException {
        int status = head.status;
        if (status == 204 || status == 304) {
            return new Body(new BoundedInputStream(in, 0, o), 0, Framing.LENGTH);
        }
        InputStream raw = new IdleInputStream(in, socket, o);
        String te = head.header("transfer-encoding");
        if (te != null && te.toLowerCase(Locale.ROOT).contains("chunked")) {
            // 解块后交给下游的是媒体字节，长度未知 → 下游必须用 EOF 定界
            return new Body(new ChunkedInputStream(raw, o), -1, Framing.CHUNKED);
        }
        String cl = head.header("content-length");
        if (cl != null) {
            try {
                long len = Long.parseLong(cl.trim());
                if (len >= 0) return new Body(new BoundedInputStream(raw, len, o), len, Framing.LENGTH);
            } catch (NumberFormatException ignored) {
                // 长度非法：退化为读到 EOF，由 idle 超时兜底
            }
        }
        return new Body(raw, -1, Framing.EOF);
    }

    // -------------------------------------------------------------- 工具

    private static URI parse(String url) {
        try {
            URI uri = new URI(url.trim());
            return uri.getHost() == null ? null : uri;
        } catch (Exception e) {
            return null;
        }
    }

    private static boolean isIpLiteral(String host) {
        return ProxySecurity.literalBytes(host) != null;
    }

    private static String safeUrl(String url) {
        try {
            URI uri = new URI(url);
            return uri.getScheme() + "://" + uri.getHost() + (uri.getPort() > 0 ? ":" + uri.getPort() : "") + uri.getPath();
        } catch (Exception e) {
            return "<invalid>";
        }
    }

    private static void closeQuietly(Socket socket) {
        if (socket == null) return;
        try {
            socket.close();
        } catch (IOException ignored) {
        }
    }

    /**
     * 读取空闲超时 + 取消。
     *
     * <p>阻塞读无法被 AtomicBoolean 立刻唤醒，所以把 SO_TIMEOUT 压到 250 ms 轮询：
     * 每轮先看取消标志，再判断「距上次读到数据」是否超过 readIdleTimeoutMs。
     * 这样既不设总时长上限，也能让客户端断开后及时释放。
     */
    private static final class IdleInputStream extends InputStream {
        private static final int POLL_MS = 250;

        private final InputStream in;
        private final Socket socket;
        private final Options options;
        private volatile long lastActivityMs = System.currentTimeMillis();

        IdleInputStream(InputStream in, Socket socket, Options options) {
            this.in = in;
            this.socket = socket;
            this.options = options;
        }

        @Override
        public int read() throws IOException {
            byte[] one = new byte[1];
            int n = read(one, 0, 1);
            return n < 0 ? -1 : one[0] & 0xFF;
        }

        @Override
        public int read(byte[] b, int off, int len) throws IOException {
            while (true) {
                if (options.cancelled.get()) throw new IOException("cancelled");
                long idle = System.currentTimeMillis() - lastActivityMs;
                if (idle > options.readIdleTimeoutMs) {
                    throw new SocketTimeoutException("read idle timeout after " + idle + "ms");
                }
                int poll = (int) Math.max(1, Math.min(POLL_MS, options.readIdleTimeoutMs - idle));
                socket.setSoTimeout(poll);
                try {
                    int n = in.read(b, off, len);
                    if (n > 0) lastActivityMs = System.currentTimeMillis();
                    return n;
                } catch (SocketTimeoutException e) {
                    // 只是轮询超时：继续循环，由上面的取消/空闲判断决定是否真的结束
                }
            }
        }

        @Override
        public void close() throws IOException {
            in.close();
        }
    }

    private static final class BoundedInputStream extends InputStream {
        private final InputStream in;
        private final Options options;
        private long remaining;

        BoundedInputStream(InputStream in, long length, Options options) {
            this.in = in;
            this.options = options;
            this.remaining = length;
        }

        @Override
        public int read() throws IOException {
            if (remaining <= 0) return -1;
            if (options.cancelled.get()) throw new IOException("cancelled");
            int c = in.read();
            if (c >= 0) remaining--;
            return c;
        }

        @Override
        public int read(byte[] b, int off, int len) throws IOException {
            if (remaining <= 0) return -1;
            if (options.cancelled.get()) throw new IOException("cancelled");
            int n = in.read(b, off, (int) Math.min(len, remaining));
            if (n > 0) remaining -= n;
            return n;
        }

        @Override
        public void close() throws IOException {
            in.close();
        }
    }

    /** 最小 chunked 解码：够用于清单与分片；不缓存，读完一块就交出去。 */
    private static final class ChunkedInputStream extends InputStream {
        private final InputStream in;
        private final Options options;
        private long chunkRemaining;
        private boolean eof;

        ChunkedInputStream(InputStream in, Options options) {
            this.in = in;
            this.options = options;
        }

        @Override
        public int read() throws IOException {
            byte[] one = new byte[1];
            int n = read(one, 0, 1);
            return n < 0 ? -1 : one[0] & 0xFF;
        }

        @Override
        public int read(byte[] b, int off, int len) throws IOException {
            if (eof) return -1;
            if (chunkRemaining == 0 && !nextChunk()) return -1;
            int n = in.read(b, off, (int) Math.min(len, chunkRemaining));
            if (n < 0) throw new EOFException("truncated chunk");
            chunkRemaining -= n;
            if (chunkRemaining == 0) readCrlf();
            return n;
        }

        private boolean nextChunk() throws IOException {
            String line = readAsciiLine();
            if (line == null) {
                eof = true;
                return false;
            }
            int semi = line.indexOf(';');
            if (semi >= 0) line = line.substring(0, semi);
            line = line.trim();
            if (line.isEmpty()) line = readAsciiLine();
            long size;
            try {
                size = Long.parseLong(line.trim(), 16);
            } catch (Exception e) {
                throw new IOException("bad chunk size");
            }
            if (size == 0) {
                // 读掉 trailer
                String t;
                while ((t = readAsciiLine()) != null && !t.isEmpty()) {
                    // ignore
                }
                eof = true;
                return false;
            }
            chunkRemaining = size;
            return true;
        }

        private void readCrlf() throws IOException {
            int a = in.read();
            int b = in.read();
            if (a != '\r' || b != '\n') throw new IOException("bad chunk terminator");
        }

        private String readAsciiLine() throws IOException {
            StringBuilder sb = new StringBuilder();
            int c;
            while ((c = in.read()) >= 0) {
                if (c == '\n') {
                    int len = sb.length();
                    if (len > 0 && sb.charAt(len - 1) == '\r') sb.setLength(len - 1);
                    return sb.toString();
                }
                sb.append((char) c);
                if (sb.length() > 8192) throw new IOException("chunk line too long");
            }
            return sb.length() == 0 ? null : sb.toString();
        }

        @Override
        public void close() throws IOException {
            in.close();
        }
    }
}
