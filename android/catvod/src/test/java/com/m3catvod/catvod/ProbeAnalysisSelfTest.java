import com.m3catvod.catvod.ProbeAnalysis;
import com.m3catvod.catvod.ProbeRecord;

/**
 * SOURCE-P1-02 探针逻辑自测（不依赖 JUnit，javac + java 直接跑）。
 *
 * <p>覆盖：分类-only、空 list、正常 list、异常 JSON、超时、空返回、云盘前置条件、
 * 详情空列表/无播放字段、播放四级标记、脱敏、raw_preview 截断、JSON 转义。
 *
 * <p>运行：
 * javac -d out ProbeAnalysis.java ProbeRecord.java ProbeAnalysisSelfTest.java
 * java -cp out ProbeAnalysisSelfTest
 */
public final class ProbeAnalysisSelfTest {

    private static int passed = 0;

    public static void main(String[] args) {
        testClassOnlyHome();
        testEmptyListHome();
        testNormalListHome();
        testMalformedHome();
        testTimeoutHome();
        testCloudPrecondition();
        testDetailStatuses();
        testPlayerMarkers();
        testCategoryAndSearch();
        testRedaction();
        testPreviewTruncation();
        testJsonEscaping();

        System.out.println("all " + passed + " assertions passed");
    }

    private static void testClassOnlyHome() {
        String raw = "{\"class\":[{\"type_id\":\"1\",\"type_name\":\"电影\"},"
                + "{\"type_id\":\"2\",\"type_name\":\"剧集\"}]}";
        ProbeAnalysis.Shape shape = ProbeAnalysis.inspect(raw);
        check("class-only: has_class", shape.hasClass);
        check("class-only: no list", !shape.hasList);
        check("class-only: no vod_id", shape.vodIdCount == 0);
        eq("class-only: home status", "PASS",
                ProbeAnalysis.homeStatus(shape, null, ""));
    }

    private static void testEmptyListHome() {
        String raw = "{\"class\":[],\"list\":[]}";
        ProbeAnalysis.Shape shape = ProbeAnalysis.inspect(raw);
        eq("empty list: home status", "PARTIAL",
                ProbeAnalysis.homeStatus(shape, null, ""));
        eq("empty list + cloud: home status", "BLOCKED",
                ProbeAnalysis.homeStatus(shape, null, "cloud-drive: 需要网盘登录"));
    }

    private static void testNormalListHome() {
        String raw = "{\"class\":[{\"type_id\":\"1\"}],\"list\":[{\"vod_id\":\"100\","
                + "\"vod_name\":\"测试片\"},{\"vod_id\":\"101\",\"vod_name\":\"第二部\"}]}";
        ProbeAnalysis.Shape shape = ProbeAnalysis.inspect(raw);
        eq("normal: vod_id count", 2, shape.vodIdCount);
        eq("normal: home status", "PASS", ProbeAnalysis.homeStatus(shape, null, ""));
    }

    private static void testMalformedHome() {
        ProbeAnalysis.Shape html = ProbeAnalysis.inspect("<html><body>404</body></html>");
        check("malformed: html detected", html.htmlLike);
        eq("malformed: home status", "FAIL", ProbeAnalysis.homeStatus(html, null, ""));
        ProbeAnalysis.Shape empty = ProbeAnalysis.inspect("");
        eq("empty string: home status", "FAIL", ProbeAnalysis.homeStatus(empty, null, ""));
        ProbeAnalysis.Shape blank = ProbeAnalysis.inspect("[]");
        eq("empty array: home status", "PARTIAL", ProbeAnalysis.homeStatus(blank, null, ""));
        ProbeAnalysis.Shape blankObj = ProbeAnalysis.inspect("{}");
        eq("empty object: home status", "PARTIAL", ProbeAnalysis.homeStatus(blankObj, null, ""));
    }

    private static void testTimeoutHome() {
        Throwable timeout = new IllegalStateException("源站 8 秒没有响应（站点可能已宕机或换域名）");
        ProbeAnalysis.Shape shape = ProbeAnalysis.inspect("");
        eq("timeout: home status", "BLOCKED", ProbeAnalysis.homeStatus(shape, timeout, ""));
        eq("timeout: detail status", "BLOCKED", ProbeAnalysis.detailStatus(shape, timeout));
        check("timeout: detected", ProbeAnalysis.isTimeout(timeout));
    }

    private static void testCloudPrecondition() {
        String precondition = "cloud-drive: 需要网盘登录";
        ProbeAnalysis.Shape shape = ProbeAnalysis.inspect("{\"list\":[]}");
        eq("cloud: empty is BLOCKED", "BLOCKED",
                ProbeAnalysis.homeStatus(shape, null, precondition));
        ProbeAnalysis.Shape withData = ProbeAnalysis.inspect("{\"list\":[{\"vod_id\":\"1\"}]}");
        eq("cloud: data still PASS", "PASS",
                ProbeAnalysis.homeStatus(withData, null, precondition));
    }

    private static void testDetailStatuses() {
        ProbeAnalysis.Shape ok = ProbeAnalysis.inspect(
                "{\"list\":[{\"vod_id\":\"1\",\"vod_play_from\":\"线路1\","
                        + "\"vod_play_url\":\"第1集$https://a.com/1.m3u8\"}]}");
        eq("detail: pass", "PASS", ProbeAnalysis.detailStatus(ok, null));

        ProbeAnalysis.Shape noPlay = ProbeAnalysis.inspect(
                "{\"list\":[{\"vod_id\":\"1\",\"vod_play_from\":\"\",\"vod_play_url\":\"\"}]}");
        eq("detail: no play url", "PARTIAL", ProbeAnalysis.detailStatus(noPlay, null));

        ProbeAnalysis.Shape empty = ProbeAnalysis.inspect(
                "{\"code\":1,\"msg\":\"数据列表\",\"page\":1,\"pagecount\":0,"
                        + "\"limit\":\"20\",\"total\":0,\"list\":[]}");
        eq("detail: empty list", "FAIL", ProbeAnalysis.detailStatus(empty, null));
        eq("detail: empty string", "FAIL", ProbeAnalysis.detailStatus(
                ProbeAnalysis.inspect(""), null));
    }

    private static void testPlayerMarkers() {
        ProbeAnalysis.Shape ok = ProbeAnalysis.inspect(
                "{\"parse\":0,\"url\":\"https://cdn.example.com/a.m3u8\",\"header\":{}}");
        check("player: play url non empty", ok.playUrlNonEmpty);
        String markers = ProbeAnalysis.playerMarkers(ok, null);
        check("player: url returned", markers.contains("PLAY_URL_RETURNED=true"));
        check("player: url resolved", markers.contains("PLAY_URL_RESOLVED=true"));
        check("player: prepared not tested", markers.contains("PLAYER_PREPARED=NOT_TESTED"));
        check("player: started not tested", markers.contains("PLAYBACK_STARTED=NOT_TESTED"));

        ProbeAnalysis.Shape empty = ProbeAnalysis.inspect("{\"parse\":0,\"url\":\"\"}");
        String none = ProbeAnalysis.playerMarkers(empty, null);
        check("player: no url returned", none.contains("PLAY_URL_RETURNED=false"));
        eq("player: status partial", "PARTIAL", ProbeAnalysis.playerStatus(empty, null));
    }

    private static void testCategoryAndSearch() {
        ProbeAnalysis.Shape ok = ProbeAnalysis.inspect(
                "{\"list\":[{\"vod_id\":\"1\"},{\"vod_id\":\"2\"}]}");
        eq("category: no params", "NOT_APPLICABLE",
                ProbeAnalysis.categoryStatus(ok, null, false));
        eq("category: pass", "PASS", ProbeAnalysis.categoryStatus(ok, null, true));
        eq("search: no keyword", "NOT_APPLICABLE",
                ProbeAnalysis.searchStatus(ok, null, false));
        eq("search: pass", "PASS", ProbeAnalysis.searchStatus(ok, null, true));
        eq("search: empty result", "PARTIAL", ProbeAnalysis.searchStatus(
                ProbeAnalysis.inspect("{\"list\":[]}"), null, true));
    }

    private static void testRedaction() {
        String raw = "{\"token\":\"abcdef123456\",\"cookie\":\"sid=1;uid=2\","
                + "\"url\":\"https://x?auth=deadbeef&a=1\",\"header\":\"Bearer 1234567890abcdef\"}";
        String redacted = ProbeAnalysis.redact(raw);
        check("redact: token gone", !redacted.contains("abcdef123456"));
        check("redact: cookie gone", !redacted.contains("sid=1;uid=2"));
        check("redact: auth gone", !redacted.contains("deadbeef"));
        check("redact: bearer gone", !redacted.contains("1234567890abcdef"));
        check("redact: keeps non sensitive", redacted.contains("https://x?a=1")
                || redacted.contains("a=1"));
    }

    private static void testPreviewTruncation() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 500; i++) {
            sb.append('a');
        }
        ProbeAnalysis.Shape shape = ProbeAnalysis.inspect(sb.toString(), 120);
        eq("preview: length capped", 121, shape.preview.length());
        check("preview: ellipsis", shape.preview.endsWith("…"));
    }

    private static void testJsonEscaping() {
        ProbeRecord record = new ProbeRecord().site("k\"ey", "名\n字", "csp_X", 3);
        record.stage("home");
        record.rawPreview = "a\"b\\c";
        String json = record.toJson();
        check("json: site key escaped", json.contains("k\\\"ey"));
        check("json: newline escaped", json.contains("名\\n字"));
        check("json: backslash escaped", json.contains("a\\\"b\\\\c"));
        check("json: has stage", json.contains("\"stage\":\"home\""));
        check("json: has status", json.contains("\"status\":\"NOT_TESTED\""));
    }

    private static void check(String name, boolean condition) {
        if (!condition) {
            throw new AssertionError("FAILED: " + name);
        }
        passed++;
    }

    private static void eq(String name, Object expected, Object actual) {
        if (expected == null ? actual != null : !expected.equals(actual)) {
            throw new AssertionError("FAILED: " + name + " expected=" + expected
                    + " actual=" + actual);
        }
        passed++;
    }
}
