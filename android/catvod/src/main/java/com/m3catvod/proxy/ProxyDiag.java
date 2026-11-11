package com.m3catvod.proxy;

import java.net.URI;

/**
 * SOURCE-P2-08B2-1：代理侧三个诊断事件（master / variant / segment）的最小出口。
 *
 * <p>原则：
 * <ul>
 *   <li><b>只上报结构，不上报地址</b>：只给 host（不含 path / query / 签名 / Cookie）；</li>
 *   <li><b>不阻塞媒体读取</b>：sink 为 null 时零成本返回；sink 内部异常一律吞掉，
 *       绝不影响代理响应；</li>
 *   <li><b>不参与业务判断</b>：这里只做「通知」，不改变任何返回值。</li>
 * </ul>
 *
 * <p>本类不依赖 android / gson，可在 JVM 直接单测（与 {@code LogSafe}/{@code SniffLog}/{@code PanLog} 同形态）。
 */
public final class ProxyDiag {

    /** 代理事件的最小字段集（与 Dart 侧 13 事件白名单一一对应）。 */
    public interface Sink {
        /**
         * @param evt        master | variant | segment
         * @param host       上游主机（小写，不含端口与路径）
         * @param status     HTTP 状态码（master/variant 固定 200）
         * @param bytes      负载字节数（master/variant 为清单入站字节；segment 为响应声明长度）
         * @param count      master=变体数，variant=分片数，segment=0
         * @param ms         代理处理耗时
         * @param range      客户端是否带 Range（仅 segment 有意义）
         * @param hasMap     清单是否含 EXT-X-MAP（仅 variant 有意义）
         * @param hasKey     清单是否含 EXT-X-KEY / SESSION-KEY（仅 variant 有意义）
         * @param byterange  清单是否含 EXT-X-BYTERANGE（仅 variant 有意义）
         * @param ctClass    媒体类型类别：ts | mp4 | other | -
         */
        void onProxyEvent(String evt, String host, int status, long bytes, int count, long ms,
                          boolean range, boolean hasMap, boolean hasKey, boolean byterange,
                          String ctClass);
    }

    public static final String EVT_MASTER = "master";
    public static final String EVT_VARIANT = "variant";
    public static final String EVT_SEGMENT = "segment";

    private static volatile Sink sink;

    private ProxyDiag() {
    }

    /** 注册/注销出口（null 表示断开）。 */
    public static void setSink(Sink next) {
        sink = next;
    }

    public static boolean hasSink() {
        return sink != null;
    }

    public static void master(String url, long bytes, int variantCount, long ms) {
        emit(EVT_MASTER, url, 200, bytes, variantCount, ms, false, false, false, false, "-");
    }

    public static void variant(String url, long bytes, int segments, long ms,
                               boolean hasMap, boolean hasKey, boolean byterange) {
        emit(EVT_VARIANT, url, 200, bytes, segments, ms, false, hasMap, hasKey, byterange, "-");
    }

    public static void segment(String url, int status, long bytes, long ms,
                              boolean hasRange, String ctClass) {
        emit(EVT_SEGMENT, url, status, bytes, 0, ms, hasRange, false, false, false, ctClass);
    }

    private static void emit(String evt, String url, int status, long bytes, int count, long ms,
                            boolean range, boolean hasMap, boolean hasKey, boolean byterange,
                            String ctClass) {
        final Sink s = sink;
        if (s == null) {
            return;
        }
        try {
            s.onProxyEvent(evt, hostOf(url), status, bytes, count, ms,
                    range, hasMap, hasKey, byterange, ctClass);
        } catch (Throwable ignored) {
            // 诊断永远不能影响代理：任何异常都在这里终止
        }
    }

    /** 只取主机名（小写、无端口、无 path/query）；解析失败返回空串。 */
    public static String hostOf(String url) {
        if (url == null || url.isEmpty()) {
            return "";
        }
        try {
            URI uri = URI.create(url);
            String host = uri.getHost();
            return host == null ? "" : host.toLowerCase(java.util.Locale.ROOT);
        } catch (Throwable ignored) {
            return "";
        }
    }

    /** 清单标签快速判定：只在 variant 事件上用一次，逐个 indexOf，不解析、不改写。 */
    public static boolean containsTag(String manifest, String tag) {
        return manifest != null && tag != null && manifest.contains(tag);
    }

    /** Content-Type → 粗类别（不输出原始头，避免把站点特征写进诊断）。 */
    public static String ctClassOf(String contentType) {
        if (contentType == null) {
            return "other";
        }
        String ct = contentType.toLowerCase(java.util.Locale.ROOT);
        if (ct.contains("mp2t")) {
            return "ts";
        }
        if (ct.contains("mp4")) {
            return "mp4";
        }
        return "other";
    }
}
