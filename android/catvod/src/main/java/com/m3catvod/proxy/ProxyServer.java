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
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/**
 * 应用侧本地代理服务（Batch A：只提供 HTTP 骨架 + 明确错误语义，不做任何上游转发）。
 *
 * <p>约束：
 * <ul>
 *   <li>只绑定 {@code 127.0.0.1}（回环）；</li>
 *   <li>请求头总量上限 {@link ProxySecurity#MAX_HEADER_BYTES}，超限回 431；</li>
 *   <li>只接受 GET/HEAD，其它 405；</li>
 *   <li>未知 do 400、未注册/未实现 do 501，绝不 return null 或断开连接；</li>
 *   <li>响应始终带 Content-Length 与 Connection: close，便于客户端确定边界。</li>
 * </ul>
 */
public final class ProxyServer {

    /** 单连接读取超时。 */
    private static final int SOCKET_TIMEOUT_MS = 5000;

    /** 工作线程与排队上限：满了直接回 503，不无限堆积。 */
    private static final int WORKERS = 4;
    private static final int QUEUE_CAPACITY = 16;

    private final String bindHost;
    private final ProxyRuntime.LogSink log;
    private final ProxyRuntime runtime;
    private ServerSocket serverSocket;
    private Thread acceptThread;
    private ThreadPoolExecutor workers;
    private volatile boolean running;

    ProxyServer(String bindHost, ProxyRuntime.LogSink log, ProxyRuntime runtime) {
        this.bindHost = bindHost;
        this.log = log;
        this.runtime = runtime;
    }

    /**
     * 绑定端口并启动 accept 循环。
     *
     * @param preferredPort 首选端口；0 表示由系统分配
     * @return 实际绑定的端口
     * @throws IOException 绑定失败（端口被占用、地址不可用等）
     */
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
        this.workers = new ThreadPoolExecutor(
                WORKERS, WORKERS, 30, TimeUnit.SECONDS,
                new ArrayBlockingQueue<>(QUEUE_CAPACITY),
                r -> {
                    Thread t = new Thread(r, "app-proxy-worker");
                    t.setDaemon(true);
                    return t;
                },
                new ThreadPoolExecutor.AbortPolicy());
        this.running = true;
        this.acceptThread = new Thread(this::acceptLoop, "app-proxy-accept");
        this.acceptThread.setDaemon(true);
        this.acceptThread.start();
        return socket.getLocalPort();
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

    void stop() {
        running = false;
        ServerSocket socket = serverSocket;
        serverSocket = null;
        closeQuietly(socket);
        ThreadPoolExecutor pool = workers;
        workers = null;
        if (pool != null) {
            pool.shutdownNow();
            try {
                pool.awaitTermination(500, TimeUnit.MILLISECONDS);
            } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            }
        }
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
                workers.execute(() -> handle(client));
            } catch (RejectedExecutionException | NullPointerException e) {
                writeSimple(client, 503, "server busy");
            }
        }
    }

    private void handle(Socket client) {
        long started = System.currentTimeMillis();
        String doValue = "-";
        try (Socket socket = client) {
            socket.setSoTimeout(SOCKET_TIMEOUT_MS);
            InputStream in = socket.getInputStream();
            String requestLine = readLine(in, ProxySecurity.MAX_HEADER_BYTES);
            if (requestLine == null) {
                writeSimple(socket, 400, "empty request");
                return;
            }
            String[] parts = requestLine.split(" ");
            if (parts.length < 2) {
                writeSimple(socket, 400, "bad request line");
                return;
            }
            String method = parts[0];
            String target = parts[1];

            // 头部读取（有总量上限），Batch A 不使用但仍必须消费，避免污染连接状态
            int headerBytes = 0;
            while (true) {
                String header = readLine(in, ProxySecurity.MAX_HEADER_BYTES);
                if (header == null) break;
                if (header.isEmpty()) break;
                headerBytes += header.length();
                if (headerBytes > ProxySecurity.MAX_HEADER_BYTES) {
                    writeSimple(socket, 431, "request header too large");
                    return;
                }
            }

            if (!"GET".equals(method) && !"HEAD".equals(method)) {
                writeSimple(socket, 405, "method not allowed");
                return;
            }

            Map<String, String> params = parseQuery(target);
            doValue = params.containsKey("do") ? params.get("do") : "-";

            // 客户端断开（读返回 -1 / 连接异常）时取消上游请求，避免清单请求挂住线程
            ProxyDispatch.CancelToken token = new ProxyDispatch.CancelToken();
            Thread watcher = new Thread(() -> {
                try {
                    while (in.read() >= 0) {
                        // 客户端不会再发数据；读到 -1 说明对端已关闭
                    }
                } catch (Exception ignored) {
                    // 连接被重置 / socket 已关闭
                } finally {
                    token.cancel();
                }
            }, "app-proxy-client-watch");
            watcher.setDaemon(true);
            watcher.start();

            ProxyDispatch.Result result = ProxyDispatch.handle(params, token, runtime);
            write(socket, result, "HEAD".equals(method));
            log.log("PROXY request " + ProxySecurity.describeForLog(params)
                    + " status=" + result.status
                    + " ms=" + (System.currentTimeMillis() - started));
        } catch (SocketTimeoutException e) {
            log.log("PROXY request timeout do=" + doValue);
        } catch (Exception e) {
            log.log("PROXY request failed do=" + doValue + " err=" + e.getClass().getSimpleName());
        }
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
            // url 原始值保留（Batch B 会做"边解边停"），只对 do 之类的短参数解码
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

    /** 读取一行（\r\n 或 \n 结束），超过上限返回 null。 */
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
            if (previous == '\r') {
                // 单独的 \r 后跟普通字符：保留
                buffer.write('\r');
            }
            previous = b;
            buffer.write(b);
            if (buffer.size() > cap) return null;
        }
        return buffer.toString("UTF-8");
    }

    private static void write(Socket socket, ProxyDispatch.Result result, boolean headOnly) {
        String reason = reasonOf(result.status);
        try {
            OutputStream out = new BufferedOutputStream(socket.getOutputStream(), 1024);
            String head = "HTTP/1.1 " + result.status + " " + reason + "\r\n"
                    + "Content-Type: " + result.contentType + "\r\n"
                    + "Content-Length: " + result.body.length + "\r\n"
                    + "Cache-Control: no-store\r\n"
                    + "Connection: close\r\n\r\n";
            out.write(head.getBytes(StandardCharsets.UTF_8));
            if (!headOnly) out.write(result.body);
            out.flush();
        } catch (IOException ignored) {
            // 客户端提前断开：无需处理
        }
    }

    private static void writeSimple(Socket socket, int status, String body) {
        write(socket, new ProxyDispatch.Result(
                status, "text/plain; charset=utf-8", body.getBytes(StandardCharsets.UTF_8)), false);
    }

    private static String reasonOf(int status) {
        switch (status) {
            case 200:
                return "OK";
            case 400:
                return "Bad Request";
            case 403:
                return "Forbidden";
            case 405:
                return "Method Not Allowed";
            case 413:
                return "Payload Too Large";
            case 431:
                return "Request Header Fields Too Large";
            case 501:
                return "Not Implemented";
            case 502:
                return "Bad Gateway";
            case 503:
                return "Service Unavailable";
            default:
                return "Error";
        }
    }

    private static void closeQuietly(ServerSocket socket) {
        if (socket == null) return;
        try {
            socket.close();
        } catch (IOException ignored) {
        }
    }
}
