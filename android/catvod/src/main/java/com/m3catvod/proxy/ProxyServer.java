package com.m3catvod.proxy;

import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;

/**
 * 应用侧本地代理服务（Batch B2-2a：清单缓冲 + 媒体流式）。
 *
 * <p>两条独立的执行路径，互不饿死：
 * <ul>
 *   <li><b>manifest 池</b> 2/2/8：{@code do=m3u8|ck|其它}；</li>
 *   <li><b>media 池</b> 4/8/24：{@code do=segment}，长传输只占 media 线程。</li>
 * </ul>
 * 容量口径 = max + queue（media 32 / manifest 10），超出即 503，不无限堆积。
 *
 * <p>流式写出的定界规则（R2-1）：写头时一次性决定 —— 有 {@code Content-Length} 就定长，
 * 否则只发 {@code Connection: close} 用 EOF 定界；<b>绝不在发头之后切换定界方式</b>。
 * 短读关连接并记 {@code framing_violation=short}，超长只发前 N 字节并记 {@code overflow_dropped}。
 */
public final class ProxyServer {

    /** 读请求行/头的超时（只在解析阶段生效，不影响媒体传输）。 */
    private static final int SOCKET_TIMEOUT_MS = 5000;

    /** manifest 池：清单必须随时可用，不被分片挤占。 */
    private static final int MANIFEST_CORE = 2;
    private static final int MANIFEST_MAX = 2;
    private static final int MANIFEST_QUEUE = 8;

    /** media 池：长传输为主，允许更多并发。 */
    private static final int MEDIA_CORE = 4;
    private static final int MEDIA_MAX = 8;
    private static final int MEDIA_QUEUE = 24;

    /** 下游写看门狗：距上次成功写出超过该值即判定停滞（E1 实测 close() 1 ms 解除阻塞）。 */
    private static volatile long writeStallMs = 20000;

    /** 仅自检：缩短写停滞阈值，避免测试等 20 s。生产恒为 20000。 */
    static void setWriteStallMsForTest(long ms) {
        writeStallMs = ms > 0 ? ms : 20000;
    }

    /** 读写缓冲：32 KiB，与分片大小无关（流式，不整体缓冲）。 */
    private static final int IO_BUFFER = 32 * 1024;

    private final String bindHost;
    private final ProxyRuntime.LogSink log;
    private final ProxyRuntime runtime;
    private final Set<ProxyDispatch.CancelToken> activeTokens = ConcurrentHashMap.newKeySet();
    /** 已提交、尚未确定完成释放的客户端任务（排队中或执行中），stop() 时统一收尾。 */
    private final Set<ClientTask> pendingTasks = ConcurrentHashMap.newKeySet();

    private ServerSocket serverSocket;
    private Thread acceptThread;
    private ThreadPoolExecutor manifestPool;
    private ThreadPoolExecutor mediaPool;
    private volatile boolean running;

    ProxyServer(String bindHost, ProxyRuntime.LogSink log, ProxyRuntime runtime) {
        this.bindHost = bindHost;
        this.log = log;
        this.runtime = runtime;
        ProxyDispatch.setLogSink(log);
    }

    int start(int preferredPort) throws IOException {
        ServerSocket socket = new ServerSocket();
        try {
            socket.setReuseAddress(true);
            socket.bind(new InetSocketAddress(InetAddress.getByName(bindHost), preferredPort), 16);
            socket.setSoTimeout(0);
        } catch (IOException e) {
            closeQuietly(socket);
            throw e;
        }
        this.serverSocket = socket;
        this.manifestPool = newPool("app-proxy-manifest", MANIFEST_CORE, MANIFEST_MAX, MANIFEST_QUEUE);
        this.mediaPool = newPool("app-proxy-media", MEDIA_CORE, MEDIA_MAX, MEDIA_QUEUE);
        this.running = true;
        this.acceptThread = new Thread(this::acceptLoop, "app-proxy-accept");
        this.acceptThread.setDaemon(true);
        this.acceptThread.start();
        return socket.getLocalPort();
    }

    private static ThreadPoolExecutor newPool(String name, int core, int max, int queue) {
        return new ThreadPoolExecutor(core, max, 30, TimeUnit.SECONDS,
                new ArrayBlockingQueue<>(queue),
                r -> {
                    Thread t = new Thread(r, name);
                    t.setDaemon(true);
                    return t;
                },
                new ThreadPoolExecutor.AbortPolicy());
    }

    int port() {
        ServerSocket socket = serverSocket;
        return socket == null ? -1 : socket.getLocalPort();
    }

    boolean isAccepting() {
        ServerSocket socket = serverSocket;
        return running && socket != null && socket.isBound() && !socket.isClosed();
    }

    String bindAddress() {
        return bindHost;
    }

    /** 当前在 media 池里排队 + 执行中的任务数（供资源释放核对）。 */
    int mediaInFlight() {
        ThreadPoolExecutor pool = mediaPool;
        return pool == null ? 0 : pool.getActiveCount() + pool.getQueue().size();
    }

    int manifestInFlight() {
        ThreadPoolExecutor pool = manifestPool;
        return pool == null ? 0 : pool.getActiveCount() + pool.getQueue().size();
    }

    int activeTokenCount() {
        return activeTokens.size();
    }

    void stop() {
        running = false;
        // 先关池引用，阻止新任务提交；再关闭在途与排队任务
        ThreadPoolExecutor manifest = manifestPool;
        ThreadPoolExecutor media = mediaPool;
        manifestPool = null;
        mediaPool = null;
        for (ProxyDispatch.CancelToken token : activeTokens) {
            token.cancel();
        }
        List<Runnable> dropped = new ArrayList<>();
        dropped.addAll(shutdown(manifest));
        dropped.addAll(shutdown(media));
        // 排队任务可能被 shutdownNow 丢弃：逐个解除客户端、取消 token 并归零计数
        for (ClientTask task : new ArrayList<>(pendingTasks)) {
            task.release();
        }
        for (Runnable r : dropped) {
            if (r instanceof ClientTask) ((ClientTask) r).release();
        }
        activeTokens.clear();
        ServerSocket socket = serverSocket;
        serverSocket = null;
        closeQuietly(socket);
        Thread thread = acceptThread;
        acceptThread = null;
        if (thread != null && thread != Thread.currentThread()) {
            thread.interrupt();
            try {
                thread.join(800);
            } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            }
        }
    }

    private static List<Runnable> shutdown(ThreadPoolExecutor pool) {
        if (pool == null) return Collections.emptyList();
        List<Runnable> dropped = pool.shutdownNow();
        try {
            pool.awaitTermination(500, TimeUnit.MILLISECONDS);
        } catch (InterruptedException ignored) {
            Thread.currentThread().interrupt();
        }
        return dropped == null ? Collections.emptyList() : dropped;
    }

    private void acceptLoop() {
        while (running) {
            ServerSocket socket = serverSocket;
            if (socket == null) return;
            Socket client;
            try {
                client = socket.accept();
            } catch (IOException e) {
                if (!running) return;
                log.log("PROXY accept failed: " + e.getClass().getSimpleName());
                continue;
            }
            try {
                route(client);
            } catch (Exception e) {
                closeQuietly(client);
            }
        }
    }

    /** 解析请求并选择池；请求行/头只在 accept 线程里读，不占用工作线程。 */
    private void route(Socket client) {
        if (runtime != null) runtime.connectionStarted();
        long started = System.currentTimeMillis();
        boolean handedOff = false;
        try {
            client.setSoTimeout(SOCKET_TIMEOUT_MS);
            InputStream in = client.getInputStream();
            String requestLine = readLine(in, ProxySecurity.MAX_HEADER_BYTES);
            if (requestLine == null) {
                writeSimple(client, 400, "empty request");
                return;
            }
            String[] parts = requestLine.split(" ");
            if (parts.length < 2) {
                writeSimple(client, 400, "bad request line");
                return;
            }
            String method = parts[0];
            String target = parts[1];
            Map<String, String> headers = new LinkedHashMap<>();
            int headerBytes = 0;
            while (true) {
                String header = readLine(in, ProxySecurity.MAX_HEADER_BYTES);
                if (header == null) break;
                if (header.isEmpty()) break;
                headerBytes += header.length();
                if (headerBytes > ProxySecurity.MAX_HEADER_BYTES) {
                    writeSimple(client, 431, "request header too large");
                    return;
                }
                int colon = header.indexOf(':');
                if (colon <= 0) continue;
                String name = header.substring(0, colon).trim().toLowerCase(java.util.Locale.ROOT);
                String value = header.substring(colon + 1).trim();
                if (!headers.containsKey(name)) headers.put(name, value);
            }
            if (!"GET".equals(method) && !"HEAD".equals(method)) {
                writeSimple(client, 405, "method not allowed");
                return;
            }
            headers.put(":method", method);
            Map<String, String> params = parseQuery(target);
            String doValue = params.containsKey("do") ? params.get("do") : "-";
            boolean media = "segment".equals(doValue);

            ThreadPoolExecutor pool = media ? mediaPool : manifestPool;
            if (pool == null || !running) {
                writeSimple(client, 503, "server stopping");
                return;
            }
            ProxyDispatch.CancelToken token = new ProxyDispatch.CancelToken();
            ClientTask task = new ClientTask(client, params, headers, token, started);
            activeTokens.add(token);
            pendingTasks.add(task);
            try {
                pool.execute(task);
                handedOff = true;
                // 只在任务已进入池之后启动读端 watchdog；被拒绝的连接不额外起线程
                try {
                    startClientWatcher(client, in, token);
                } catch (RuntimeException e) {
                    task.release();
                }
            } catch (RuntimeException e) {
                // 未移交所有权：route 的 finally 负责归零计数
                token.cancel();
                activeTokens.remove(token);
                pendingTasks.remove(task);
                if (e instanceof RejectedExecutionException) {
                    log.log("PROXY pool saturated pool=" + (media ? "media" : "manifest")
                            + " active=" + pool.getActiveCount() + " queue=" + pool.getQueue().size());
                    writeSimple(client, 503, "server busy");
                } else {
                    writeSimple(client, 500, "internal error");
                }
            }
        } catch (SocketTimeoutException e) {
            closeQuietly(client);
        } catch (IOException e) {
            closeQuietly(client);
        } finally {
            if (!handedOff) {
                closeQuietly(client);
                if (runtime != null) runtime.connectionFinished();
            }
        }
    }

    /** 每个客户端请求只释放一次（任务结束或被 stop() 丢弃时）。 */
    private final class ClientTask implements Runnable {
        private final Socket client;
        private final Map<String, String> params;
        private final Map<String, String> headers;
        private final ProxyDispatch.CancelToken token;
        private final long started;
        private final AtomicBoolean claimed = new AtomicBoolean(false);
        private final AtomicBoolean released = new AtomicBoolean(false);

        ClientTask(Socket client, Map<String, String> params, Map<String, String> headers,
                   ProxyDispatch.CancelToken token, long started) {
            this.client = client;
            this.params = params;
            this.headers = headers;
            this.token = token;
            this.started = started;
        }

        @Override
        public void run() {
            if (!claimed.compareAndSet(false, true)) return;
            try {
                handleRequest(client, params, headers, token, started);
            } finally {
                finish();
            }
        }

        /** stop()/拒绝路径：排队任务记作已认领并直接释放；执行中的任务只打断、由其 finally 归零。 */
        void release() {
            token.cancel();
            if (claimed.compareAndSet(false, true)) {
                finish();
            } else {
                activeTokens.remove(token);
                pendingTasks.remove(this);
                closeQuietly(client);
            }
        }

        private void finish() {
            token.cancel();
            activeTokens.remove(token);
            pendingTasks.remove(this);
            closeQuietly(client);
            if (released.compareAndSet(false, true) && runtime != null) {
                runtime.connectionFinished();
            }
        }
    }

    private void handleRequest(Socket client, Map<String, String> params,
                               Map<String, String> headers, ProxyDispatch.CancelToken token,
                               long started) {
        String doValue = params.containsKey("do") ? params.get("do") : "-";
        try (Socket socket = client) {
            if (token.isCancelled()) {
                // 已出队但客户端已断开：不浪费一次上游往返
                log.log("PROXY skip cancelled do=" + doValue);
                return;
            }
            ProxyDispatch.Reply reply = ProxyDispatch.reply(params, token, runtime, headers);
            boolean headOnly = "HEAD".equals(headers.get(":method"));
            int status;
            if (reply.stream != null) {
                status = reply.stream.status;
                writeStream(socket, reply.stream, headOnly, doValue);
            } else {
                status = reply.result.status;
                write(socket, reply.result, headOnly);
            }
            log.log("PROXY request " + ProxySecurity.describeForLog(params)
                    + " status=" + status
                    + " ms=" + (System.currentTimeMillis() - started));
        } catch (SocketTimeoutException e) {
            log.log("PROXY request timeout do=" + doValue);
        } catch (Exception e) {
            log.log("PROXY request failed do=" + doValue + " err=" + e.getClass().getSimpleName());
        }
    }

    /**
     * 客户端断开检测。
     *
     * <p>关键点：{@code SO_TIMEOUT} 到了只说明"这一段时间没数据"，<b>不等于断开</b>。
     * 旧实现把超时也当断开，导致超过 5 s 的正常传输被自己取消（G3）；这里区分对待。
     */
    private void startClientWatcher(Socket client, InputStream in, ProxyDispatch.CancelToken token) {
        Thread watcher = new Thread(() -> {
            try {
                while (true) {
                    if (token.isCancelled()) return;
                    int b;
                    try {
                        b = in.read();
                    } catch (SocketTimeoutException e) {
                        continue;          // 静默 ≠ 断开
                    }
                    if (b < 0) {
                        token.cancel();    // 对端关闭
                        return;
                    }
                }
            } catch (Exception ignored) {
                token.cancel();            // 连接被重置 / socket 已关闭
            }
        }, "app-proxy-client-watch");
        watcher.setDaemon(true);
        watcher.start();
    }

    /** 缓冲写出（清单、ck、错误文案）：定长，无看门狗。 */
    private void write(Socket socket, ProxyDispatch.Result result, boolean headOnly) {
        String reason = reasonOf(result.status);
        try {
            OutputStream out = new BufferedOutputStream(socket.getOutputStream(), 1024);
            StringBuilder head = new StringBuilder(160);
            head.append("HTTP/1.1 ").append(result.status).append(' ').append(reason).append("\r\n")
                    .append("Content-Type: ").append(result.contentType).append("\r\n")
                    .append("Content-Length: ").append(result.body.length).append("\r\n")
                    .append("Cache-Control: no-store\r\n")
                    .append("Connection: close\r\n\r\n");
            out.write(head.toString().getBytes(StandardCharsets.UTF_8));
            if (!headOnly) out.write(result.body);
            out.flush();
        } catch (IOException ignored) {
            // 客户端提前断开：无需处理
        }
    }

    /**
     * 流式写出（媒体分片）：先定界写头，再边读边写。
     *
     * <p>定界在写头时一次性决定；短读关连接并记 {@code framing_violation=short}；
     * 超出声明长度只发前 N 字节并记 {@code overflow_dropped}；写停滞由看门狗 close() 解除。
     */
    void writeStream(Socket socket, ProxyDispatch.StreamReply reply, boolean headOnly, String doValue) {
        long declared = reply.contentLength;
        boolean framed = declared >= 0;
        AtomicLong lastProgress = new AtomicLong(System.currentTimeMillis());
        AtomicBoolean finished = new AtomicBoolean(false);
        if (runtime != null) runtime.streamStarted();
        Thread watchdog = startWriteWatchdog(socket, reply, lastProgress, finished, doValue);
        long written = 0;
        String violation = "none";
        try {
            OutputStream out = new BufferedOutputStream(socket.getOutputStream(), IO_BUFFER);
            StringBuilder head = new StringBuilder(256);
            head.append("HTTP/1.1 ").append(reply.status).append(' ').append(reasonOf(reply.status)).append("\r\n")
                    .append("Content-Type: ").append(reply.contentType).append("\r\n");
            if (framed) head.append("Content-Length: ").append(declared).append("\r\n");
            for (Map.Entry<String, String> e : reply.headers.entrySet()) {
                if (e.getKey() == null || e.getValue() == null) continue;
                head.append(e.getKey()).append(": ").append(e.getValue()).append("\r\n");
            }
            head.append("Cache-Control: no-store\r\n")
                    .append("Connection: close\r\n\r\n");
            out.write(head.toString().getBytes(StandardCharsets.UTF_8));
            out.flush();
            lastProgress.set(System.currentTimeMillis());

            if (!headOnly && reply.body != null) {
                byte[] buffer = new byte[IO_BUFFER];
                while (true) {
                    int want = buffer.length;
                    if (framed) {
                        long remaining = declared - written;
                        if (remaining <= 0) break;
                        want = (int) Math.min(want, remaining);
                    }
                    int n = reply.body.read(buffer, 0, want);
                    if (n < 0) break;
                    if (n == 0) continue;
                    out.write(buffer, 0, n);
                    out.flush();                    // 边写边出，播放器才能尽快拿到分片
                    written += n;
                    lastProgress.set(System.currentTimeMillis());
                }
                if (framed && written < declared) violation = "short";
            }
            if (framed && !headOnly && written < declared) {
                // 已声明长度却读不到那么多：只能关连接，不能改口用 EOF 定界
                violation = "short";
                log.log("PROXY stream framing_violation=short do=" + doValue
                        + " wrote=" + written + "/" + declared);
            }
        } catch (IOException e) {
            log.log("PROXY stream aborted do=" + doValue + " err=" + e.getClass().getSimpleName()
                    + " wrote=" + written + (framed ? "/" + declared : ""));
        } finally {
            finished.set(true);
            if (watchdog != null) {
                watchdog.interrupt();
                try {
                    watchdog.join(300);
                } catch (InterruptedException ignored) {
                    Thread.currentThread().interrupt();
                }
            }
            reply.close();
            if (runtime != null) runtime.streamFinished();
            if (framed) {
                log.log("PROXY stream done do=" + doValue + " written=" + written
                        + " declared=" + declared + " violation=" + violation);
            }
        }
    }

    /**
     * 下游写看门狗：{@code SO_TIMEOUT} 只作用于 read，对 write 无效（E1 已实测），
     * 所以只能用另一线程 {@code close()} 客户端 socket 来解除阻塞写。
     */
    private Thread startWriteWatchdog(Socket socket, ProxyDispatch.StreamReply reply,
                                      AtomicLong lastProgress, AtomicBoolean finished, String doValue) {
        Thread watchdog = new Thread(() -> {
            try {
                while (!finished.get()) {
                    try {
                        Thread.sleep(500);
                    } catch (InterruptedException e) {
                        return;
                    }
                    if (finished.get()) return;
                    long idle = System.currentTimeMillis() - lastProgress.get();
                    if (idle > writeStallMs) {
                        log.log("PROXY stream stall do=" + doValue + " idle=" + idle + "ms -> close client");
                        closeQuietly(socket);
                        reply.abortUpstream();
                        return;
                    }
                }
            } finally {
                if (runtime != null) runtime.watchdogFinished();
            }
        }, "app-proxy-stream-watch");
        watchdog.setDaemon(true);
        if (runtime != null) runtime.watchdogStarted();
        watchdog.start();
        return watchdog;
    }

    private static Map<String, String> parseQuery(String target) {
        Map<String, String> params = new LinkedHashMap<>();
        int q = target.indexOf('?');
        if (q < 0 || q == target.length() - 1) return params;
        String query = target.substring(q + 1);
        for (String pair : query.split("&")) {
            if (pair.isEmpty()) continue;
            int eq = pair.indexOf('=');
            String rawKey = eq < 0 ? pair : pair.substring(0, eq);
            String rawValue = eq < 0 ? "" : pair.substring(eq + 1);
            String key = decodeComponent(rawKey);
            // url/h/headers 保留原始值（由 ProxyUrls/HlsProxy 做"只解一次"）
            String value = "url".equals(key) || "h".equals(key) || "headers".equals(key)
                    ? rawValue : decodeComponent(rawValue);
            if (!params.containsKey(key)) params.put(key, value);
        }
        return params;
    }

    private static String decodeComponent(String raw) {
        try {
            return URLDecoder.decode(raw, "UTF-8");
        } catch (Exception e) {
            return raw;
        }
    }

    private static String readLine(InputStream in, int cap) throws IOException {
        ByteArrayOutputStream buffer = new ByteArrayOutputStream(128);
        int previous = -1;
        while (true) {
            int b = in.read();
            if (b < 0) return buffer.size() == 0 ? null : buffer.toString("UTF-8");
            if (b == '\n') break;
            if (b == '\r') {
                previous = b;
                continue;
            }
            if (previous == '\r') buffer.write('\r');
            previous = b;
            buffer.write(b);
            if (buffer.size() > cap) return null;
        }
        return buffer.toString("UTF-8");
    }

    private void writeSimple(Socket socket, int status, String body) {
        write(socket, new ProxyDispatch.Result(
                status, "text/plain; charset=utf-8", body.getBytes(StandardCharsets.UTF_8)), false);
        closeQuietly(socket);
    }

    private static String reasonOf(int status) {
        switch (status) {
            case 200: return "OK";
            case 204: return "No Content";
            case 206: return "Partial Content";
            case 301: return "Moved Permanently";
            case 302: return "Found";
            case 304: return "Not Modified";
            case 400: return "Bad Request";
            case 403: return "Forbidden";
            case 404: return "Not Found";
            case 405: return "Method Not Allowed";
            case 413: return "Payload Too Large";
            case 416: return "Range Not Satisfiable";
            case 431: return "Request Header Fields Too Large";
            case 500: return "Internal Server Error";
            case 501: return "Not Implemented";
            case 502: return "Bad Gateway";
            case 503: return "Service Unavailable";
            default: return "Error";
        }
    }

    private static void closeQuietly(ServerSocket socket) {
        if (socket == null) return;
        try {
            socket.close();
        } catch (IOException ignored) {
        }
    }

    private static void closeQuietly(Socket socket) {
        if (socket == null) return;
        try {
            socket.close();
        } catch (IOException ignored) {
        }
    }
}