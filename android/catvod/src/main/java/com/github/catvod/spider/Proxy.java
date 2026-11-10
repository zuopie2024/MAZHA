package com.github.catvod.spider;

import com.m3catvod.proxy.ProxyDispatch;

import java.util.Map;

/**
 * 应用侧代理入口（guard 的 6678 与 {@code ProxyServer} 共用同一份分发语义）。
 *
 * <p>Batch A：只保留 {@code do=ck} 的 200 "ok"，其余请求返回明确的 400/501，
 * 不再 {@code return null}（旧实现会让服务器直接断开连接，客户端只能看到
 * {@code Connection closed before full header was received}）。
 */
public class Proxy {

    public static Object[] proxy(Map<String, String> params) {
        return ProxyDispatch.toGuardArray(ProxyDispatch.handle(params));
    }
}
