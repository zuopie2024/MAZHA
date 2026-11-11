package com.m3catvod.catvod;

import java.net.URI;

/**
 * P2-08A5：把网盘分享链接压成不含分享 ID 的日志摘要。
 *
 * <p>只服务于 {@code CatVodEngine} 的「PAN share found」一行日志：输出
 * {@code host=<主机> id.len=<分享 ID 长度>}，不输出 scheme、path、query、fragment，
 * 也不输出提取密码（pwd）、文件 ID（fid）等任何凭据。
 *
 * <p>刻意做成纯 JDK 类（不依赖 android/gson），这样可以在 JVM 上直接断言最终文本；
 * 不复用 {@code LogSafe} / {@code SniffLog}，避免扩大它们已验收的职责。
 */
final class PanLog {

    private PanLog() {
    }

    /**
     * @param shareUrl 形如 {@code https://pan.quark.cn/s/<分享ID>} 的分享链接；可为 null
     * @return {@code host=<主机小写> id.len=<分享 ID 长度>}；无法解析时 {@code host=? id.len=0}
     */
    static String shareSummary(String shareUrl) {
        if (shareUrl == null) {
            return "host=? id.len=0";
        }
        String raw = shareUrl.trim();
        if (raw.isEmpty()) {
            return "host=? id.len=0";
        }
        URI uri;
        try {
            uri = new URI(raw);
        } catch (Exception error) {
            return "host=? id.len=0";
        }
        String scheme = uri.getScheme();
        String host = uri.getHost();
        if (scheme == null || host == null || host.isEmpty()) {
            return "host=? id.len=0";
        }
        String lower = scheme.toLowerCase();
        if (!"http".equals(lower) && !"https".equals(lower)) {
            return "host=? id.len=0";
        }
        return "host=" + host.toLowerCase() + " id.len=" + shareIdLength(uri.getPath());
    }

    /** 分享 ID = 路径最后一段；只回长度，不回内容。 */
    private static int shareIdLength(String path) {
        if (path == null || path.isEmpty() || path.endsWith("/")) {
            return 0;
        }
        int slash = path.lastIndexOf('/');
        return path.length() - slash - 1;
    }
}
