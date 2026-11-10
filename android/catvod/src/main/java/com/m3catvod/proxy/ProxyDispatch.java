package com.m3catvod.proxy;

import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;

/**
 * 代理请求分发（Batch A：只做协议骨架与错误语义，不做任何上游转发）。
 *
 * <p>契约：
 * <ul>
 *   <li>{@code do=ck} → 200 "ok"（保留旧自检语义，6678 上的健康检查继续可用）；</li>
 *   <li>{@code do=m3u8|segment} → 501（能力已注册但本批未实现，绝不断开连接）；</li>
 *   <li>{@code do=jar|drive|danmu} → 501（能力未注册，明确拒绝）；</li>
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

    /** 已注册能力：direct 永远可用；hls/segment 已注册但本批返回 501。 */
    public static final Set<String> REGISTERED;

    static {
        Set<String> set = new LinkedHashSet<>();
        Collections.addAll(set, CAP_DIRECT, CAP_HLS, CAP_SEGMENT);
        REGISTERED = Collections.unmodifiableSet(set);
    }

    private ProxyDispatch() {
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

    /** 该 do 在本批是否真正实现了处理逻辑（Batch A 只有 ck）。 */
    public static boolean capabilityImplemented(String doValue) {
        return "ck".equals(doValue);
    }

    public static final class Result {
        public final int status;
        public final String contentType;
        public final byte[] body;

        Result(int status, String contentType, byte[] body) {
            this.status = status;
            this.contentType = contentType;
            this.body = body;
        }

        String bodyText() {
            return new String(body, StandardCharsets.UTF_8);
        }
    }

    private static Result text(int status, String body) {
        return new Result(status, "text/plain; charset=utf-8", body.getBytes(StandardCharsets.UTF_8));
    }

    /** 统一分发入口：HTTP 服务与 guard 的 6678 分发都走这里，语义只有一份。 */
    public static Result handle(Map<String, String> params) {
        String doValue = params == null ? null : params.get("do");
        if (doValue == null || doValue.trim().isEmpty()) return text(400, "missing do");
        doValue = doValue.trim();
        if ("ck".equals(doValue)) return text(200, "ok");
        String cap = capabilityOf(doValue);
        if (cap == null) return text(400, "unknown do: " + doValue);
        if (!REGISTERED.contains(cap)) return text(501, cap + " not supported");
        return text(501, cap + " not implemented in batch A");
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
}
