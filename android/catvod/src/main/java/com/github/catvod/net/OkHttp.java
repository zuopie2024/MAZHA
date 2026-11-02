package com.github.catvod.net;

import java.io.IOException;
import java.util.Map;
import java.util.concurrent.TimeUnit;

import okhttp3.Call;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;
import okhttp3.ResponseBody;

/**
 * 补齐 catvod 内核依赖但官方仓库放在 App 模块里的 {@code OkHttp} 工具类。
 *
 * 官方 jar 里的 {@code com.github.catvod.net.Net} 会 `invokestatic OkHttp.client()`，
 * 这个类在 TVBox 里由 app 模块提供；我们把它补在自己的 catvod 模块里，
 * 顺便统一 UA / 超时 / 重定向（源站对 UA 和超时有要求）。
 */
public final class OkHttp {

    private static final String UA =
            "Mozilla/5.0 (Linux; Android 15; M3CatVod) AppleWebKit/537.36 "
                    + "(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36";

    private static volatile OkHttpClient client;

    private OkHttp() {
    }

    public static OkHttpClient client() {
        if (client == null) {
            synchronized (OkHttp.class) {
                if (client == null) {
                    client = new OkHttpClient.Builder()
                            .connectTimeout(15, TimeUnit.SECONDS)
                            .readTimeout(35, TimeUnit.SECONDS)
                            .writeTimeout(20, TimeUnit.SECONDS)
                            .followRedirects(true)
                            .followSslRedirects(true)
                            .addInterceptor(chain -> {
                                Request request = chain.request();
                                // 观察 spider 真正请求的域名（排查源站迁址/宕机），
                                // 顺便按 HostMap 做域名替换（源站换域名时不用改 jar）
                                android.util.Log.i(
                                        "M3CatVod/Http",
                                        "host=" + request.url().host()
                                                + " path=" + request.url().encodedPath());
                                String original = request.url().toString();
                                String target = HostMap.rewrite(original);
                                if (!target.equals(original)) {
                                    android.util.Log.i("M3CatVod/Http", "rewrite -> " + target);
                                    request = request.newBuilder().url(target).build();
                                }
                                if (request.header("User-Agent") == null) {
                                    request = request.newBuilder()
                                            .header("User-Agent", UA)
                                            .build();
                                }
                                return chain.proceed(request);
                            })
                            .build();
                }
            }
        }
        return client;
    }

    public static Request request(String url) {
        return new Request.Builder().url(url).header("User-Agent", UA).build();
    }

    public static Request request(String url, Map<String, String> headers) {
        Request.Builder builder = new Request.Builder()
                .url(url)
                .header("User-Agent", UA);
        if (headers != null) {
            for (Map.Entry<String, String> entry : headers.entrySet()) {
                if (entry.getKey() != null && entry.getValue() != null) {
                    builder.header(entry.getKey(), entry.getValue());
                }
            }
        }
        return builder.build();
    }

    public static Call newCall(String url) {
        return client().newCall(request(url));
    }

    public static Call newCall(String url, Map<String, String> headers) {
        return client().newCall(request(url, headers));
    }

    public static Call newCall(Request request) {
        return client().newCall(request);
    }

    public static String string(String url) {
        return string(url, null);
    }

    public static String string(String url, Map<String, String> headers) {
        try (Response response = newCall(url, headers).execute()) {
            ResponseBody body = response.body();
            return body == null ? "" : body.string();
        } catch (IOException error) {
            return "";
        }
    }

    public static String post(String url, String body, Map<String, String> headers) {
        try {
            Request.Builder builder = request(url, headers).newBuilder();
            builder.post(RequestBody.create(
                    body == null ? "" : body,
                    okhttp3.MediaType.parse("application/json; charset=utf-8")
            ));
            try (Response response = client().newCall(builder.build()).execute()) {
                ResponseBody responseBody = response.body();
                return responseBody == null ? "" : responseBody.string();
            }
        } catch (IOException error) {
            return "";
        }
    }
}
