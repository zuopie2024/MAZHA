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
        testBusyStatus();
        testBusyDoesNotPolluteFail();
        testSoftTimeoutCalibration();

        System.out.println("all " + passed + " assertions passed");
    }

    /**
     * SOURCE-P2-05-R4 护栏 B：调度器占用是独立状态，不是站点失败。
     *
     * <p>覆盖：五个阶段的 BUSY 判定、busy 被包装后仍能识别、Spider 自身异常仍是 FAIL、
     * 超时走 SOFT_TIMEOUT（SOURCE-P2-10）、busy 备注保留占用时长。
     */
    private static void testBusyStatus() {
        Throwable busy = busyError(286L);
        ProbeAnalysis.Shape shape = ProbeAnalysis.inspect("");
        eq("busy: home status", "BUSY", ProbeAnalysis.homeStatus(shape, busy, ""));
        eq("busy: category status", "BUSY", ProbeAnalysis.categoryStatus(shape, busy, true));
        eq("busy: search status", "BUSY", ProbeAnalysis.searchStatus(shape, busy, true));
        eq("busy: detail status", "BUSY", ProbeAnalysis.detailStatus(shape, busy));
        eq("busy: player status", "BUSY", ProbeAnalysis.playerStatus(shape, busy));
        check("busy: detected", ProbeAnalysis.isBusy(busy));
        check("busy: not timeout", !ProbeAnalysis.isTimeout(busy));
        eq("busy: note keeps wait", "scheduler_busy wait=286ms", ProbeAnalysis.busyNote(busy));

        // busy 常被包在其它异常里（ExecutionException / IllegalStateException），要能穿透
        Throwable wrapped = new IllegalStateException("wrapper", busy);
        check("busy: detected through cause", ProbeAnalysis.isBusy(wrapped));
        eq("busy: wrapped home status", "BUSY", ProbeAnalysis.homeStatus(shape, wrapped, ""));
        eq("busy: wrapped note", "scheduler_busy wait=286ms", ProbeAnalysis.busyNote(wrapped));

        // 站点自身异常仍是 FAIL —— 不能借 busy 洗白
        Throwable spiderError = new NullPointerException("Attempt to read from field 'x' on a null object");
        eq("spider error: home status", "FAIL", ProbeAnalysis.homeStatus(shape, spiderError, ""));
        eq("spider error: detail status", "FAIL", ProbeAnalysis.detailStatus(shape, spiderError));
        check("spider error: not busy", !ProbeAnalysis.isBusy(spiderError));
        eq("spider error: no busy note", "", ProbeAnalysis.busyNote(spiderError));

        // SOURCE-P2-10：超时是软超时，不是站源失败
        Throwable timeout = new IllegalStateException("源站 8 秒没有响应（站点可能已宕机或换域名）");
        eq("timeout: SOFT_TIMEOUT", ProbeAnalysis.SOFT_TIMEOUT, ProbeAnalysis.homeStatus(shape, timeout, ""));
        check("timeout: not busy", !ProbeAnalysis.isBusy(timeout));

        // 缺类异常（豆丁式）仍是 FAIL
        Throwable noClass = new ClassNotFoundException("com.github.catvod.spider.csp_X");
        eq("missing class: home status", "FAIL", ProbeAnalysis.homeStatus(shape, noClass, ""));
    }

    /** BUSY 只进自己的格子：不影响 PASS / FAIL 统计，也不被算成通过。 */
    private static void testBusyDoesNotPolluteFail() {
        int[] counters = new int[ProbeAnalysis.TALLY_SIZE];
        ProbeAnalysis.tally("PASS", counters);
        ProbeAnalysis.tally("FAIL", counters);
        int failBefore = counters[ProbeAnalysis.TALLY_FAIL];
        int passBefore = counters[ProbeAnalysis.TALLY_PASS];

        ProbeAnalysis.tally("BUSY", counters);
        ProbeAnalysis.tally("BUSY", counters);

        eq("tally: busy counted", 2, counters[ProbeAnalysis.TALLY_BUSY]);
        eq("tally: fail untouched", failBefore, counters[ProbeAnalysis.TALLY_FAIL]);
        eq("tally: pass untouched", passBefore, counters[ProbeAnalysis.TALLY_PASS]);

        ProbeAnalysis.tally("NOT_APPLICABLE", counters);
        ProbeAnalysis.tally("NOT_TESTED", counters);
        ProbeAnalysis.tally(null, counters);
        eq("tally: non-conclusive ignored", 2, counters[ProbeAnalysis.TALLY_BUSY]);
        eq("tally: total conclusive", 4,
                counters[0] + counters[1] + counters[2] + counters[3] + counters[4]);
    }

    /** 反射构造调度器的 BusyException：它是包内可见的嵌套类，测试在默认包里够不到。 */
    private static Throwable busyError(long waitedMs) {
        try {
            Class<?> type = Class.forName("com.m3catvod.catvod.SpiderTaskScheduler$BusyException");
            java.lang.reflect.Constructor<?> ctor =
                    type.getDeclaredConstructor(String.class, long.class);
            ctor.setAccessible(true);
            return (Throwable) ctor.newInstance("源站忙：上一次请求仍在执行，请稍后重试", waitedMs);
        } catch (ReflectiveOperationException error) {
            throw new AssertionError("cannot build BusyException: " + error, error);
        }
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
        eq("timeout: home status", ProbeAnalysis.SOFT_TIMEOUT, ProbeAnalysis.homeStatus(shape, timeout, ""));
        eq("timeout: detail status", ProbeAnalysis.SOFT_TIMEOUT, ProbeAnalysis.detailStatus(shape, timeout));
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


    /**
     * SOURCE-P2-10：超时是软超时，不是「站源不支持」。
     *
     * <p>覆盖：五个阶段超时都落 SOFT_TIMEOUT、tally 单独计数、多关键词搜索聚合、
     * 搜索备注格式、播放标记里的三级证据边界。
     */
    private static void testSoftTimeoutCalibration() {
        Throwable timeout = new IllegalStateException("源站 8 秒没有响应（站点可能已宕机或换域名）");
        ProbeAnalysis.Shape shape = ProbeAnalysis.inspect("{\"list\":[{\"vod_id\":\"1\"}]}");
        eq("soft: home", ProbeAnalysis.SOFT_TIMEOUT, ProbeAnalysis.homeStatus(shape, timeout, ""));
        eq("soft: category", ProbeAnalysis.SOFT_TIMEOUT,
                ProbeAnalysis.categoryStatus(shape, timeout, true));
        eq("soft: search", ProbeAnalysis.SOFT_TIMEOUT, ProbeAnalysis.searchStatus(shape, timeout, true));
        eq("soft: detail", ProbeAnalysis.SOFT_TIMEOUT, ProbeAnalysis.detailStatus(shape, timeout));
        eq("soft: player", ProbeAnalysis.SOFT_TIMEOUT, ProbeAnalysis.playerStatus(shape, timeout));
        check("soft: distinct from blocked", !ProbeAnalysis.SOFT_TIMEOUT.equals("BLOCKED"));

        int[] tally = new int[ProbeAnalysis.TALLY_SIZE];
        ProbeAnalysis.tally(ProbeAnalysis.SOFT_TIMEOUT, tally);
        ProbeAnalysis.tally(ProbeAnalysis.SOFT_TIMEOUT, tally);
        eq("soft: tally count", 2, tally[ProbeAnalysis.TALLY_SOFT_TIMEOUT]);
        eq("soft: not counted as fail", 0, tally[ProbeAnalysis.TALLY_FAIL]);
        eq("soft: not counted as blocked", 0, tally[ProbeAnalysis.TALLY_BLOCKED]);

        // 多关键词聚合：一个词命中即算搜索可用；全部软超时才判软超时。
        eq("agg: any pass wins", "PASS", ProbeAnalysis.searchStatusAggregate(3, 1, 2, 0, 0));
        eq("agg: partial", "PARTIAL", ProbeAnalysis.searchStatusAggregate(3, 0, 2, 0, 1));
        eq("agg: all soft", ProbeAnalysis.SOFT_TIMEOUT,
                ProbeAnalysis.searchStatusAggregate(3, 0, 0, 3, 0));
        eq("agg: explicit failure", "FAIL", ProbeAnalysis.searchStatusAggregate(3, 0, 0, 0, 3));
        eq("agg: no attempt", "NOT_APPLICABLE", ProbeAnalysis.searchStatusAggregate(0, 0, 0, 0, 0));

        String note = ProbeAnalysis.searchNote("电影", 4, 321L, "PASS");
        check("note: keyword", note.contains("kw=电影"));
        check("note: hits", note.contains("hits=4"));
        check("note: ms", note.contains("ms=321"));
        check("note: status", note.contains("st=PASS"));

        String markers = ProbeAnalysis.playerMarkers(
                ProbeAnalysis.inspect("{\"url\":\"https://example.test/a.m3u8\"}"), null);
        check("markers: url returned", markers.contains("PLAY_URL_RETURNED=true"));
        check("markers: media response not tested", markers.contains("MEDIA_RESPONSE=NOT_TESTED"));
        check("markers: player not tested", markers.contains("PLAYER_PREPARED=NOT_TESTED"));
        check("markers: playback not tested", markers.contains("PLAYBACK_STARTED=NOT_TESTED"));
        check("markers: no fake playback", !markers.contains("PLAYBACK_STARTED=true"));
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
