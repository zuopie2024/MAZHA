package com.m3catvod.proxy;

import java.io.IOException;
import java.net.URI;
import java.util.Locale;
import java.util.Map;

/**
 * HLS 清单解析与 URI 重写（Batch B1：只做清单，不做分片内容）。
 *
 * <p>原则：<b>除 URI 字段外，清单原文一个字节都不动</b>——标签顺序、`EXTINF` 时长、
 * `EXT-X-BYTERANGE`、`EXT-X-MEDIA-SEQUENCE`、`EXT-X-TARGETDURATION`、
 * `EXT-X-DISCONTINUITY`、`EXT-X-ENDLIST`、注释、空行、换行风格（CRLF/LF）全部保留。
 *
 * <p>URI 分类：
 * <ul>
 *   <li>播放列表（→ {@code do=m3u8}）：`EXT-X-STREAM-INF` 下一行、`I-FRAME-STREAM-INF`、
 *       `MEDIA`、`IMAGE-STREAM-INF`、`RENDITION-REPORT` 的 URI 属性；</li>
 *   <li>资源（→ {@code do=segment}，本批只重写、请求仍 501）：`EXT-X-KEY`、`SESSION-KEY`、
 *       `MAP`、`PART`、`PRELOAD-HINT`，以及普通分片行。</li>
 * </ul>
 */
public final class HlsManifest {

    /** 清单大小上限：2 MiB。真实清单最大也就几百 KB（560 KB 那类已经很少见）。 */
    public static final int MAX_MANIFEST_BYTES = 2 * 1024 * 1024;

    public static final String CONTENT_TYPE = "application/vnd.apple.mpegurl";

    private HlsManifest() {
    }

    public static final class Stats {
        public int manifestUris;
        public int segmentUris;
        public int skipped;
        public int alreadyProxied;

        @Override
        public String toString() {
            return "manifest=" + manifestUris + " segment=" + segmentUris
                    + " skipped=" + skipped + " already=" + alreadyProxied;
        }
    }

    /**
     * 重写清单。
     *
     * @param text    原始清单（调用方已去 BOM）
     * @param baseUri 真实 base（重定向后的最终 URL）
     * @param runtime 必须 READY，否则抛 {@link ProxyUnavailableException}
     * @param headers 需要带上的上游请求头（可为空）
     */
    public static String rewrite(String text, URI baseUri, ProxyRuntime runtime,
                                 Map<String, String> headers, Stats stats) throws IOException {
        if (text == null) throw new IOException("empty manifest");
        if (baseUri == null) throw new IOException("missing base uri");
        Stats s = stats == null ? new Stats() : stats;
        StringBuilder out = new StringBuilder(text.length() + 256);

        String pendingVariantPrefix = null;   // EXT-X-STREAM-INF 之后的第一条非空行
        int i = 0;
        while (i < text.length()) {
            int lineEnd = i;
            while (lineEnd < text.length() && text.charAt(lineEnd) != '\n' && text.charAt(lineEnd) != '\r') {
                lineEnd++;
            }
            String line = text.substring(i, lineEnd);
            int termStart = lineEnd;
            if (lineEnd < text.length()) {
                if (text.charAt(lineEnd) == '\r' && lineEnd + 1 < text.length() && text.charAt(lineEnd + 1) == '\n') {
                    lineEnd += 2;
                } else {
                    lineEnd += 1;
                }
            }
            String terminator = text.substring(termStart, lineEnd);
            i = lineEnd;

            String trimmed = line.trim();
            String rewrittenLine = line;

            if (pendingVariantPrefix != null) {
                if (trimmed.isEmpty() || trimmed.startsWith("#")) {
                    // 空行/注释不算 URI 行，继续等
                } else {
                    String rewritten = rewriteUri(trimmed, baseUri, runtime, headers, true, s);
                    rewrittenLine = pendingVariantPrefix + rewritten;
                    pendingVariantPrefix = null;
                }
            } else if (trimmed.isEmpty()) {
                // 原样
            } else if (trimmed.startsWith("#")) {
                String upper = trimmed.toUpperCase(Locale.ROOT);
                if (upper.startsWith("#EXT-X-STREAM-INF")) {
                    pendingVariantPrefix = line.substring(0, line.indexOf('#'));
                } else if (upper.startsWith("#EXT-X-I-FRAME-STREAM-INF:")
                        || upper.startsWith("#EXT-X-MEDIA:")
                        || upper.startsWith("#EXT-X-IMAGE-STREAM-INF:")
                        || upper.startsWith("#EXT-X-RENDITION-REPORT:")) {
                    rewrittenLine = rewriteUriAttribute(line, baseUri, runtime, headers, true, s);
                } else if (upper.startsWith("#EXT-X-KEY:")
                        || upper.startsWith("#EXT-X-SESSION-KEY:")
                        || upper.startsWith("#EXT-X-MAP:")
                        || upper.startsWith("#EXT-X-PART:")
                        || upper.startsWith("#EXT-X-PRELOAD-HINT:")) {
                    rewrittenLine = rewriteUriAttribute(line, baseUri, runtime, headers, false, s);
                }
                // 其它标签原样
            } else {
                rewrittenLine = rewriteUri(trimmed, baseUri, runtime, headers, false, s,
                        line.substring(0, line.indexOf(trimmed.charAt(0))));
            }

            out.append(rewrittenLine).append(terminator);
        }
        return out.toString();
    }

    /** 只替换 `URI="…"` 引号内的内容，其余字节（METHOD/IV/BYTERANGE 等）不动。 */
    private static String rewriteUriAttribute(String line, URI baseUri, ProxyRuntime runtime,
                                              Map<String, String> headers, boolean playlist, Stats s) {
        int idx = indexOfUriAttribute(line);
        if (idx < 0) return line;
        int valueStart = idx + 5; // 跳过 `URI="` 这五个字符（含左引号）
        int quoteEnd = line.indexOf('"', valueStart);
        if (quoteEnd < 0) return line;
        String uriText = line.substring(valueStart, quoteEnd);
        String rewritten = rewriteUri(uriText, baseUri, runtime, headers, playlist, s);
        if (rewritten.equals(uriText)) return line;
        return line.substring(0, valueStart) + rewritten + line.substring(quoteEnd);
    }

    private static int indexOfUriAttribute(String line) {
        String upper = line.toUpperCase(Locale.ROOT);
        int from = 0;
        while (true) {
            int at = upper.indexOf("URI=\"", from);
            if (at < 0) return -1;
            // 必须是属性边界：前一个非空白字符是 ':' 或 ','
            int p = at - 1;
            while (p >= 0 && (line.charAt(p) == ' ' || line.charAt(p) == '\t')) p--;
            if (p < 0 || line.charAt(p) == ':' || line.charAt(p) == ',') return at;
            from = at + 4;
        }
    }

    private static String rewriteUri(String uriText, URI baseUri, ProxyRuntime runtime,
                                     Map<String, String> headers, boolean playlist, Stats s) {
        return rewriteUri(uriText, baseUri, runtime, headers, playlist, s, "");
    }

    /**
     * 解析并重写单个 URI。
     *
     * <p>解析规则：绝对 URI 直接用；相对/根相对/`../` 交给 {@link URI#resolve}；
     * 查询参数与百分号编码保持原样（<b>不做二次解码</b>）。
     */
    private static String rewriteUri(String uriText, URI baseUri, ProxyRuntime runtime,
                                     Map<String, String> headers, boolean playlist, Stats s,
                                     String leading) {
        String raw = uriText.trim();
        if (raw.isEmpty()) {
            s.skipped++;
            return uriText;
        }
        if (ProxyUrls.isLocalProxy(raw)) {
            // 已经是本地代理地址：不重复包装
            s.alreadyProxied++;
            return uriText;
        }
        URI resolved;
        try {
            resolved = baseUri.resolve(new URI(raw));
        } catch (Exception e) {
            s.skipped++;
            return uriText;
        }
        if (!ProxyUrls.isHttpUri(resolved)) {
            // data:/skd:/blob: 等非 HTTP 目标不改写，避免伪造不可播放地址
            s.skipped++;
            return uriText;
        }
        String target = resolved.toString();
        String local = playlist
                ? ProxyUrls.manifestUrl(runtime, target, headers)
                : ProxyUrls.segmentUrl(runtime, target, headers);
        if (playlist) {
            s.manifestUris++;
        } else {
            s.segmentUris++;
        }
        return leading + local;
    }

    /** 去掉 UTF-8 BOM（清单里确实存在），返回去 BOM 后的文本。 */
    public static String stripBom(String text) {
        if (text == null) return null;
        if (!text.isEmpty() && text.charAt(0) == '\uFEFF') return text.substring(1);
        return text;
    }
}
