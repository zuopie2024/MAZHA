package com.github.catvod.net;

import okhttp3.HttpUrl;

/**
 * 宿主扩展点：把「URL 改写」注入内核 OkHttp 请求链。
 *
 * <p>内核原本的 {@link OkHttp#client()} 是静态缓存的，构建后无法再追加拦截器；
 * M3CatVod 需要一个域名改写表（订阅 {@code hosts} 字段 + 已知迁址域名），
 * 因此这里提供一个最小扩展点：宿主启动时注册改写函数，未注册时行为与上游完全一致。
 *
 * <p>这是本仓库对上游 catvod 的唯一功能性改动，记录见 {@code android/kernel/PATCHES.md}。
 */
public final class NetHooks {

    public interface UrlRewriter {
        /** @return 改写后的完整 URL；返回 null 或原值表示不改写 */
        String rewrite(String url);
    }

    private static volatile UrlRewriter hostRewriter;

    private NetHooks() {
    }

    public static void setHostRewriter(UrlRewriter rewriter) {
        hostRewriter = rewriter;
    }

    public static String rewrite(String url) {
        UrlRewriter rewriter = hostRewriter;
        if (rewriter == null || url == null || url.isEmpty()) return url;
        try {
            String target = rewriter.rewrite(url);
            return target == null || target.isEmpty() ? url : target;
        } catch (Throwable ignored) {
            return url;
        }
    }

    /** 便于拦截器直接改写 {@link HttpUrl}。 */
    public static HttpUrl rewrite(HttpUrl url) {
        if (url == null) return null;
        String target = rewrite(url.toString());
        if (target == null || target.equals(url.toString())) return url;
        HttpUrl parsed = HttpUrl.parse(target);
        return parsed == null ? url : parsed;
    }
}
