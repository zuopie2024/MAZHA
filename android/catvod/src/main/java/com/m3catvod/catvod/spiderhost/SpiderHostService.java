package com.m3catvod.catvod.spiderhost;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.function.Function;

/**
 * Process-wide bridge between the CatVod kernel (Runtime.setDialog callback / JS host openWeb)
 * and the Android presenter. All entry points either return a real future/result or report a
 * stable error code; nothing here fabricates an empty successful result.
 */
public final class SpiderHostService {
    public static final long DEFAULT_TIMEOUT_MS = 120_000L;

    private static final SpiderHostService INSTANCE =
            new SpiderHostService(DEFAULT_TIMEOUT_MS, createScheduler());

    private final long timeoutMs;
    private final ScheduledExecutorService scheduler;
    private final ConcurrentHashMap<String, SpiderDialogSession> sessions = new ConcurrentHashMap<>();
    private final Object presenterLock = new Object();
    private volatile SpiderHostPresenter presenter;

    /** Production singleton. */
    public static SpiderHostService get() {
        return INSTANCE;
    }

    /** Injectable constructor for JVM tests. */
    public SpiderHostService(long timeoutMs, ScheduledExecutorService scheduler) {
        if (timeoutMs < 1) throw new IllegalArgumentException("timeoutMs must be positive");
        if (scheduler == null) throw new IllegalArgumentException("scheduler is required");
        this.timeoutMs = timeoutMs;
        this.scheduler = scheduler;
    }

    private static ScheduledExecutorService createScheduler() {
        return Executors.newSingleThreadScheduledExecutor(runnable -> {
            Thread thread = new Thread(runnable, "spider-host-timeout");
            thread.setDaemon(true);
            return thread;
        });
    }

    public void setPresenter(SpiderHostPresenter next) {
        synchronized (presenterLock) {
            if (presenter == next) return;
            if (presenter != null) {
                presenter = null;
                cancelAll(SpiderHostException.LIFECYCLE_CANCELLED);
            }
            presenter = next;
        }
    }

    /** Detach only if it is still the expected presenter (old Activity onDestroy race). */
    public void detachPresenter(SpiderHostPresenter expected) {
        synchronized (presenterLock) {
            if (expected != null && presenter != expected) return;
            presenter = null;
        }
        cancelAll(SpiderHostException.LIFECYCLE_CANCELLED);
    }

    public SpiderHostPresenter getPresenter() {
        return presenter;
    }

    private boolean presenterAvailable() {
        SpiderHostPresenter current = presenter;
        if (current == null) return false;
        try {
            return current.isAvailable();
        } catch (Throwable error) {
            return false;
        }
    }

    /** Called by the CatVod kernel via Runtime.setDialog. */
    public CompletableFuture<String> dialog(String options,
                                            Function<String, CompletableFuture<String>> callback) {
        if (!presenterAvailable()) {
            return failed(new SpiderHostException(SpiderHostException.UNAVAILABLE, "no Activity presenter attached"));
        }
        final SpiderDialogSession session;
        try {
            session = SpiderDialogSession.parse(options, callback, this::refresh);
        } catch (SpiderHostException error) {
            return failed(error);
        } catch (RuntimeException error) {
            return failed(new SpiderHostException(SpiderHostException.INVALID_OPTIONS, String.valueOf(error.getMessage())));
        }
        final SpiderHostPresenter owner = presenter;
        final CompletableFuture<String> result = session.getResult();
        sessions.put(session.getId(), session);
        final ScheduledFuture<?> timeout = scheduler.schedule(session::timeout, timeoutMs, TimeUnit.MILLISECONDS);
        result.whenComplete((value, error) -> {
            timeout.cancel(false);
            sessions.remove(session.getId(), session);
            if (!session.isFinished()) session.cancelByOwner();
            dismissQuietly(owner, session);
        });
        if (!result.isDone()) {
            try {
                owner.present(session);
            } catch (Throwable error) {
                session.fail(SpiderHostException.PRESENTER_FAILED, describe(error));
            }
        }
        return result;
    }

    private void refresh(SpiderDialogSession session) {
        SpiderHostPresenter current = presenter;
        if (current == null) {
            session.fail(SpiderHostException.LIFECYCLE_CANCELLED, "presenter detached while dialog was open");
            return;
        }
        try {
            current.refresh(session);
        } catch (Throwable error) {
            session.fail(SpiderHostException.PRESENTER_FAILED, describe(error));
        }
    }

    private static void dismissQuietly(SpiderHostPresenter presenter, SpiderDialogSession session) {
        if (presenter == null) return;
        try {
            presenter.dismiss(session);
        } catch (Throwable ignored) {
            // The session is already finished; a presenter teardown error has nowhere left to go.
        }
    }

    /** openWeb wrapper for Host implementations; never throws. */
    public OpenWebResult openWeb(String options) {
        final SpiderWebOptions parsed = SpiderWebOptions.parse(options);
        if (parsed == null) {
            return OpenWebResult.failure(SpiderHostException.OPENWEB_INVALID, "invalid openWeb options");
        }
        SpiderHostPresenter current = presenter;
        if (current == null || !presenterAvailable()) {
            return OpenWebResult.failure(SpiderHostException.OPENWEB_NO_ACTIVITY, "no Activity presenter attached");
        }
        try {
            OpenWebResult result = current.openWeb(parsed);
            if (result == null) {
                return OpenWebResult.failure(SpiderHostException.OPENWEB_NO_HANDLER, "presenter returned no result");
            }
            return result;
        } catch (Throwable error) {
            return OpenWebResult.failure(SpiderHostException.PRESENTER_FAILED, describe(error));
        }
    }

    /** Fail every pending dialog with a stable code (engine destroy / Activity detach). */
    public void cancelAll(String code) {
        List<SpiderDialogSession> pending = new ArrayList<>(sessions.values());
        for (SpiderDialogSession session : pending) {
            try {
                session.fail(code == null ? SpiderHostException.LIFECYCLE_CANCELLED : code, "dialog cancelled by host");
            } catch (Throwable ignored) {
                // best effort: completion callbacks already dismiss the presenter
            }
        }
    }

    public int pendingCount() {
        return sessions.size();
    }

    /** Test/shutdown helper: fail pending sessions and stop the timeout thread. */
    public void shutdown() {
        cancelAll(SpiderHostException.LIFECYCLE_CANCELLED);
        scheduler.shutdownNow();
    }

    private static CompletableFuture<String> failed(Throwable error) {
        CompletableFuture<String> future = new CompletableFuture<>();
        future.completeExceptionally(error);
        return future;
    }

    private static String describe(Throwable error) {
        if (error == null) return "unknown error";
        Throwable cause = error.getCause();
        String message = error.getMessage();
        if ((message == null || message.isEmpty()) && cause != null) message = cause.toString();
        return message == null || message.isEmpty() ? error.toString() : message;
    }
}
