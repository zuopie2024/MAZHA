package com.m3catvod.proxy;

import java.io.ByteArrayInputStream;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * 代理请求分发。
 *
 * <p>契约（Batch B1）：
 * <ul>
 *   <li>{@code do=ck} → 200 "ok"（旧自检语义保留）；</li>
 *   <li>{@code do=m3u8} → 真实实现：取上游清单并重写 URI（见 {@link HlsProxy}）；</li>
 *   <li>{@code do=segment} → 501（B1 只重写、不转发内容）；</li>
 *   <li>{@code do=jar|drive|danmu} → 501（能力未注册）；</li>
 *   <li>缺 do / 未知 do → 400。</li>
 * </ul>
 */
public final class ProxyDispatch {

    public static final String CAP_DIRECT = "direct";
    public static final String CAP_HLS = "hls_proxy";
    public static final String CAP_SEGMENT = "segment_proxy";
    public static final String CAP_JAR = "jar_proxy";
    public static final String CAP_DRIVE = "drive_proxy";
    public static final String CAP_DANMU = "danmu_proxy";

    /** 已注册能力：direct 永远可用；hls 已实现；segment 已注册但本批 501。 */
    public static final Set<String> REGISTERED;

    static {
        Set<String> set = new LinkedHashSet<>();
        Collections.addAll(set, CAP_DIRECT, CAP_HLS, CAP_SEGMENT);
        REGISTERED = Collections.unmodifiableSet(set);
    }

    private static volatile ProxyRuntime.LogSink logSink = System.out::println;

    private ProxyDispatch() {
    }

    static void setLogSink(ProxyRuntime.LogSink sink) {
        if (sink != null) logSink = sink;
    }

    static void log(String line) {
        try {
            logSink.log(line);
        } catch (Exception ignored) {
            // 日志失败不影响请求
        }
    }

    /** 客户端断开 / 服务停止时用来打断上游请求。 */
    public static final class CancelToken {
        public final AtomicBoolean flag = new AtomicBoolean(false);

        public void cancel() {
            flag.set(true);
        }

        public boolean isCancelled() {
            return flag.get();
        }
    }

    /** do → 能力名；未知返回 null。 */
    public static String capabilityOf(String doValue) {
        if (doValue == null) return null;
        switch (doValue) {
            case "ck":
                return "health_check";
            case "m3u8":
                return CAP_HLS;
            case "segment":
                return CAP_SEGMENT;
            case "jar":
                return CAP_JAR;
            case "drive":
                return CAP_DRIVE;
            case "danmu":
                return CAP_DANMU;
            default:
                return null;
        }
    }

    /** 该 do 对应的能力是否注册为"存在"。 */
    public static boolean capabilityRegistered(String doValue) {
        String cap = capabilityOf(doValue);
        return cap != null && ("health_check".equals(cap) || REGISTERED.contains(cap));
    }

    /** 该能力是否已真正实现（B2-2a：ck / m3u8 / segment）。 */
    public static boolean capabilityImplemented(String doValue) {
        return "ck".equals(doValue) || "m3u8".equals(doValue) || "segment".equals(doValue);
    }

    public static final class Result {
        public final int status;
        public final String contentType;
        public final byte[] body;

        Result(int status, String contentType, byte[] body) {
            this.status = status;
            this.contentType = contentType;
            this.body = body == null ? new byte[0] : body;
        }

        String bodyText() {
            return new String(body, StandardCharsets.UTF_8);
        }
    }

    static Result text(int status, String body) {
        return new Result(status, "text/plain; charset=utf-8", body.getBytes(StandardCharsets.UTF_8));
    }

    static Result raw(int status, String contentType, byte[] body) {
        return new Result(status, contentType, body);
    }

    /**
     * 流式响应（Batch B2-2a）：正文不物化，交给 {@link ProxyServer} 边读边写。
     *
     * <p>定界规则：{@code contentLength >= 0} 表示已声明定长；{@code -1} 表示长度未知，
     * 下游必须用 {@code Connection: close} 的 EOF 定界。定界在写头时一次性决定，之后不可切换。
     */
    public static final class StreamReply {
        public final int status;
        public final String contentType;
        public final Map<String, String> headers = new LinkedHashMap<>();
        public final InputStream body;
        public final long contentLength;
        public final Closeable resource;

        private StreamReply(int status, String contentType, InputStream body,
                            long contentLength, Closeable resource) {
            this.status = status;
            this.contentType = contentType;
            this.body = body;
            this.contentLength = contentLength;
            this.resource = resource;
        }

        /** 小体（错误文案）走定长缓冲，与流式路径共用同一写出逻辑。 */
        static StreamReply of(int status, String contentType, String text) {
            byte[] bytes = text == null ? new byte[0] : text.getBytes(StandardCharsets.UTF_8);
            return new StreamReply(status, contentType, new ByteArrayInputStream(bytes), bytes.length, null);
        }

        static StreamReply stream(int status, String contentType, InputStream body,
                                  long contentLength, Closeable resource) {
            return new StreamReply(status, contentType, body, contentLength, resource);
        }

        static StreamReply stream(int status, String contentType, InputStream body,
                                  long contentLength, Closeable resource, Map<String, String> extra) {
            StreamReply reply = new StreamReply(status, contentType, body, contentLength, resource);
            if (extra != null) reply.headers.putAll(extra);
            return reply;
        }

        boolean isStreaming() {
            return resource != null;
        }

        /** 看门狗用：只打断上游 socket，让阻塞中的读立刻返回（不等待正文读完）。 */
        public void abortUpstream() {
            if (resource instanceof UpstreamTransport.Response) {
                ((UpstreamTransport.Response) resource).abort();
            }
        }

        /** 幂等关闭：先关正文流，再关上游资源（通常是 UpstreamTransport.Response）。 */
        public void close() {
            try {
                if (body != null) body.close();
            } catch (IOException ignored) {
            }
            try {
                if (resource != null) resource.close();
            } catch (IOException ignored) {
            }
        }
    }

    /** 一次请求的最终形态：要么是缓冲结果，要么是流式结果。 */
    public static final class Reply {
        public final Result result;
        public final StreamReply stream;

        private Reply(Result result, StreamReply stream) {
            this.result = result;
            this.stream = stream;
        }
    }

    public static Result handle(Map<String, String> params) {
        return handle(params, null, ProxyRuntime.get());
    }

    /** 统一分发入口：HTTP 服务与 guard 的 6678 分发都走这里，语义只有一份。 */
    public static Result handle(Map<String, String> params, CancelToken token) {
        return handle(params, token, ProxyRuntime.get());
    }

    /**
     * 缓冲入口（guard 的 6678 与旧调用方用它）：分片不走这里，避免把大文件物化。
     */
    public static Result handle(Map<String, String> params, CancelToken token, ProxyRuntime runtime) {
        String doValue = params == null ? null : params.get("do");
        if (doValue == null || doValue.trim().isEmpty()) return text(400, "missing do");
        doValue = doValue.trim();
        if ("ck".equals(doValue)) return text(200, "ok");
        String cap = capabilityOf(doValue);
        if (cap == null) return text(400, "unknown do: " + doValue);
        if (!REGISTERED.contains(cap)) return text(501, cap + " not supported");
        if (CAP_HLS.equals(cap)) return HlsProxy.handle(params, token, runtime);
        if (CAP_SEGMENT.equals(cap)) {
            // guard 这条路径没有流式写出能力：明确说明，绝不整体缓冲分片
            return text(501, "segment_proxy streams only through the app proxy (port " + safePort(runtime) + ")");
        }
        return text(501, cap + " not implemented in batch B2-2a");
    }

    /**
     * 统一入口（应用侧 HTTP 服务用）：清单走缓冲，分片走流式。
     *
     * @param clientHeaders 客户端请求头（只取 {@code Range} / {@code If-Range} / {@code :method}）
     */
    public static Reply reply(Map<String, String> params, CancelToken token, ProxyRuntime runtime,
                              Map<String, String> clientHeaders) {
        String doValue = params == null ? null : params.get("do");
        if (doValue == null || doValue.trim().isEmpty()) return buffered(text(400, "missing do"));
        doValue = doValue.trim();
        if ("ck".equals(doValue)) return buffered(text(200, "ok"));
        String cap = capabilityOf(doValue);
        if (cap == null) return buffered(text(400, "unknown do: " + doValue));
        if (!REGISTERED.contains(cap)) return buffered(text(501, cap + " not supported"));
        if (CAP_HLS.equals(cap)) return buffered(HlsProxy.handle(params, token, runtime));
        if (CAP_SEGMENT.equals(cap)) {
            return new Reply(null, MediaStreamProxy.handle(params, token, runtime, clientHeaders));
        }
        return buffered(text(501, cap + " not implemented in batch B2-2a"));
    }

    private static Reply buffered(Result result) {
        return new Reply(result, null);
    }

    private static String safePort(ProxyRuntime runtime) {
        try {
            return runtime == null ? "-" : String.valueOf(runtime.port());
        } catch (Exception e) {
            return "-";
        }
    }

    /**
     * 兼容 guard 的 {@code Object[]{status, contentType, InputStream}} 契约。
     *
     * <p>返回非 null，保证 6678 上的未知/未实现请求得到明确状态码而不是被断开。
     */
    public static Object[] toGuardArray(Result result) {
        return new Object[]{
                result.status,
                result.contentType,
                new ByteArrayInputStream(result.body)
        };
    }

    /** 生成 guard 需要的空结果（异常兜底）。 */
    static Object[] errorArray(int status, String message) {
        return toGuardArray(text(status, message));
    }
}
