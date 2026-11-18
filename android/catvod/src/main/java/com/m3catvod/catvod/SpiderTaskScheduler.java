package com.m3catvod.catvod;

import java.util.ArrayDeque;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Spider 调用调度器（SOURCE-P2-03）。
 *
 * <p>取代原来"每次调用都 new HandlerThread"的做法：线程仍然一次调用一条（Spider 实现跑在
 * 自己线程上，行为不变），但由本类统一排队、限并发、按来源串行，并让后台探针给前台让路。
 *
 * <p>不变量：
 * <ul>
 *   <li>同一个 key（站点）同一时刻最多只有一个调用在跑 —— 探针与前台不会同时进同一个 Spider。</li>
 *   <li>前台（用户操作）永远排在后台（探针）前面；后台不会抢占已开始的调用，只在新任务派发时让路。</li>
 *   <li>超时只让调用方放弃等待，不会强杀正在跑的任务；该 key 直到任务真正结束才释放，
 *       所以不会出现"超时后同一 Spider 又被并发进入"。</li>
 * </ul>
 */
final class SpiderTaskScheduler {

    interface Logger {
        void log(String line);
    }

    /**
     * 同 key 的上一次调用已超时放弃、但任务仍在跑：新请求**立即**失败，不再排队。
     *
     * <p>这是 SOURCE-P2-05-R2 的修复点：旧实现里新请求会排在 abandoned 任务后面，实测要多等
     * 12～29 秒。这里只改"新请求的行为"，不碰旧任务的互斥占用，也不强杀旧任务。
     */
    static final class BusyException extends Exception {
        /**
         * 已经被占用的 key 从「放弃等待」到现在过去了多久（毫秒）。
         *
         * <p>只用于诊断（探针 note / 日志），不参与任何重试或预算判断；
         * 排队阶段被连带丢弃的请求记 0。
         */
        final long waitedMs;

        BusyException(String message) {
            this(message, 0L);
        }

        BusyException(String message, long waitedMs) {
            super(message);
            this.waitedMs = Math.max(0L, waitedMs);
        }
    }

    static final String BUSY_MESSAGE = "源站忙：上一次请求仍在执行，请稍后重试";

    /** 调用方主动取消（换关键词、离开页面），与"超时放弃"是两件事。 */
    static final class CancelledException extends Exception {
        CancelledException(String reason) {
            super("已取消：" + (reason == null || reason.isEmpty() ? "caller" : reason));
        }
    }

    /** 任务状态：调用方看到的与底层真实执行的是两套，必须分开记。 */
    static final String QUEUED = "queued";
    static final String RUNNING = "running";
    static final String CANCEL_REQUESTED = "cancel-requested";
    static final String CANCELLED = "cancelled";
    static final String ABANDONED = "abandoned";
    /** 还没开始跑就被调用方放弃：应从队列摘掉，不能算 abandoned（它没占线程）。 */
    static final String TIMED_OUT = "timed-out";
    static final String COMPLETED = "completed";
    static final String FAILED = "failed";

    private static final class Task {
        final String taskId;
        final String key;
        final boolean foreground;
        final Callable<String> callable;
        final CompletableFuture<String> future = new CompletableFuture<>();
        final long submittedAt = System.currentTimeMillis();
        /** 真实状态；只在本类内改，日志一律以它为准。 */
        volatile String state = QUEUED;
        volatile boolean abandoned;
        volatile boolean cancelRequested;
        volatile String cancelReason = "";
        volatile Thread thread;
        volatile long startAt;
        volatile long finishedAt;

        Task(String taskId, String key, boolean foreground, Callable<String> callable) {
            this.taskId = taskId;
            this.key = key;
            this.foreground = foreground;
            this.callable = callable;
        }
    }

    private final int maxRunning;
    private final int backgroundLimit;
    private final Logger logger;
    private final ArrayDeque<Task> foregroundQueue = new ArrayDeque<>();
    private final ArrayDeque<Task> backgroundQueue = new ArrayDeque<>();
    private final Set<String> runningKeys = ConcurrentHashMap.newKeySet();
    /** key → 放弃等待的时刻；用于 busy 诊断里的 since_abandon（真实占用时长）。 */
    private final Map<String, Long> abandonedAt = new ConcurrentHashMap<>();
    private final AtomicInteger running = new AtomicInteger();
    private final AtomicInteger runningBackground = new AtomicInteger();
    private final AtomicInteger seq = new AtomicInteger();
    /** taskId → 任务；任务真正结束（或排队期被取消）才移除。 */
    private final Map<String, Task> live = new ConcurrentHashMap<>();
    /** 历史最大实际并发（只统计真正在跑的，不含排队）。 */
    private final AtomicInteger maxActive = new AtomicInteger();
    private volatile boolean backgroundCancelled;
    private volatile long lastForegroundAt;

    /** 已放弃等待、但任务仍在跑的 key：新请求直接 busy，不再排队。 */
    private final Set<String> abandonedKeys = ConcurrentHashMap.newKeySet();

    SpiderTaskScheduler(int maxRunning, Logger logger) {
        this(maxRunning, 1, logger);
    }

    SpiderTaskScheduler(int maxRunning, int backgroundLimit, Logger logger) {
        this.maxRunning = Math.max(1, maxRunning);
        this.backgroundLimit = Math.max(0, Math.min(backgroundLimit, this.maxRunning));
        this.logger = logger;
    }

    String call(String key, boolean foreground, Callable<String> callable, int seconds)
            throws Exception {
        return call(null, key, foreground, callable, seconds);
    }

    /**
     * 带 taskId 的调用：调用方（Dart 协调器）用它来精确取消，日志也靠它把
     * enqueue → running → cancelled/abandoned → released 串成一条链。
     */
    String call(String taskId, String key, boolean foreground, Callable<String> callable,
                int seconds) throws Exception {
        final String effectiveKey = key == null ? "" : key;
        final String effectiveTaskId = (taskId == null || taskId.isEmpty())
                ? "auto-" + seq.incrementAndGet() : taskId;
        synchronized (this) {
            if (abandonedKeys.contains(effectiveKey)) {
                long sinceAbandon = System.currentTimeMillis()
                        - abandonedAt.getOrDefault(effectiveKey, System.currentTimeMillis());
                log("SPIDER busy key=" + effectiveKey + " prio=" + priorityOf(foreground)
                        + " reason=abandoned-running since_abandon=" + sinceAbandon + "ms");
                throw new BusyException(BUSY_MESSAGE, sinceAbandon);
            }
        }
        Task task = submit(effectiveTaskId, effectiveKey, foreground, callable);
        try {
            return task.future.get(seconds, TimeUnit.SECONDS);
        } catch (TimeoutException timeout) {
            int dropped;
            boolean neverStarted;
            synchronized (this) {
                task.abandoned = true;
                // 关键区分：还没被 dispatch 的任务根本没占线程/没发请求，
                // 直接摘出队列；只有真在跑的任务才算 abandoned（并且 key 继续占着）。
                neverStarted = removeFromQueuesLocked(task);
                if (neverStarted) {
                    task.state = TIMED_OUT;
                    live.remove(task.taskId);
                    task.finishedAt = System.currentTimeMillis();
                } else if (!CANCEL_REQUESTED.equals(task.state)) {
                    task.state = ABANDONED;
                    abandonedKeys.add(effectiveKey);
                    abandonedAt.put(effectiveKey, System.currentTimeMillis());
                }
                // 已经排在后面的同 key 请求不必再陪跑：立刻以 busy 结束。
                dropped = failQueuedLocked(effectiveKey, task.taskId);
            }
            log("SPIDER life task=" + effectiveTaskId + " key=" + effectiveKey
                    + " state=" + task.state + " prio=" + priorityOf(foreground)
                    + " waited=" + (System.currentTimeMillis() - task.submittedAt) + "ms budget="
                    + seconds + "s queued_dropped=" + dropped + " active=" + running.get()
                    + " queued=" + queuedLocked()
                    + (neverStarted ? " (排队期放弃，未占用执行资源)" : " (调用方放弃等待，任务仍在跑)"));
            throw new IllegalStateException("源站 " + seconds + " 秒没有响应（站点可能已宕机或换域名）");
        } catch (ExecutionException error) {
            Throwable cause = error.getCause() == null ? error : error.getCause();
            if (cause instanceof Exception) {
                throw (Exception) cause;
            }
            throw new IllegalStateException(String.valueOf(cause.getMessage()), cause);
        }
    }

    private Task submit(String taskId, String key, boolean foreground, Callable<String> callable) {
        Task task = new Task(taskId, key == null ? "" : key, foreground, callable);
        synchronized (this) {
            live.put(task.taskId, task);
            if (foreground) {
                lastForegroundAt = System.currentTimeMillis();
                foregroundQueue.addLast(task);
            } else {
                if (backgroundCancelled) {
                    task.future.completeExceptionally(
                            new IllegalStateException("后台探针已取消"));
                    return task;
                }
                backgroundQueue.addLast(task);
            }
            log("SPIDER life task=" + task.taskId + " key=" + task.key + " state=queued prio="
                    + priorityOf(foreground) + " fg=" + foregroundQueue.size()
                    + " bg=" + backgroundQueue.size() + " active=" + running.get()
                    + " queued=" + queuedLocked());
            dispatchLocked();
        }
        return task;
    }

    /**
     * 把某个 key 尚在排队的请求立刻以 busy 结束（不触碰正在跑的任务）。
     *
     * @return 被丢弃的排队请求数
     */
    private int failQueuedLocked(String key, String excludeTaskId) {
        int dropped = 0;
        for (ArrayDeque<Task> queue : java.util.List.of(foregroundQueue, backgroundQueue)) {
            java.util.Iterator<Task> iterator = queue.iterator();
            while (iterator.hasNext()) {
                Task candidate = iterator.next();
                if (key.equals(candidate.key)
                        && (excludeTaskId == null || !excludeTaskId.equals(candidate.taskId))) {
                    iterator.remove();
                    candidate.state = CANCELLED;
                    candidate.finishedAt = System.currentTimeMillis();
                    live.remove(candidate.taskId);
                    candidate.future.completeExceptionally(new BusyException(BUSY_MESSAGE));
                    log("SPIDER life task=" + candidate.taskId + " key=" + candidate.key
                            + " state=cancelled result=dropped-queued reason=peer-abandoned");
                    dropped++;
                }
            }
        }
        return dropped;
    }

    private void dispatchLocked() {
        while (running.get() < maxRunning) {
            Task next = pollRunnableLocked();
            if (next == null) {
                return;
            }
            runningKeys.add(next.key);
            running.incrementAndGet();
            if (!next.foreground) {
                runningBackground.incrementAndGet();
            }
            final int slot = seq.incrementAndGet();
            next.state = RUNNING;
            next.startAt = System.currentTimeMillis();
            Thread thread = new Thread(() -> execute(next, slot),
                    "spider-" + next.key + "-" + slot);
            next.thread = thread;
            thread.setDaemon(true);
            int now = running.get();
            int peak;
            do {
                peak = maxActive.get();
            } while (now > peak && !maxActive.compareAndSet(peak, now));
            thread.start();
        }
    }

    private Task pollRunnableLocked() {
        Task picked = pollFrom(foregroundQueue);
        if (picked != null) {
            return picked;
        }
        // 后台最多占 runningBackground 条线程：给用户操作留出空闲槽位。
        if (runningBackground.get() >= backgroundLimit) {
            return null;
        }
        return pollFrom(backgroundQueue);
    }

    private Task pollFrom(ArrayDeque<Task> queue) {
        for (Task candidate : queue) {
            if (!runningKeys.contains(candidate.key)) {
                queue.remove(candidate);
                return candidate;
            }
        }
        return null;
    }

    private void execute(Task task, int slot) {
        long start = System.currentTimeMillis();
        String outcome = "ok";
        log("SPIDER life task=" + task.taskId + " key=" + task.key + " state=running prio="
                + priorityOf(task.foreground) + " wait=" + (start - task.submittedAt) + "ms active="
                + running.get() + " queued=" + queuedLocked() + " thread="
                + Thread.currentThread().getName());
        try {
            String value = task.callable.call();
            task.future.complete(value);
        } catch (Throwable error) {
            outcome = "error:" + error.getClass().getSimpleName();
            task.future.completeExceptionally(error);
        } finally {
            long cost = System.currentTimeMillis() - start;
            boolean wasAbandoned;
            synchronized (this) {
                runningKeys.remove(task.key);
                wasAbandoned = abandonedKeys.remove(task.key);
                abandonedAt.remove(task.key);
                running.decrementAndGet();
                if (!task.foreground) {
                    runningBackground.decrementAndGet();
                }
                dispatchLocked();
            }
            String finalState = task.cancelRequested
                    ? CANCELLED
                    : ("ok".equals(outcome) ? COMPLETED : FAILED);
            synchronized (this) {
                task.state = finalState;
                task.finishedAt = System.currentTimeMillis();
                live.remove(task.taskId);
            }
            log("SPIDER life task=" + task.taskId + " key=" + task.key + " state=" + finalState
                    + " prio=" + priorityOf(task.foreground) + " run=" + cost + "ms slot=" + slot
                    + " result=" + outcome + (task.abandoned ? " orphan=1" : "")
                    + (task.cancelRequested ? " cancel=" + task.cancelReason : "")
                    + " active=" + running.get() + " queued=" + queuedLocked()
                    + " abandoned=" + abandonedKeys.size());
            if (wasAbandoned) {
                log("SPIDER life task=" + task.taskId + " key=" + task.key
                        + " state=released after_abandon=1 run=" + cost + "ms");
            }
        }
    }

    /**
     * 取消一个具体任务。
     *
     * <p>排队中：直接从队列摘掉，调用方立刻拿到 CancelledException，不占用槽位。
     * <p>运行中：给调用方一个立刻返回的 CancelledException，同时 interrupt 工作线程并把
     * 任务标成 cancel-requested —— **槽位与 busy key 仍归这个任务所有**，直到 callable
     * 真正返回才在 execute() 的 finally 里释放。绝不在这里提前减 running。
     *
     * @return true 表示确实处理了（已排过取消也算 true，幂等）
     */
    boolean cancel(String taskId, String reason) {
        if (taskId == null || taskId.isEmpty()) {
            return false;
        }
        Task task = live.get(taskId);
        if (task == null) {
            log("SPIDER life task=" + taskId + " state=cancel result=not-found reason="
                    + safe(reason));
            return false;
        }
        synchronized (this) {
            boolean queued = removeFromQueuesLocked(task);
            if (queued) {
                task.state = CANCELLED;
                task.finishedAt = System.currentTimeMillis();
                live.remove(task.taskId);
                task.future.completeExceptionally(new CancelledException(reason));
                log("SPIDER life task=" + task.taskId + " key=" + task.key
                        + " state=cancelled result=dropped-queued reason=" + safe(reason)
                        + " active=" + running.get() + " queued=" + queuedLocked());
                return true;
            }
            if (task.cancelRequested) {
                log("SPIDER life task=" + task.taskId + " key=" + task.key
                        + " state=cancel-requested result=already reason=" + safe(reason));
                return true;
            }
            task.cancelRequested = true;
            task.cancelReason = safe(reason);
            task.state = CANCEL_REQUESTED;
            Thread worker = task.thread;
            if (worker != null) {
                worker.interrupt();
            }
            // 先放走等结果的调用方；底层线程若还没退出，槽位继续占着（pending=1）。
            task.future.completeExceptionally(new CancelledException(reason));
            log("SPIDER life task=" + task.taskId + " key=" + task.key
                    + " state=cancel-requested reason=" + safe(reason) + " pending=1 active="
                    + running.get() + " queued=" + queuedLocked());
            return true;
        }
    }

    /** 从两个队列里按对象身份摘掉任务。 */
    private boolean removeFromQueuesLocked(Task task) {
        boolean removed = foregroundQueue.remove(task);
        removed |= backgroundQueue.remove(task);
        return removed;
    }

    private int queuedLocked() {
        return foregroundQueue.size() + backgroundQueue.size();
    }

    private static String safe(String value) {
        return value == null || value.isEmpty() ? "caller" : value;
    }

    /**
     * 探针在阶段之间调用：有前台任务在排队或刚跑过，就让出一次调度机会。
     *
     * @return true 表示这一轮让路（调用方应直接进入下一阶段/下一站，不启动新调用）
     */
    boolean yieldToForeground() {
        boolean queued;
        synchronized (this) {
            queued = !foregroundQueue.isEmpty();
        }
        long sinceForeground = System.currentTimeMillis() - lastForegroundAt;
        if (queued || sinceForeground < 1500L) {
            log("SPIDER yield reason=" + (queued ? "fg-queued" : "fg-recent")
                    + " since_fg=" + sinceForeground + "ms");
            return true;
        }
        return false;
    }

    /** 前台有任务排队（用于探针决定是否继续下一站）。 */
    boolean hasForegroundWork() {
        synchronized (this) {
            return !foregroundQueue.isEmpty();
        }
    }

    /** 后台是否还有调用在跑（探针在阶段之间据此等待，避免与前台抢同一个来源）。 */
    boolean backgroundBusy() {
        return runningBackground.get() > 0;
    }

    /**
     * 等后台在跑的调用结束（最多等 maxMillis）。
     *
     * <p>探针在"前台正在用"的窗口里调用它，保证下一次溯源不会正好落在同一个 Spider 上。
     */
    void awaitBackgroundIdle(long maxMillis) {
        long deadline = System.currentTimeMillis() + Math.max(0L, maxMillis);
        while (runningBackground.get() > 0 && System.currentTimeMillis() < deadline) {
            try {
                Thread.sleep(50L);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                return;
            }
        }
    }

    /** 取消所有尚未开始的后台调用；已经开始的不受影响。 */
    void cancelBackground() {
        int dropped;
        synchronized (this) {
            backgroundCancelled = true;
            dropped = backgroundQueue.size();
            backgroundQueue.clear();
        }
        log("SPIDER bg cancel dropped=" + dropped);
    }

    /** 配置重载时恢复后台调度。 */
    void resumeBackground() {
        backgroundCancelled = false;
        log("SPIDER bg resume");
    }

    boolean isBackgroundCancelled() {
        return backgroundCancelled;
    }

    String snapshot() {
        synchronized (this) {
            return "SPIDER snapshot fg=" + foregroundQueue.size() + " bg=" + backgroundQueue.size()
                    + " running=" + running.get() + " running_bg=" + runningBackground.get()
                    + " bg_limit=" + backgroundLimit + " keys=" + runningKeys
                    + " abandoned=" + abandonedKeys
                    + " active=" + running.get() + " queued=" + queuedLocked()
                    + " max_active=" + maxActive.get() + " live=" + live.size()
                    + " bg_cancelled=" + backgroundCancelled;
        }
    }

    private static String priorityOf(boolean foreground) {
        return foreground ? "fg" : "bg";
    }

    private void log(String line) {
        Logger sink = logger;
        if (sink != null) {
            sink.log(line);
        }
    }

    Map<String, Integer> debugQueues() {
        synchronized (this) {
            return Map.of("fg", foregroundQueue.size(), "bg", backgroundQueue.size(),
                    "running", running.get());
        }
    }
}
