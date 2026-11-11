package com.m3catvod.catvod;

/**
 * P2-08A2：SniffLog 单元测试（纯 JDK，无 android 依赖）。
 *
 * <p>断言对象是 {@link SniffLog#start(String)} / {@link SniffLog#hit(String)} 的返回值，
 * 也就是 Sniffer.kt 实际写进 {@code Log.i} 的最终字符串，而不是内部辅助函数。
 */
public final class SniffLogSelfTest {

    private static int passed = 0;
    private static int failed = 0;

    public static void main(String[] args) {
        caseMediaSigned();
        caseNestedPage();
        caseLongHexPayload();
        caseMixedCaseParams();
        caseUrlEncoded();
        caseHostAndPort();
        casePlainMedia();
        caseInvalidAndEmpty();
        caseOpaqueExtension();
        caseLongHost();
        caseMiss();
        System.out.println();
        System.out.println("passed=" + passed + " failed=" + failed);
        System.out.println(failed == 0 ? "RESULT=PASS" : "RESULT=FAIL");
        if (failed != 0) {
            System.exit(1);
        }
    }

    // 1. 带 dis_k / dis_t 的媒体直链
    private static void caseMediaSigned() {
        String hex = "4a9396a487c5559f4bcfb6bd2cab7071";
        String url = "https://groupvideo.photo.qq.com/10002-1071_0bc33ublqaacr4afhbxnqrvc3xiexdoqfoca.f0.mp4"
                + "?dis_k=" + hex + "&dis_t=1794365139";
        String out = SniffLog.hit(url);
        want(out, "sniff hit: url(scheme=https,host=groupvideo.photo.qq.com,ext=mp4,len=" + url.length() + ")");
        deny(out, hex, "dis_k", "dis_t", "1794365139", "10002-1071_0bc33", "/10002");
    }

    // 2. 带嵌套 url 参数的嗅探页面地址
    private static void caseNestedPage() {
        String payload = "53F98150066845D65F6453C5CB4AC6280B65364BC260670B4F92844FC05A436C"
                + "F3EC64A93E1C692C6175D8270855D6D3";
        String url = "https://hhjx.hhplayer.com/?url=" + payload;
        String out = SniffLog.start(url);
        want(out, "sniff start: url(scheme=https,host=hhjx.hhplayer.com,ext=-,len=" + url.length() + ")");
        deny(out, payload, "url=", "53F981", "hhjx.hhplayer.com/?url");
    }

    // 3. 100+ 位十六进制载荷出现在 path 里
    private static void caseLongHexPayload() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 8; i++) {
            sb.append("0123456789abcdef");
        }
        String hex = sb.toString(); // 128 位
        String url = "https://cdn.example.com/" + hex + ".ts";
        String out = SniffLog.hit(url);
        want(out, "sniff hit: url(scheme=https,host=cdn.example.com,ext=ts,len=" + url.length() + ")");
        deny(out, hex, "0123456789abcdef", "/" + hex);
    }

    // 4. 参数名大小写混写（值仍不得出现）
    private static void caseMixedCaseParams() {
        String url = "HTTPS://CDN.Example.COM/Movie.M3U8?Sign=SECRET_SIGN&TOKEN=SECRET_TOKEN";
        String out = SniffLog.hit(url);
        want(out, "sniff hit: url(scheme=https,host=cdn.example.com,ext=m3u8,len=" + url.length() + ")");
        deny(out, "SECRET_SIGN", "SECRET_TOKEN", "Sign=", "TOKEN=", "/Movie.M3U8");
    }

    // 5. URL 编码 / 双重编码
    private static void caseUrlEncoded() {
        String url = "https://x.test/p%2Fsecret%252F.mp4?u=%252Fa%252Fb&k=SECRET_ENC";
        String out = SniffLog.hit(url);
        want(out, "sniff hit: url(scheme=https,host=x.test,ext=mp4,len=" + url.length() + ")");
        deny(out, "%2F", "%252F", "secret", "SECRET_ENC", "u=");
    }

    // 6. IPv4 / IPv6 / 带端口
    private static void caseHostAndPort() {
        String v4 = "http://127.0.0.1:9978/proxy?do=segment&url=https%3A%2F%2Fa.b%2Fc.ts";
        String o4 = SniffLog.hit(v4);
        want(o4, "sniff hit: url(scheme=http,host=127.0.0.1,port=9978,ext=-,len=" + v4.length() + ")");
        deny(o4, "do=segment", "/proxy", "a.b%2Fc.ts");

        String v6 = "http://[::1]:8080/seg/a.ts";
        String o6 = SniffLog.hit(v6);
        want(o6, "sniff hit: url(scheme=http,host=[::1],port=8080,ext=ts,len=" + v6.length() + ")");
        deny(o6, "/seg/a.ts");

        String v6np = "https://[2001:db8::1]/v/live.m3u8";
        String o6np = SniffLog.hit(v6np);
        want(o6np, "sniff hit: url(scheme=https,host=[2001:db8::1],ext=m3u8,len=" + v6np.length() + ")");
        deny(o6np, "/v/live");
    }

    // 7. 无查询参数的普通媒体地址
    private static void casePlainMedia() {
        String url = "https://cdn.example.com/live/stream.m3u8";
        String out = SniffLog.start(url);
        want(out, "sniff start: url(scheme=https,host=cdn.example.com,ext=m3u8,len=" + url.length() + ")");
        deny(out, "/live/stream");
    }

    // 8. 无效 URL 与空值
    private static void caseInvalidAndEmpty() {
        want(SniffLog.hit(null), "sniff hit: url(bad,len=0)");
        want(SniffLog.hit(""), "sniff hit: url(bad,len=0)");
        want(SniffLog.hit("   "), "sniff hit: url(bad,len=0)");
        want(SniffLog.start("not a url"), "sniff start: url(bad,len=9)");
        want(SniffLog.start("data:video/mp4;base64,AAAA"), "sniff start: url(bad,len=26)");
        want(SniffLog.start("ftp://cdn.example.com/a.mp4"), "sniff start: url(bad,len=27)");
        want(SniffLog.start("https://"), "sniff start: url(bad,len=8)");
        want(SniffLog.start("https://[::1/a.ts"), "sniff start: url(bad,len=17)");
    }

    // 9. 无扩展名 / 扩展名过长 / 非字母数字
    private static void caseOpaqueExtension() {
        String a = "https://v.test/path/seg-1234567";
        want(SniffLog.hit(a), "sniff hit: url(scheme=https,host=v.test,ext=-,len=" + a.length() + ")");

        String b = "https://v.test/a.verylongext";
        want(SniffLog.hit(b), "sniff hit: url(scheme=https,host=v.test,ext=-,len=" + b.length() + ")");

        String c = "https://v.test/a.mp4;token=SECRET_SEG";
        String oc = SniffLog.hit(c);
        want(oc, "sniff hit: url(scheme=https,host=v.test,ext=-,len=" + c.length() + ")");
        deny(oc, "SECRET_SEG", "token=");
    }

    // 10. 超长 host 只输出 host=long（防止载荷塞进 host 段）
    private static void caseLongHost() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 100; i++) {
            sb.append('a');
        }
        String url = "https://" + sb + ".com/x.mp4";
        String out = SniffLog.hit(url);
        want(out, "sniff hit: url(scheme=https,host=long,ext=mp4,len=" + url.length() + ")");
        deny(out, sb.toString());
    }

    // 11. P2-08A3：miss 路径（超时/失败）同样只输出结构
    private static void caseMiss() {
        String payload = "53F98150066845D65F6453C5CB4AC6280B65364BC260670B4F92844FC05A436C";
        String url = "https://hhjx.hhplayer.com/?url=" + payload;
        String out = SniffLog.miss(url);
        want(out, "sniff miss: url(scheme=https,host=hhjx.hhplayer.com,ext=-,len=" + url.length() + ")");
        deny(out, payload, "?url", "53F981", "/");

        want(SniffLog.miss(null), "sniff miss: url(bad,len=0)");
        want(SniffLog.miss(""), "sniff miss: url(bad,len=0)");
    }

    // ---- 断言辅助 ----

    private static void want(String actual, String expected) {
        if (expected.equals(actual)) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL want: " + expected);
            System.out.println("     got : " + actual);
        }
    }

    private static void deny(String actual, String... secrets) {
        for (String s : secrets) {
            if (s == null || s.isEmpty()) {
                continue;
            }
            if (actual.contains(s)) {
                failed++;
                System.out.println("FAIL leak <" + s + "> in: " + actual);
            } else {
                passed++;
            }
        }
    }
}
