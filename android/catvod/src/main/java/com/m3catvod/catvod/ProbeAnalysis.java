package com.m3catvod.catvod;

/**
 * 站源探测的结构解析与状态判定（SOURCE-P1-02）。
 *
 * <p>只做纯字符串/结构判断，不发起网络请求、不依赖 Android，便于 JVM 自测。
 * 设计原则：**不再用 vod_id 数量代表整个首页是否正常**——分类、空列表、结构异常
 * 分别有不同的状态与归因。
 */
public final class ProbeAnalysis {

    /**
     * 探针独立状态：调度器占用导致本次调用**根本没有执行**。
     *
     * <p>它既不是站点失败（FAIL），也不是站源可用（PASS）——只表示这一轮没测到。
     * 计入 {@code PROBE_SUMMARY busy=…}，不进入 pass / fail。
     */
    public static final String BUSY = "BUSY";

    /**
     * 软超时（SOURCE-P2-10）：探针在预算内没等到响应，**只说明这一轮没测到**，
     * 不能据此判定站源不支持。与 BLOCKED 的区别：BLOCKED 有明确外部原因
     * （例如网盘未登录这类前置条件不满足），软超时没有任何失败证据。
     */
    public static final String SOFT_TIMEOUT = "SOFT_TIMEOUT";

    /** tally 计数器下标：PASS / PARTIAL / BLOCKED / FAIL / BUSY / SOFT_TIMEOUT。 */
    public static final int TALLY_PASS = 0;
    public static final int TALLY_PARTIAL = 1;
    public static final int TALLY_BLOCKED = 2;
    public static final int TALLY_FAIL = 3;
    public static final int TALLY_BUSY = 4;
    public static final int TALLY_SOFT_TIMEOUT = 5;
    public static final int TALLY_SIZE = 6;

    /**
     * 把一条探针状态计入汇总。
     *
     * <p>BUSY 只进自己的格子，**不会**顺带算成 FAIL 或 PASS；
     * NOT_APPLICABLE / NOT_TESTED 不入账（它们不是结论）。
     */
    public static void tally(String status, int[] counters) {
        if (counters == null || counters.length < TALLY_SIZE || status == null) {
            return;
        }
        switch (status) {
            case "PASS":
                counters[TALLY_PASS]++;
                break;
            case "PARTIAL":
                counters[TALLY_PARTIAL]++;
                break;
            case "BLOCKED":
                counters[TALLY_BLOCKED]++;
                break;
            case "FAIL":
                counters[TALLY_FAIL]++;
                break;
            case BUSY:
                counters[TALLY_BUSY]++;
                break;
            case SOFT_TIMEOUT:
                counters[TALLY_SOFT_TIMEOUT]++;
                break;
            default:
                break;
        }
    }

    /** 首页/详情返回的结构快照。 */
    public static final class Shape {
        public int length;
        public boolean hasClass;
        public int classCount;
        public boolean hasList;
        public int listCount;
        public boolean hasVodId;
        public int vodIdCount;
        public boolean jsonLike;
        public boolean htmlLike;
        public boolean hasPlayFrom;
        public boolean hasPlayUrl;
        public boolean playUrlNonEmpty;
        public boolean hasHttpUrl;
        public String preview = "";

        public boolean empty() {
            return length == 0;
        }

        public boolean structurallyUsable() {
            return jsonLike && (hasClass || hasList || hasVodId);
        }
    }

    private ProbeAnalysis() {
    }

    public static Shape inspect(String raw) {
        return inspect(raw, 220);
    }

    public static Shape inspect(String raw, int previewLimit) {
        Shape shape = new Shape();
        if (raw == null) {
            return shape;
        }
        shape.length = raw.length();
        shape.preview = clip(redact(raw), previewLimit);
        String head = raw.trim();
        shape.jsonLike = head.startsWith("{") || head.startsWith("[");
        shape.htmlLike = head.startsWith("<");
        shape.hasClass = raw.contains("\"class\"");
        shape.classCount = countKey(raw, "type_name") > 0
                ? countKey(raw, "type_id") : countKey(raw, "class");
        if (shape.hasClass && shape.classCount == 0) {
            shape.classCount = 1;
        }
        shape.hasList = raw.contains("\"list\"");
        shape.listCount = countKey(raw, "vod_id");
        shape.hasVodId = shape.listCount > 0;
        shape.vodIdCount = shape.listCount;
        shape.hasPlayFrom = raw.contains("\"vod_play_from\"");
        shape.hasPlayUrl = raw.contains("\"vod_play_url\"");
        shape.playUrlNonEmpty = playFieldNonEmpty(raw, "vod_play_url")
                || playFieldNonEmpty(raw, "url");
        // 是否含可解析的 http(s) 地址：用**全文**判断，不能只看被截断的 preview
        shape.hasHttpUrl = raw.contains("http://") || raw.contains("https://");
        return shape;
    }

    /** `"key":` 的出现次数；不用正则，避免大 JSON 上的开销。 */
    static int countKey(String raw, String key) {
        if (raw == null || key == null || key.isEmpty()) {
            return 0;
        }
        String needle = "\"" + key + "\"";
        int count = 0;
        int index = 0;
        while ((index = raw.indexOf(needle, index)) >= 0) {
            count++;
            index += needle.length();
        }
        return count;
    }

    /** 判断某个字符串字段是否非空（`"vod_play_url":""` 视为空）。 */
    static boolean playFieldNonEmpty(String raw, String field) {
        if (raw == null) {
            return false;
        }
        String needle = "\"" + field + "\":\"";
        int at = raw.indexOf(needle);
        if (at < 0) {
            return false;
        }
        int start = at + needle.length();
        int end = raw.indexOf('"', start);
        if (end <= start) {
            return false;
        }
        return raw.substring(start, end).trim().length() > 0;
    }

    /**
     * 首页判定。
     *
     * <ul>
     *   <li>有 vod 条目 → PASS</li>
     *   <li>只有 class（分类）、没有 list → PASS（结构正常，不是失败）</li>
     *   <li>有 list 但为空 → PARTIAL（上游没内容，不等于站源坏了）</li>
     *   <li>返回不是 JSON/HTML 结构 → FAIL（结构异常）</li>
     *   <li>超时 → SOFT_TIMEOUT（本轮没测到，不能据此判定站源不可用）</li>
     *   <li>前置条件未满足（如网盘未登录）→ BLOCKED（有明确外部原因）</li>
     * </ul>
     */
    public static String homeStatus(Shape shape, Throwable error, String precondition) {
        if (error != null) {
            if (isBusy(error)) {
                return BUSY;
            }
            return isTimeout(error) ? SOFT_TIMEOUT : "FAIL";
        }
        if (shape == null || shape.empty()) {
            return preconditionSatisfied(precondition) ? "FAIL" : "BLOCKED";
        }
        if (!shape.structurallyUsable()) {
            // `[]` / `{}` 是空容器：能解析、但没有任何字段 → 按 PARTIAL（上游没内容）；
            // 只有非 JSON（HTML/纯文本）才算结构异常 FAIL。
            return shape.jsonLike ? "PARTIAL" : "FAIL";
        }
        if (shape.vodIdCount > 0) {
            return "PASS";
        }
        if (shape.hasClass && !shape.hasList) {
            return "PASS";
        }
        if (shape.hasList) {
            return preconditionSatisfied(precondition) ? "PARTIAL" : "BLOCKED";
        }
        return "PARTIAL";
    }

    /** 分类：必须用真实分类参数；没有分类参数时为 NOT_APPLICABLE。 */
    public static String categoryStatus(Shape shape, Throwable error, boolean hasRealParams) {
        if (!hasRealParams) {
            return "NOT_APPLICABLE";
        }
        if (error != null) {
            if (isBusy(error)) {
                return BUSY;
            }
            return isTimeout(error) ? SOFT_TIMEOUT : "FAIL";
        }
        if (shape == null || shape.empty()) {
            return "PARTIAL";
        }
        if (!shape.structurallyUsable()) {
            return "FAIL";
        }
        return shape.vodIdCount > 0 ? "PASS" : "PARTIAL";
    }

    /** 搜索：没有关键词或站点未声明可搜索 → NOT_APPLICABLE / BLOCKED。 */
    public static String searchStatus(Shape shape, Throwable error, boolean hasKeyword) {
        if (!hasKeyword) {
            return "NOT_APPLICABLE";
        }
        if (error != null) {
            if (isBusy(error)) {
                return BUSY;
            }
            return isTimeout(error) ? SOFT_TIMEOUT : "FAIL";
        }
        if (shape == null) {
            return "BLOCKED";
        }
        if (!shape.structurallyUsable()) {
            return shape.empty() ? "PARTIAL" : "FAIL";
        }
        return shape.vodIdCount > 0 ? "PASS" : "PARTIAL";
    }

    /**
     * 详情：**返回字节数不代表详情有效**。
     *
     * <ul>
     *   <li>有 list 条目且含非空播放字段 → PASS</li>
     *   <li>有 list 条目但播放字段为空 → PARTIAL</li>
     *   <li>list 为空 → FAIL（明确证据：上游返回空列表）</li>
     *   <li>空串/非 JSON → FAIL</li>
     * </ul>
     */
    public static String detailStatus(Shape shape, Throwable error) {
        if (error != null) {
            if (isBusy(error)) {
                return BUSY;
            }
            return isTimeout(error) ? SOFT_TIMEOUT : "FAIL";
        }
        if (shape == null || shape.empty()) {
            return "FAIL";
        }
        if (!shape.jsonLike) {
            return "FAIL";
        }
        if (shape.listCount <= 0) {
            return "FAIL";
        }
        return shape.playUrlNonEmpty ? "PASS" : "PARTIAL";
    }

    /**
     * 播放：分四级记录。
     *
     * <p>只有真正拿到可解析的 URL 才能到 PLAY_URL_RESOLVED；
     * PLAYER_PREPARED / PLAYBACK_STARTED 需要播放器侧证据，探针一律 NOT_TESTED。
     */
    public static String playerStatus(Shape shape, Throwable error) {
        if (error != null) {
            if (isBusy(error)) {
                return BUSY;
            }
            return isTimeout(error) ? SOFT_TIMEOUT : "FAIL";
        }
        if (shape == null || shape.empty()) {
            return "FAIL";
        }
        if (!shape.playUrlNonEmpty) {
            return "PARTIAL";
        }
        return "PARTIAL";
    }

    /**
     * 逐条返回的播放标记，写到 note 上供报告使用。
     *
     * <p>SOURCE-P2-10 起把「三级证据」写清楚：URL 只能证明**取到了地址**，
     * 媒体响应 / 播放器初始化 / 真实起播都需要播放器侧证据，探针一律 NOT_TESTED。
     * 任何一版报告都不得用 {@code PLAY_URL_RETURNED=true} 冒充起播。
     */
    public static String playerMarkers(Shape shape, Throwable error) {
        if (error != null) {
            return "PLAY_URL_RETURNED=false;PLAY_URL_RESOLVED=false;MEDIA_RESPONSE=NOT_TESTED;"
                    + "PLAYER_PREPARED=NOT_TESTED;PLAYBACK_STARTED=NOT_TESTED";
        }
        boolean returned = shape != null && shape.length > 0 && shape.playUrlNonEmpty;
        boolean resolved = returned && shape.hasHttpUrl;
        return "PLAY_URL_RETURNED=" + returned
                + ";PLAY_URL_RESOLVED=" + resolved
                + ";MEDIA_RESPONSE=NOT_TESTED"
                + ";PLAYER_PREPARED=NOT_TESTED;PLAYBACK_STARTED=NOT_TESTED";
    }

    /**
     * 多关键词搜索的聚合判定（SOURCE-P2-10）。
     *
     * <p>单一关键词命中 0 条既可能是站源索引里确实没有这部片，也可能是关键词类型不匹配，
     * 因此每站用多个不同类型的词各测一次，再按最强证据聚合：
     * 任一 PASS → PASS；否则任一 PARTIAL → PARTIAL；全部软超时 → SOFT_TIMEOUT；
     * 其余 → FAIL。一个词失败不会把整个搜索能力判死。
     *
     * @param attempts   实际执行的搜索次数
     * @param passes     命中 ≥1 条的次数
     * @param partials   返回结构正常但没有命中的次数
     * @param softTimeouts 超时的次数
     * @param failures   明确异常（非超时）的次数
     */
    public static String searchStatusAggregate(int attempts, int passes, int partials,
                                               int softTimeouts, int failures) {
        if (attempts <= 0) {
            return "NOT_APPLICABLE";
        }
        if (passes > 0) {
            return "PASS";
        }
        if (partials > 0) {
            return "PARTIAL";
        }
        if (softTimeouts == attempts) {
            return SOFT_TIMEOUT;
        }
        if (failures > 0) {
            return "FAIL";
        }
        return "PARTIAL";
    }

    /** 搜索阶段的可读备注：逐词记录输入、命中数、耗时与判定，便于复核。 */
    public static String searchNote(String keyword, int hits, long ms, String status) {
        return "kw=" + clip(keyword, 32) + ";hits=" + hits + ";ms=" + ms + ";st=" + status;
    }

    static boolean hasResolvableUrl(String text) {
        if (text == null) {
            return false;
        }
        int at = text.indexOf("http");
        if (at < 0) {
            return false;
        }
        String rest = text.substring(at);
        return rest.startsWith("http://") || rest.startsWith("https://");
    }

    /**
     * 调度器占用判定。
     *
     * <p>识别 {@link SpiderTaskScheduler.BusyException}（含被包装成其它异常的 cause），
     * 兜底再匹配消息里的「源站忙」。命中后状态一律为 {@link #BUSY}：
     * 任务没有执行，既不能算站点失败，也不能算通过。
     *
     * @return true 表示本次调用因同站源仍有未结束任务而被拒绝执行
     */
    public static boolean isBusy(Throwable error) {
        Throwable cursor = error;
        for (int depth = 0; cursor != null && depth < 8; depth++) {
            if (cursor instanceof SpiderTaskScheduler.BusyException) {
                return true;
            }
            String message = cursor.getMessage();
            if (message != null && message.contains("源站忙")) {
                return true;
            }
            cursor = cursor.getCause();
        }
        return false;
    }

    /**
     * busy 记录的备注：保留调度器占用时长，便于区分「刚被占」与「占了 30 秒」。
     *
     * @return 形如 {@code scheduler_busy wait=286ms}；非 busy 返回空串
     */
    public static String busyNote(Throwable error) {
        if (!isBusy(error)) {
            return "";
        }
        long waited = -1L;
        Throwable cursor = error;
        for (int depth = 0; cursor != null && depth < 8; depth++) {
            if (cursor instanceof SpiderTaskScheduler.BusyException) {
                waited = ((SpiderTaskScheduler.BusyException) cursor).waitedMs;
                break;
            }
            cursor = cursor.getCause();
        }
        return waited >= 0L ? ("scheduler_busy wait=" + waited + "ms") : "scheduler_busy";
    }

    public static boolean isTimeout(Throwable error) {
        if (error == null) {
            return false;
        }
        String message = error.getMessage();
        if (error instanceof java.util.concurrent.TimeoutException) {
            return true;
        }
        return message != null && (message.contains("没有响应") || message.contains("timeout")
                || message.contains("Timeout"));
    }

    /** 网盘类前置条件：`Cloud-drive` 且未登录 → BLOCKED 而非 FAIL。 */
    static boolean preconditionSatisfied(String precondition) {
        if (precondition == null || precondition.isEmpty()) {
            return true;
        }
        return !precondition.toLowerCase().contains("cloud-drive");
    }

    /** 脱敏：token / cookie / password / auth / secret / key / sign 等字段值。 */
    public static String redact(String text) {
        if (text == null || text.isEmpty()) {
            return "";
        }
        String out = text;
        out = out.replaceAll("(?i)(\"?(?:token|cookie|password|passwd|pwd|auth|secret|"
                + "stoken|access_token|refresh_token|key|sign)\"??\\s*[:=]\\s*\")[^\"]*\"", "$1***\"");
        out = out.replaceAll("(?i)((?:token|cookie|password|passwd|pwd|auth|secret|"
                + "stoken|access_token|refresh_token|key|sign)=)[^&\\s\"']{4,}", "$1***");
        out = out.replaceAll("(?i)Bearer\\s+[A-Za-z0-9._\\-]{8,}", "Bearer ***");
        return out;
    }

    public static String clip(String text, int limit) {
        if (text == null) {
            return "";
        }
        if (limit <= 0 || text.length() <= limit) {
            return text;
        }
        return text.substring(0, limit) + "…";
    }
}
