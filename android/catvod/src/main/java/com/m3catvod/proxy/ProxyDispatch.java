package com.m3catvod.proxy;

import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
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

    /** 该能力是否已真正实现（B1：ck 与 m3u8；segment 仍未实现）。 */
    public static boolean capabilityImplemented(String doValue) {
        return "ck".equals(doValue) || "m3u8".equals(doValue);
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

    public static Result handle(Map<String, String> params) {
        return handle(params, null, ProxyRuntime.get());
    }

    /** 统一分发入口：HTTP 服务与 guard 的 6678 分发都走这里，语义只有一份。 */
    public static Result handle(Map<String, String> params, CancelToken token) {
        return handle(params, token, ProxyRuntime.get());
    }

    public static Result handle(Map<String, String> params, CancelToken token, ProxyRuntime runtime) {
        String doValue = params == null ? null : params.get("do");
        if (doValue == null || doValue.trim().isEmpty()) return text(400, "missing do");
        doValue = doValue.trim();
        if ("ck".equals(doValue)) return text(200, "ok");
        String cap = capabilityOf(doValue);
        if (cap == null) return text(400, "unknown do: " + doValue);
        if (!REGISTERED.contains(cap)) return text(501, cap + " not supported");
        if (CAP_HLS.equals(cap)) return HlsProxy.handle(params, token, runtime);
        return text(501, cap + " not implemented in batch B1");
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
