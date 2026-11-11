package com.m3catvod.catvod;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * P2-08A 回归测试：播放日志脱敏。
 *
 * <p>被测对象是 {@code CatVodEngine.player()} 里**实际交给 Log.i 的那两行文本**
 * （{@link LogSafe#playerRequest} / {@link LogSafe#playerResult}）。
 * 断言分两类：
 * <ul>
 *   <li>内容类：日志里不出现原始 URL、查询值、JSON 原文、凭据；</li>
 *   <li>结构类：仍保留排查所需信息（站源、parse、host、ext、查询键名、长度）。</li>
 * </ul>
 * 运行：{@code javac -encoding UTF-8 ... LogSafe.java LogSafeSelfTest.java && java LogSafeSelfTest}
 */
public final class LogSafeSelfTest {

    private static int passed = 0;
    private static int failed = 0;

    public static void main(String[] args) {
        caseM3u8HashAndSign();
        caseSignFirstOrder();
        caseTokenParam();
        caseQuarkLink();
        casePanShareWithPwdAndFid();
        casePlayerContentJson();
        caseUppercaseParams();
        caseEscapedJson();
        caseNullAndEmpty();
        caseIpAndPort();
        casePlayerResultNull();
        caseOpaqueId();

        System.out.println();
        System.out.println("passed=" + passed + " failed=" + failed);
        if (failed > 0) {
            System.out.println("RESULT=FAIL");
            System.exit(1);
        }
        System.out.println("RESULT=PASS");
    }

    // ---------- 用例 ----------

    private static void caseM3u8HashAndSign() {
        String id = "https://vip.ffzy-plays.com/20261003/59027_0107d843/index.m3u8"
                + "?hash=SECRET_HASH_1&sign=SECRET_SIGN_1&t=17";
        String line = LogSafe.playerRequest("视界", "FF有广", id, new ArrayList<>());
        deny(line, "SECRET_HASH_1", "SECRET_SIGN_1", "://", "ffzy-plays.com/2026", "index.m3u8?");
        want(line, "player[视界]", "flag=FF有广", "scheme=https", "host=ffzy-plays.com",
                "ext=m3u8", "qk=hash|sign|t", "len=" + id.length());
    }

    private static void caseSignFirstOrder() {
        String id = "https://v14.wsyzym3u8.com/202610/18/abc/video/index.m3u8?sign=SECRET_SIGN_2&hash=SECRET_HASH_2";
        String line = LogSafe.playerRequest("光影", "wsym3u8", id, null);
        deny(line, "SECRET_SIGN_2", "SECRET_HASH_2", "://", "wsyzym3u8.com/2026");
        want(line, "host=wsyzym3u8.com", "ext=m3u8", "qk=hash|sign", "vip=0");
    }

    private static void caseTokenParam() {
        String id = "https://cdn.example-cdn.net/v/9f/stream.mp4?token=SECRET_TOKEN_3&expires=1700000000";
        String line = LogSafe.playerRequest("Dm84", "线路1", id, Arrays.asList("vip"));
        deny(line, "SECRET_TOKEN_3", "1700000000", "://", "/v/9f/");
        want(line, "host=example-cdn.net", "ext=mp4", "qk=expires|token", "vip=1");
    }

    private static void caseQuarkLink() {
        String id = "quark://file/SECRET_FID_4?pwd=SECRET_PWD_4";
        String line = LogSafe.playerRequest("海绵", "网盘", id, null);
        deny(line, "SECRET_FID_4", "SECRET_PWD_4", "://", "file/");
        want(line, "quark(len=" + id.length() + ")");
    }

    private static void casePanShareWithPwdAndFid() {
        String id = "https://pan.quark.cn/s/SECRET_SHARE_5?pwd=SECRET_PWD_5&fid=SECRET_FID_5";
        String line = LogSafe.playerRequest("玩偶", "夸克", id, null);
        deny(line, "SECRET_SHARE_5", "SECRET_PWD_5", "SECRET_FID_5", "://", "/s/");
        want(line, "host=quark.cn", "ext=-", "qk=fid|pwd");
    }

    private static void casePlayerContentJson() {
        String raw = "{\"parse\":0,\"jx\":1,\"url\":\"https://cdn.example.com/a/b/index.m3u8"
                + "?sign=SECRET_SIGN_6\",\"header\":{\"User-Agent\":\"UA_SECRET_6\","
                + "\"Referer\":\"https://site.example/play\"},\"playUrl\":\"\"}";
        String req = LogSafe.playerRequest("视界", "FF有广", "SECRET_ID_6",
                new ArrayList<>());
        String res = LogSafe.playerResult("视界", raw);
        deny(req, "SECRET_ID_6", "://");
        deny(res, "SECRET_SIGN_6", "UA_SECRET_6", "://", "User-Agent", "Referer",
                "SECRET_ID_6", "{\"parse\"");
        want(res, "parse=0", "url(scheme=https", "host=example.com", "ext=m3u8",
                "qk=sign", "B", "jx");
        // 反向：raw 长度必须出现（证明不是把整段吞掉），但内容不得出现
        want(res, String.valueOf(raw.length()) + "B");
    }

    private static void caseUppercaseParams() {
        String id = "HTTPS://CDN.Example.ORG/Path/File.M3U8?HASH=SECRET_U1&Sign=SECRET_U2&PWD=SECRET_U3";
        String line = LogSafe.playerRequest("奶酪", "秒播", id, null);
        deny(line, "SECRET_U1", "SECRET_U2", "SECRET_U3", "://", "Example.ORG/Path");
        want(line, "scheme=https", "host=example.org", "ext=m3u8", "qk=hash|pwd|sign");
    }

    private static void caseEscapedJson() {
        String raw = "{\"parse\":1,\"url\":\"https:\\/\\/cdn.example.net\\/p\\/x.m3u8"
                + "?token=T%2BSECRET_8&pwd=SECRET_PWD_8\",\"data\":{\"url\":\"https:\\/\\/inner\"}}";
        String res = LogSafe.playerResult("光影", raw);
        deny(res, "T%2BSECRET_8", "SECRET_PWD_8", "://", "inner", "{\"parse\"");
        want(res, "parse=1", "host=example.net", "ext=m3u8", "qk=pwd|token");
    }

    private static void caseNullAndEmpty() {
        String a = LogSafe.describe(null);
        String b = LogSafe.describe("");
        String c = LogSafe.describe("   ");
        eq("describe(null)", "null", a);
        eq("describe(empty)", "empty", b);
        eq("describe(blank)", "empty", c);
    }

    private static void caseIpAndPort() {
        String v4 = LogSafe.describe("http://10.0.0.5:9978/proxy?do=m3u8&url=SECRET_INNER_9");
        String v6 = LogSafe.describe("http://[::1]:9978/proxy?do=segment");
        deny(v4, "SECRET_INNER_9", "://", "10.0.0.5");
        want(v4, "host=ip", "port=9978", "qk=do|url", "ext=-");
        deny(v6, "://", "::1");
        want(v6, "host=ip", "port=9978");
    }

    private static void casePlayerResultNull() {
        String line = LogSafe.playerResult("视界", null);
        eq("playerResult(null)", "player[视界] -> null", line);
    }

    private static void caseOpaqueId() {
        String line = LogSafe.playerRequest("巴士", "线路1", "/voddetail/132147.html", null);
        deny(line, "/voddetail/", "://");
        want(line, "id(ext=html", "len=22");
    }

    // ---------- 断言 ----------

    private static void deny(String line, String... needles) {
        for (String needle : needles) {
            if (line.contains(needle)) {
                fail("日志出现禁止内容 '" + needle + "' -> " + line);
                return;
            }
        }
        passed++;
    }

    private static void want(String line, String... needles) {
        List<String> missing = new ArrayList<>();
        for (String needle : needles) {
            if (!line.contains(needle)) {
                missing.add(needle);
            }
        }
        if (!missing.isEmpty()) {
            fail("日志缺少必需内容 " + missing + " -> " + line);
            return;
        }
        passed++;
    }

    private static void eq(String what, String expected, String actual) {
        if (!expected.equals(actual)) {
            fail(what + " 期望 [" + expected + "] 实际 [" + actual + "]");
            return;
        }
        passed++;
    }

    private static void fail(String message) {
        failed++;
        System.out.println("FAIL: " + message);
    }
}
