package com.m3catvod.proxy;

/** 代理服务不可用时抛出的显式异常（禁止再生成 {@code 127.0.0.1:-1} 之类的无效 URL）。 */
public class ProxyUnavailableException extends IllegalStateException {

    public ProxyUnavailableException(String message) {
        super(message);
    }
}
