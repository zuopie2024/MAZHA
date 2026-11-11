import com.m3catvod.proxy.ProxyDiag;

import java.util.ArrayList;
import java.util.List;

/**
 * ProxyDiag 自检（纯 JDK，无 android / junit）。
 *
 * <p>守的是四条底线：
 * 1) 只上报主机，不上报 path / query / 端口；
 * 2) sink 为 null 时零成本、不抛；
 * 3) sink 抛异常绝不影响调用方（代理响应不能被诊断打断）；
 * 4) 三个事件的字段语义正确（master=变体数、variant=分片数与标签、segment=状态/长度/Range/类型）。
 */
public final class ProxyDiagSelfTest {

    private static int passed = 0;
    private static int failed = 0;

    public static void main(String[] args) {
        caseHostExtraction();
        caseMasterEvent();
        caseVariantEvent();
        caseSegmentEvent();
        caseCtClass();
        caseNoSinkIsSafe();
        caseSinkThrowsIsSwallowed();
        caseNullSinkReset();
        caseNoAddressLeak();

        System.out.println("RESULT=" + (failed == 0 ? "PASS" : "FAIL")
                + " passed=" + passed + " failed=" + failed);
        if (failed != 0) {
            System.exit(1);
        }
    }

    private static final class Capture implements ProxyDiag.Sink {
        final List<String> rows = new ArrayList<>();

        @Override
        public void onProxyEvent(String evt, String host, int status, long bytes, int count,
                                 long ms, boolean range, boolean hasMap, boolean hasKey,
                                 boolean byterange, String ctClass) {
            rows.add(evt + "|" + host + "|" + status + "|" + bytes + "|" + count + "|" + ms
                    + "|" + range + "|" + hasMap + "|" + hasKey + "|" + byterange + "|" + ctClass);
        }
    }

    private static void caseHostExtraction() {
        eq("host-port", "vip.ffzy-plays.com", ProxyDiag.hostOf("https://vip.ffzy-plays.com:8443/a/b.m3u8?x=1"));
        eq("host-upper", "vip.ffzy-plays.com", ProxyDiag.hostOf("HTTPS://VIP.FFZY-PLAYS.COM/a.ts"));
        eq("host-none", "", ProxyDiag.hostOf("not a url"));
        eq("host-null", "", ProxyDiag.hostOf(null));
        eq("host-relative", "", ProxyDiag.hostOf("/local/path.ts"));
    }

    private static void caseMasterEvent() {
        Capture c = new Capture();
        ProxyDiag.setSink(c);
        ProxyDiag.master("https://vip.ffzy-plays.com/secret/path/index.m3u8?sign=abc", 97, 1, 1889);
        ProxyDiag.setSink(null);
        eq("master-count", 1, c.rows.size());
        eq("master-row", "master|vip.ffzy-plays.com|200|97|1|1889|false|false|false|false|-", c.rows.get(0));
        deny("master-row-no-path", c.rows.get(0), "/secret");
        deny("master-row-no-query", c.rows.get(0), "sign");
    }

    private static void caseVariantEvent() {
        Capture c = new Capture();
        ProxyDiag.setSink(c);
        ProxyDiag.variant("https://v14.wsyzym3u8.com/x/index.m3u8", 27002, 496, 966, false, false, false);
        ProxyDiag.variant("https://a.example.com/x/index.m3u8", 100, 3, 5, true, true, true);
        ProxyDiag.setSink(null);
        eq("variant-row", "variant|v14.wsyzym3u8.com|200|27002|496|966|false|false|false|false|-", c.rows.get(0));
        eq("variant-flags", "variant|a.example.com|200|100|3|5|false|true|true|true|-", c.rows.get(1));
    }

    private static void caseSegmentEvent() {
        Capture c = new Capture();
        ProxyDiag.setSink(c);
        ProxyDiag.segment("https://v14.wsyzyts.vip/a.ts?sign=1", 206, 851452, 559, true, "ts");
        ProxyDiag.segment("https://cdn.example.com/a.mp4", 200, 1024, 12, false, "mp4");
        ProxyDiag.setSink(null);
        eq("segment-row", "segment|v14.wsyzyts.vip|206|851452|0|559|true|false|false|false|ts", c.rows.get(0));
        eq("segment-mp4", "segment|cdn.example.com|200|1024|0|12|false|false|false|false|mp4", c.rows.get(1));
        deny("segment-no-query", c.rows.get(0), "sign");
    }

    private static void caseCtClass() {
        eq("ct-ts", "ts", ProxyDiag.ctClassOf("video/mp2t"));
        eq("ct-ts-mixed", "ts", ProxyDiag.ctClassOf("Video/MP2T; charset=x"));
        eq("ct-mp4", "mp4", ProxyDiag.ctClassOf("video/mp4"));
        eq("ct-other", "other", ProxyDiag.ctClassOf("text/html"));
        eq("ct-null", "other", ProxyDiag.ctClassOf(null));
    }

    private static void caseNoSinkIsSafe() {
        ProxyDiag.setSink(null);
        check("no-sink-flag", !ProxyDiag.hasSink());
        ProxyDiag.master("https://a.example.com/x.m3u8", 1, 1, 1);
        ProxyDiag.variant("https://a.example.com/x.m3u8", 1, 1, 1, false, false, false);
        ProxyDiag.segment("https://a.example.com/x.ts", 200, 1, 1, false, "ts");
        check("no-sink-no-throw", true);
    }

    private static void caseSinkThrowsIsSwallowed() {
        ProxyDiag.setSink((evt, host, status, bytes, count, ms, range, hasMap, hasKey, byterange, ctClass) -> {
            throw new IllegalStateException("boom");
        });
        try {
            ProxyDiag.segment("https://a.example.com/x.ts", 200, 1, 1, false, "ts");
            check("sink-throw-swallowed", true);
        } catch (Throwable t) {
            check("sink-throw-swallowed", false);
        } finally {
            ProxyDiag.setSink(null);
        }
    }

    private static void caseNullSinkReset() {
        Capture c = new Capture();
        ProxyDiag.setSink(c);
        check("sink-present", ProxyDiag.hasSink());
        ProxyDiag.setSink(null);
        check("sink-cleared", !ProxyDiag.hasSink());
        ProxyDiag.master("https://a.example.com/x.m3u8", 1, 1, 1);
        eq("sink-cleared-no-row", 0, c.rows.size());
    }

    private static void caseNoAddressLeak() {
        Capture c = new Capture();
        ProxyDiag.setSink(c);
        final String url = "https://groupvideo.photo.qq.com/path/to/file.mp4?dis_k=deadbeefdeadbeefdeadbeefdeadbeef&dis_t=1794365139";
        ProxyDiag.segment(url, 206, 123, 4, true, "mp4");
        ProxyDiag.setSink(null);
        final String row = c.rows.get(0);
        deny("leak-dis_k", row, "dis_k");
        deny("leak-dis_t", row, "dis_t");
        deny("leak-path", row, "/path/to");
        deny("leak-scheme", row, "https");
        want("leak-host-kept", row, "groupvideo.photo.qq.com");
    }

    private static void eq(String name, Object want, Object got) {
        final boolean ok = want == null ? got == null : want.equals(got);
        if (ok) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL " + name + " want=" + want + " got=" + got);
        }
    }

    private static void want(String name, String haystack, String needle) {
        if (haystack != null && haystack.contains(needle)) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL " + name + " missing=" + needle + " in=" + haystack);
        }
    }

    private static void deny(String name, String haystack, String needle) {
        if (haystack == null || !haystack.contains(needle)) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL " + name + " leaked=" + needle + " in=" + haystack);
        }
    }

    private static void check(String name, boolean ok) {
        if (ok) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL " + name);
        }
    }
}
