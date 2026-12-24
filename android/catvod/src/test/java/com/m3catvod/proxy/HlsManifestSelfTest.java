package com.m3catvod.proxy;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * HLS 清单代理自检（Batch B1）。
 *
 * <p>覆盖三类：
 * <ol>
 *   <li>纯文本重写：标签识别、相对/根相对/多级 ../、查询参数、编码、已包装、非法 URI、顺序保持；</li>
 *   <li>上游交互：真实本地 HTTP 服务 + {@link UpstreamTransport}（BOM、重定向 base、403/404/500、
 *       超大清单、非清单响应、取消）；</li>
 *   <li>HTTP 端到端：经 {@link ProxyServer} 真实端口取回清单，验证重写 URL 能还原原始 URI。</li>
 * </ol>
 *
 * <p>运行方式（JVM，无需 Android）：
 * <pre>
 * javac -encoding UTF-8 -d out_b1 com/m3catvod/proxy/*.java com/m3catvod/proxy/HlsManifestSelfTest.java
 * java -Dfile.encoding=UTF-8 -cp out_b1 com.m3catvod.proxy.HlsManifestSelfTest
 * </pre>
 */
public final class HlsManifestSelfTest {

    private static int passed = 0;
    private static int failed = 0;
    private static final List<String> failures = new ArrayList<>();

    public static void main(String[] args) throws Exception {
        long beganAt = System.currentTimeMillis();
        HlsProxy.setAllowLoopbackForTest(true);
        MediaStreamProxy.setAllowLoopbackForTest(true);

        ProxyRuntime runtime = new ProxyRuntime("127.0.0.1", "hls-selftest", line -> {
        });
        boolean started = runtime.start(0);
        int port = runtime.port();
        check("runtime started", started);
        check("runtime ready", runtime.isReady());
        check("runtime port assigned", port > 0);

        MiniServer upstream = new MiniServer();
        try {
            manifestBasics(runtime, port);
            manifestMediaAndKeys(runtime, port);
            manifestPaths(runtime, port);
            manifestSafety(runtime, port);
            upstreamBehaviours(runtime, upstream);
            endToEnd(runtime, port, upstream);
            dispatchContract(runtime);
            notReadyCase();
        } finally {
            upstream.close();
            runtime.stop();
        }

        long ms = System.currentTimeMillis() - beganAt;
        System.out.println();
        System.out.println("assertions: passed=" + passed + " failed=" + failed + " ms=" + ms);
        for (String failure : failures) System.out.println("FAILED: " + failure);
        System.out.println(failed == 0 ? "RESULT: PASS" : "RESULT: FAIL");
        if (failed > 0) System.exit(1);
    }

    // ---------------------------------------------------------------- master

    private static void manifestBasics(ProxyRuntime runtime, int port) throws Exception {
        URI base = URI.create("https://cdn.example.com/a/b/index.m3u8");

        String single = "#EXTM3U\n"
                + "#EXT-X-VERSION:3\n"
                + "#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=1280x720\n"
                + "media_1.m3u8\n";
        HlsManifest.Stats s1 = new HlsManifest.Stats();
        String out1 = HlsManifest.rewrite(single, base, runtime, null, s1);
        List<String> uris1 = uris(out1);
        check("master single: one uri rewritten", uris1.size() == 1);
        eq("master single: decoded", "https://cdn.example.com/a/b/media_1.m3u8", uris1.get(0));
        check("master single: stats", s1.manifestUris == 1 && s1.segmentUris == 0);
        check("master single: tag kept", out1.contains("#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=1280x720"));
        check("master single: local port", out1.contains("127.0.0.1:" + port + "/proxy?do=m3u8"));
        check("master single: no -1", !out1.contains(":-1"));

        String multi = "#EXTM3U\n"
                + "#EXT-X-STREAM-INF:BANDWIDTH=500000\n"
                + "low/index.m3u8\n"
                + "#EXT-X-STREAM-INF:BANDWIDTH=2000000\n"
                + "high/index.m3u8\n";
        HlsManifest.Stats s2 = new HlsManifest.Stats();
        String out2 = HlsManifest.rewrite(multi, base, runtime, null, s2);
        List<String> uris2 = uris(out2);
        check("master multi: two uris", uris2.size() == 2 && s2.manifestUris == 2);
        eq("master multi: first", "https://cdn.example.com/a/b/low/index.m3u8", uris2.get(0));
        eq("master multi: second", "https://cdn.example.com/a/b/high/index.m3u8", uris2.get(1));

        String media = "#EXTM3U\n"
                + "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aud\",NAME=\"English\",LANGUAGE=\"en\",URI=\"audio/en.m3u8\"\n"
                + "#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=120000,URI=\"iframe/index.m3u8\"\n"
                + "#EXT-X-IMAGE-STREAM-INF:BANDWIDTH=10000,URI=\"thumbs/index.m3u8\"\n"
                + "#EXT-X-RENDITION-REPORT:URI=\"../report/low.m3u8\",LAST-MSN=12\n";
        HlsManifest.Stats s3 = new HlsManifest.Stats();
        String out3 = HlsManifest.rewrite(media, base, runtime, null, s3);
        List<String> uris3 = uris(out3);
        check("media groups: four uris", uris3.size() == 4 && s3.manifestUris == 4);
        eq("media groups: audio", "https://cdn.example.com/a/b/audio/en.m3u8", uris3.get(0));
        eq("media groups: iframe", "https://cdn.example.com/a/b/iframe/index.m3u8", uris3.get(1));
        eq("media groups: image", "https://cdn.example.com/a/b/thumbs/index.m3u8", uris3.get(2));
        eq("media groups: rendition report", "https://cdn.example.com/a/report/low.m3u8", uris3.get(3));
        check("media groups: attrs kept", out3.contains("GROUP-ID=\"aud\"") && out3.contains("NAME=\"English\"")
                && out3.contains("LAST-MSN=12"));
        check("media groups: only URI value changed",
                out3.contains("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aud\",NAME=\"English\",LANGUAGE=\"en\",URI=\""));
    }

    // ------------------------------------------------------------ media/keys

    private static void manifestMediaAndKeys(ProxyRuntime runtime, int port) throws Exception {
        URI base = URI.create("https://cdn.example.com/live/stream/index.m3u8");

        String media = "#EXTM3U\n"
                + "#EXT-X-VERSION:6\n"
                + "#EXT-X-TARGETDURATION:6\n"
                + "#EXT-X-MEDIA-SEQUENCE:42\n"
                + "#EXTINF:6.006,\n"
                + "seg-42.ts\n"
                + "#EXT-X-DISCONTINUITY\n"
                + "#EXTINF:6.006,\n"
                + "seg-43.ts\n"
                + "#EXT-X-ENDLIST\n";
        HlsManifest.Stats s1 = new HlsManifest.Stats();
        String out1 = HlsManifest.rewrite(media, base, runtime, null, s1);
        List<String> uris1 = uris(out1);
        check("ts playlist: two segments", uris1.size() == 2 && s1.segmentUris == 2);
        eq("ts playlist: first", "https://cdn.example.com/live/stream/seg-42.ts", uris1.get(0));
        check("ts playlist: uses do=segment", out1.contains("do=segment"));
        check("ts playlist: no do=m3u8 for segments", !out1.contains("do=m3u8"));
        check("ts playlist: EXTINF untouched", out1.contains("#EXTINF:6.006,"));
        check("ts playlist: sequence untouched", out1.contains("#EXT-X-MEDIA-SEQUENCE:42"));
        check("ts playlist: discontinuity kept", out1.contains("#EXT-X-DISCONTINUITY"));
        check("ts playlist: endlist kept", out1.contains("#EXT-X-ENDLIST"));
        check("ts playlist: targetduration kept", out1.contains("#EXT-X-TARGETDURATION:6"));

        String fmp4 = "#EXTM3U\n"
                + "#EXT-X-MAP:URI=\"init.mp4\",BYTERANGE=\"720@0\"\n"
                + "#EXTINF:4.0,\n"
                + "#EXT-X-BYTERANGE:1000@720\n"
                + "seg.m4s\n";
        HlsManifest.Stats s2 = new HlsManifest.Stats();
        String out2 = HlsManifest.rewrite(fmp4, base, runtime, null, s2);
        List<String> uris2 = uris(out2);
        check("fmp4: map + segment", uris2.size() == 2 && s2.segmentUris == 2);
        eq("fmp4: init", "https://cdn.example.com/live/stream/init.mp4", uris2.get(0));
        check("fmp4: byterange kept", out2.contains("BYTERANGE=\"720@0\"") && out2.contains("#EXT-X-BYTERANGE:1000@720"));

        String keys = "#EXTM3U\n"
                + "#EXT-X-KEY:METHOD=AES-128,URI=\"key.bin\",IV=0x000102030405060708090A0B0C0D0E0F\n"
                + "#EXT-X-SESSION-KEY:METHOD=AES-128,URI=\"https://keys.example.net/session.bin\"\n"
                + "#EXT-X-PART:DURATION=1.0,URI=\"part1.mp4\"\n"
                + "#EXT-X-PRELOAD-HINT:TYPE=PART,URI=\"part2.mp4\"\n"
                + "#EXTINF:2.0,\n"
                + "seg1.ts\n";
        HlsManifest.Stats s3 = new HlsManifest.Stats();
        String out3 = HlsManifest.rewrite(keys, base, runtime, null, s3);
        List<String> uris3 = uris(out3);
        check("keys: five uris (4 key/map/part + 1 segment)", uris3.size() == 5 && s3.segmentUris == 5);
        eq("keys: aes key", "https://cdn.example.com/live/stream/key.bin", uris3.get(0));
        eq("keys: session key", "https://keys.example.net/session.bin", uris3.get(1));
        eq("keys: part", "https://cdn.example.com/live/stream/part1.mp4", uris3.get(2));
        eq("keys: preload hint", "https://cdn.example.com/live/stream/part2.mp4", uris3.get(3));
        eq("keys: media segment", "https://cdn.example.com/live/stream/seg1.ts", uris3.get(4));
        check("keys: IV kept", out3.contains("IV=0x000102030405060708090A0B0C0D0E0F"));
        check("keys: METHOD kept", out3.contains("METHOD=AES-128"));
        check("keys: key uses do=segment", out3.contains("do=segment"));
    }

    // ---------------------------------------------------------------- paths

    private static void manifestPaths(ProxyRuntime runtime, int port) throws Exception {
        URI base = URI.create("https://cdn.example.com/a/b/index.m3u8");

        String paths = "#EXTM3U\n"
                + "relative.ts\n"
                + "/root/absolute.ts\n"
                + "../../up/two.ts\n"
                + "./same.ts\n"
                + "sub/dir/deep.ts?token=abc&expires=123\n"
                + "https://other.example.org/abs/seg.ts?x=1\n";
        HlsManifest.Stats s = new HlsManifest.Stats();
        String out = HlsManifest.rewrite(paths, base, runtime, null, s);
        List<String> uris = uris(out);
        check("paths: six uris", uris.size() == 6);
        eq("paths: relative", "https://cdn.example.com/a/b/relative.ts", uris.get(0));
        eq("paths: root relative", "https://cdn.example.com/root/absolute.ts", uris.get(1));
        eq("paths: parent traversal", "https://cdn.example.com/up/two.ts", uris.get(2));
        eq("paths: dot slash", "https://cdn.example.com/a/b/same.ts", uris.get(3));
        eq("paths: query kept", "https://cdn.example.com/a/b/sub/dir/deep.ts?token=abc&expires=123", uris.get(4));
        eq("paths: cross host", "https://other.example.org/abs/seg.ts?x=1", uris.get(5));

        String encoded = "#EXTM3U\n"
                + "seg%2Fname.ts?a=%2F&b=%20x\n"
                + "plain%2520name.ts\n";
        HlsManifest.Stats s2 = new HlsManifest.Stats();
        String out2 = HlsManifest.rewrite(encoded, base, runtime, null, s2);
        List<String> uris2 = uris(out2);
        eq("encoding: %2F preserved once", "https://cdn.example.com/a/b/seg%2Fname.ts?a=%2F&b=%20x", uris2.get(0));
        eq("encoding: %2520 not double decoded", "https://cdn.example.com/a/b/plain%2520name.ts", uris2.get(1));
        check("encoding: no slash expansion", !uris2.get(0).contains("seg/name.ts"));
    }

    // --------------------------------------------------------------- safety

    private static void manifestSafety(ProxyRuntime runtime, int port) throws Exception {
        URI base = URI.create("https://cdn.example.com/a/index.m3u8");

        String local = "http://127.0.0.1:" + port + "/proxy?do=segment&url=https%3A%2F%2Fcdn.example.com%2Fa%2Fseg.ts";
        String already = "#EXTM3U\n" + local + "\n";
        HlsManifest.Stats s1 = new HlsManifest.Stats();
        String out1 = HlsManifest.rewrite(already, base, runtime, null, s1);
        check("already proxied: untouched", out1.trim().endsWith(local));
        check("already proxied: counted", s1.alreadyProxied == 1 && s1.segmentUris == 0);

        String illegal = "#EXTM3U\n"
                + "javascript:alert(1)\n"
                + "data:text/plain;base64,AAAA\n"
                + "file:///etc/passwd\n"
                + "#EXT-X-KEY:METHOD=NONE\n"
                + "ok.ts\n";
        HlsManifest.Stats s2 = new HlsManifest.Stats();
        String out2 = HlsManifest.rewrite(illegal, base, runtime, null, s2);
        check("illegal: javascript kept", out2.contains("javascript:alert(1)"));
        check("illegal: data kept", out2.contains("data:text/plain;base64,AAAA"));
        check("illegal: file kept", out2.contains("file:///etc/passwd"));
        check("illegal: skipped count", s2.skipped == 3 && s2.segmentUris == 1);
        check("illegal: only ok.ts rewritten", uris(out2).size() == 1);

        String ordered = "#EXTM3U\n"
                + "#EXT-X-VERSION:3\n"
                + "# comment line\n"
                + "#EXT-X-STREAM-INF:BANDWIDTH=1\n"
                + "a.m3u8\n"
                + "#EXT-X-STREAM-INF:BANDWIDTH=2\n"
                + "b.m3u8\n";
        HlsManifest.Stats s3 = new HlsManifest.Stats();
        String out3 = HlsManifest.rewrite(ordered, base, runtime, null, s3);
        String[] before = ordered.split("\n");
        String[] after = out3.split("\n");
        boolean sameShape = before.length == after.length;
        if (sameShape) {
            for (int i = 0; i < before.length; i++) {
                boolean isUri = isBareUri(before[i]);
                if (!isUri && !before[i].equals(after[i])) sameShape = false;
            }
        }
        check("order: line count and tag text preserved", sameShape);
        check("order: crlf untouched", HlsManifest.rewrite("#EXTM3U\r\na.ts\r\n", base, runtime, null, new HlsManifest.Stats()).contains("\r\n"));

        String bom = "\ufeff#EXTM3U\nseg.ts\n";
        HlsManifest.Stats s4 = new HlsManifest.Stats();
        String out4 = HlsManifest.rewrite(HlsManifest.stripBom(bom), base, runtime, null, s4);
        check("bom: stripped and rewritten", !out4.startsWith("\ufeff") && out4.startsWith("#EXTM3U") && uris(out4).size() == 1);
    }

    // -------------------------------------------------------------- upstream

    private static void upstreamBehaviours(ProxyRuntime runtime, MiniServer upstream) {
        String host = upstream.base();

        upstream.add("/v1/index.m3u8", 200, "application/vnd.apple.mpegurl",
                "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\nv2/index.m3u8\n");
        Map<String, String> p1 = params("m3u8", host + "/v1/index.m3u8");
        ProxyDispatch.Result r1 = ProxyDispatch.handle(p1, null, runtime);
        eq("upstream: 200 status", "200", String.valueOf(r1.status));
        check("upstream: content type", r1.contentType.contains("mpegurl"));
        List<String> uris1 = uris(r1.bodyText());
        eq("upstream: rewritten from real fetch", host + "/v1/v2/index.m3u8", uris1.get(0));

        upstream.add("/v2/index.m3u8", 200, "application/vnd.apple.mpegurl", "#EXTM3U\nseg1.ts\n");
        Map<String, String> p2 = params("m3u8", host + "/v2/index.m3u8");
        ProxyDispatch.Result r2 = ProxyDispatch.handle(p2, null, runtime);
        eq("upstream: media playlist", host + "/v2/seg1.ts", uris(r2.bodyText()).get(0));

        upstream.add("/bom.m3u8", 200, "application/vnd.apple.mpegurl", "\ufeff#EXTM3U\nseg.ts\n");
        ProxyDispatch.Result r3 = ProxyDispatch.handle(params("m3u8", host + "/bom.m3u8"), null, runtime);
        check("upstream: bom manifest ok", r3.status == 200 && !r3.bodyText().startsWith("\ufeff"));

        upstream.redirect("/redir.m3u8", "/v3/real.m3u8");
        upstream.add("/v3/real.m3u8", 200, "application/vnd.apple.mpegurl", "#EXTM3U\nseg.ts\n");
        ProxyDispatch.Result r4 = ProxyDispatch.handle(params("m3u8", host + "/redir.m3u8"), null, runtime);
        eq("upstream: redirect status", "200", String.valueOf(r4.status));
        eq("upstream: redirect base uri", host + "/v3/seg.ts", uris(r4.bodyText()).get(0));

        upstream.add("/s403", 403, "text/plain", "no");
        upstream.add("/s404", 404, "text/plain", "no");
        upstream.add("/s500", 500, "text/plain", "no");
        eq("upstream: 403 passthrough", "403",
                String.valueOf(ProxyDispatch.handle(params("m3u8", host + "/s403"), null, runtime).status));
        eq("upstream: 404 passthrough", "404",
                String.valueOf(ProxyDispatch.handle(params("m3u8", host + "/s404"), null, runtime).status));
        eq("upstream: 500 passthrough", "500",
                String.valueOf(ProxyDispatch.handle(params("m3u8", host + "/s500"), null, runtime).status));

        upstream.add("/html", 200, "text/html", "<html>nope</html>");
        eq("upstream: html rejected", "502",
                String.valueOf(ProxyDispatch.handle(params("m3u8", host + "/html"), null, runtime).status));

        upstream.add("/notplaylist", 200, "application/vnd.apple.mpegurl", "hello world");
        eq("upstream: not a playlist", "502",
                String.valueOf(ProxyDispatch.handle(params("m3u8", host + "/notplaylist"), null, runtime).status));

        upstream.add("/empty", 200, "application/vnd.apple.mpegurl", "");
        eq("upstream: empty", "502",
                String.valueOf(ProxyDispatch.handle(params("m3u8", host + "/empty"), null, runtime).status));

        upstream.addOversize("/huge.m3u8");
        long bigStart = System.currentTimeMillis();
        ProxyDispatch.Result r5 = ProxyDispatch.handle(params("m3u8", host + "/huge.m3u8"), null, runtime);
        eq("upstream: oversize rejected", "413", String.valueOf(r5.status));
        check("upstream: oversize fast", System.currentTimeMillis() - bigStart < 8000);

        // 站源把请求头以 base64 传进来时必须还原并继续向后传递
        java.util.Base64.Encoder b64 = java.util.Base64.getEncoder();
        String headerBlock = "User-Agent: M3CatVodTest/1.0\nReferer: https://vip.ffzy-plays.com/";
        String encoded = b64.encodeToString(headerBlock.getBytes(StandardCharsets.UTF_8));
        Map<String, String> withHeaders = new LinkedHashMap<>();
        withHeaders.put("do", "m3u8");
        withHeaders.put("url", ProxyUrls.encode(host + "/v1/index.m3u8"));
        withHeaders.put("headers", encoded);
        ProxyDispatch.Result r7 = ProxyDispatch.handle(withHeaders, null, runtime);
        eq("headers: status", "200", String.valueOf(r7.status));
        check("headers: opaque ticket propagated into rewritten uri", r7.bodyText().contains("&hc="));
        check("headers: raw header block absent from rewritten uri",
                !r7.bodyText().contains("&h=") && !r7.bodyText().contains(encoded));

        ProxyDispatch.CancelToken token = new ProxyDispatch.CancelToken();
        token.cancel();
        ProxyDispatch.Result r6 = ProxyDispatch.handle(params("m3u8", host + "/v1/index.m3u8"), token, runtime);
        check("upstream: cancelled not 200", r6.status != 200);
    }

    // ------------------------------------------------------------ end to end

    private static void endToEnd(ProxyRuntime runtime, int port, MiniServer upstream) throws Exception {
        upstream.add("/e2e/index.m3u8", 200, "application/vnd.apple.mpegurl",
                "#EXTM3U\n"
                        + "#EXT-X-STREAM-INF:BANDWIDTH=800000\n"
                        + "low/index.m3u8\n"
                        + "#EXT-X-STREAM-INF:BANDWIDTH=2000000\n"
                        + "high/index.m3u8\n");
        upstream.add("/e2e/low/seg1.ts", 200, "video/mp2t", "SEGMENT-PAYLOAD");
        String original = upstream.base() + "/e2e/index.m3u8";
        String localUrl = "http://127.0.0.1:" + port + "/proxy?do=m3u8&url=" + ProxyUrls.encode(original);

        HttpURLConnection conn = (HttpURLConnection) new URL(localUrl).openConnection();
        conn.setConnectTimeout(5000);
        conn.setReadTimeout(10000);
        int status = conn.getResponseCode();
        eq("e2e: http 200", "200", String.valueOf(status));
        String ct = conn.getContentType();
        check("e2e: manifest content type", ct != null && ct.toLowerCase(Locale.ROOT).contains("mpegurl"));
        String body = readAll(conn.getInputStream());
        conn.disconnect();
        List<String> uris = uris(body);
        check("e2e: two rewritten uris", uris.size() == 2);
        eq("e2e: first round trip", upstream.base() + "/e2e/low/index.m3u8", uris.get(0));
        eq("e2e: second round trip", upstream.base() + "/e2e/high/index.m3u8", uris.get(1));

        // B2-2a 起分片走真实流式代理：要么 200 转发字节，要么 502 明确报上游错误；
        // 关键判据是"不再返回 501 未实现"。
        String segmentUrl = "http://127.0.0.1:" + port + "/proxy?do=segment&url="
                + ProxyUrls.encode(upstream.base() + "/e2e/low/seg1.ts");
        HttpURLConnection seg = (HttpURLConnection) new URL(segmentUrl).openConnection();
        seg.setConnectTimeout(5000);
        int segStatus = seg.getResponseCode();
        check("e2e: segment handled, not 501 (status=" + segStatus + ")", segStatus != 501);
        eq("e2e: segment status 200", "200", String.valueOf(segStatus));
        eq("e2e: segment content type", "video/mp2t", seg.getContentType());
        check("e2e: segment bytes", readAll(seg.getInputStream()).equals("SEGMENT-PAYLOAD"));
        seg.disconnect();

        // HEAD 也要能拿到同样状态，不写 body
        HttpURLConnection head = (HttpURLConnection) new URL(localUrl).openConnection();
        head.setRequestMethod("HEAD");
        eq("e2e: head 200", "200", String.valueOf(head.getResponseCode()));
        head.disconnect();
    }

    // ------------------------------------------------------------- dispatch

    private static void dispatchContract(ProxyRuntime runtime) {
        eq("dispatch: missing do", "400",
                String.valueOf(ProxyDispatch.handle(new LinkedHashMap<>(), null, runtime).status));
        eq("dispatch: unknown do", "400",
                String.valueOf(ProxyDispatch.handle(params("whatever", "http://x/"), null, runtime).status));
        eq("dispatch: ck ok", "200",
                String.valueOf(ProxyDispatch.handle(params("ck", ""), null, runtime).status));
        eq("dispatch: segment 501", "501",
                String.valueOf(ProxyDispatch.handle(params("segment", "http://127.0.0.1/x.ts"), null, runtime).status));
        eq("dispatch: jar 501", "501",
                String.valueOf(ProxyDispatch.handle(params("jar", "http://127.0.0.1/j.jar"), null, runtime).status));
        eq("dispatch: drive 501", "501",
                String.valueOf(ProxyDispatch.handle(params("drive", "http://127.0.0.1/d"), null, runtime).status));
        eq("dispatch: m3u8 missing url", "400",
                String.valueOf(ProxyDispatch.handle(params("m3u8", ""), null, runtime).status));
        eq("dispatch: recursive rejected", "400",
                String.valueOf(ProxyDispatch.handle(
                        params("m3u8", "http://127.0.0.1:9978/proxy?do=m3u8&url=http%3A%2F%2Fa"), null, runtime).status));
        eq("dispatch: blocked upstream", "403",
                String.valueOf(ProxyDispatch.handle(
                        params("m3u8", "http://169.254.169.254/latest/meta-data/"), null, runtime).status));
        eq("dispatch: capability m3u8 implemented", "true",
                String.valueOf(ProxyDispatch.capabilityImplemented("m3u8")));
        eq("dispatch: capability segment implemented", "true",
                String.valueOf(ProxyDispatch.capabilityImplemented("segment")));
    }

    private static void notReadyCase() {
        ProxyRuntime dead = new ProxyRuntime("127.0.0.1", "hls-selftest", line -> {
        });
        ProxyDispatch.Result r = ProxyDispatch.handle(
                params("m3u8", "http://127.0.0.1:1/x.m3u8"), null, dead);
        eq("not ready: 503", "503", String.valueOf(r.status));

        ProxyDispatch.Result r2 = ProxyDispatch.handle(params("m3u8", "http://example.com/x.m3u8"), null, dead);
        eq("not ready: no upstream request", "503", String.valueOf(r2.status));
    }

    // ---------------------------------------------------------------- utils

    private static Map<String, String> params(String doValue, String url) {
        Map<String, String> map = new LinkedHashMap<>();
        map.put("do", doValue);
        if (url != null && !url.isEmpty()) map.put("url", ProxyUrls.encode(url));
        return map;
    }

    /** 从改写后的清单里取出所有 url= 参数，解一次并还原成原始 URI。 */
    private static List<String> uris(String manifest) {
        List<String> out = new ArrayList<>();
        int idx = 0;
        while (true) {
            int at = manifest.indexOf("url=", idx);
            if (at < 0) break;
            int start = at + 4;
            int end = start;
            while (end < manifest.length()) {
                char c = manifest.charAt(end);
                if (c == '&' || c == '"' || c == '\r' || c == '\n' || c == ' ') break;
                end++;
            }
            String value = manifest.substring(start, end);
            out.add(ProxyUrls.decodeOnce(value));
            idx = end;
        }
        return out;
    }

    private static boolean isBareUri(String line) {
        String t = line.trim();
        return !t.isEmpty() && !t.startsWith("#");
    }

    private static String readAll(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[4096];
        int n;
        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    private static void check(String name, boolean condition) {
        if (condition) {
            passed++;
        } else {
            failed++;
            failures.add(name);
        }
    }

    private static void eq(String name, String expected, String actual) {
        if (expected == null ? actual == null : expected.equals(actual)) {
            passed++;
        } else {
            failed++;
            failures.add(name + " (expected=" + expected + ", actual=" + actual + ")");
        }
    }

    // ----------------------------------------------------------- mini server

    /** 真实 HTTP 上游：只为自检提供清单、重定向与异常响应。 */
    private static final class MiniServer implements AutoCloseable {

        private final ServerSocket socket;
        private final Thread thread;
        private final Map<String, Response> routes = new LinkedHashMap<>();
        private final Map<String, String> redirects = new LinkedHashMap<>();
        private final AtomicBoolean running = new AtomicBoolean(true);

        MiniServer() throws IOException {
            socket = new ServerSocket(0, 32, InetAddress.getByName("127.0.0.1"));
            thread = new Thread(this::loop, "hls-test-upstream");
            thread.setDaemon(true);
            thread.start();
        }

        String base() {
            return "http://127.0.0.1:" + socket.getLocalPort();
        }

        void add(String path, int status, String contentType, String body) {
            routes.put(path, new Response(status, contentType, body.getBytes(StandardCharsets.UTF_8)));
        }

        void addOversize(String path) {
            StringBuilder sb = new StringBuilder("#EXTM3U\n");
            while (sb.length() < HlsManifest.MAX_MANIFEST_BYTES + 64 * 1024) sb.append("#EXT-X-COMMENT:padding\n");
            add(path, 200, "application/vnd.apple.mpegurl", sb.toString());
        }

        void redirect(String from, String to) {
            redirects.put(from, to);
        }

        private void loop() {
            while (running.get()) {
                try {
                    Socket client = socket.accept();
                    Thread worker = new Thread(() -> serve(client), "hls-test-worker");
                    worker.setDaemon(true);
                    worker.start();
                } catch (IOException e) {
                    if (!running.get()) return;
                }
            }
        }

        private void serve(Socket client) {
            try (Socket s = client) {
                BufferedReader reader = new BufferedReader(
                        new InputStreamReader(s.getInputStream(), StandardCharsets.ISO_8859_1));
                String requestLine = reader.readLine();
                if (requestLine == null) return;
                while (true) {
                    String line = reader.readLine();
                    if (line == null || line.isEmpty()) break;
                }
                String target = requestLine.split(" ")[1];
                String path = target.split("\\?")[0];
                OutputStream out = s.getOutputStream();
                String redirect = redirects.get(path);
                if (redirect != null) {
                    out.write(("HTTP/1.1 302 Found\r\nLocation: " + redirect
                            + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                            .getBytes(StandardCharsets.ISO_8859_1));
                    out.flush();
                    return;
                }
                Response response = routes.get(path);
                if (response == null) {
                    out.write("HTTP/1.1 404 Not Found\r\nContent-Type: text/plain\r\nContent-Length: 2\r\nConnection: close\r\n\r\nno"
                            .getBytes(StandardCharsets.ISO_8859_1));
                    out.flush();
                    return;
                }
                out.write(("HTTP/1.1 " + response.status + " OK\r\nContent-Type: " + response.contentType
                        + "\r\nContent-Length: " + response.body.length
                        + "\r\nConnection: close\r\n\r\n").getBytes(StandardCharsets.ISO_8859_1));
                out.write(response.body);
                out.flush();
            } catch (IOException ignored) {
                // 客户端提前断开
            }
        }

        @Override
        public void close() {
            running.set(false);
            try {
                socket.close();
            } catch (IOException ignored) {
            }
        }

        private static final class Response {
            final int status;
            final String contentType;
            final byte[] body;

            Response(int status, String contentType, byte[] body) {
                this.status = status;
                this.contentType = contentType;
                this.body = body;
            }
        }
    }
}
