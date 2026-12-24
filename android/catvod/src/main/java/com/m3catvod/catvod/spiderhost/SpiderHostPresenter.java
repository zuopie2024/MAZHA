package com.m3catvod.catvod.spiderhost;

/**
 * UI surface that presents Spider host requests (dialog + openWeb). Implementations live in the
 * app module; the kernel-only module talks to this interface so the contract stays testable and
 * every missing capability fails with a stable code instead of pretending success.
 */
public interface SpiderHostPresenter {
    /** True only while an Activity is attached and able to show windows. */
    boolean isAvailable();

    /** Show a new dialog. Must post to the UI thread and must tolerate a finished session. */
    void present(SpiderDialogSession session);

    /** Re-render an open dialog after a callback patch. Unknown/closed sessions are ignored. */
    void refresh(SpiderDialogSession session);

    /** Close a dialog because the session completed, was cancelled or the engine was torn down. */
    void dismiss(SpiderDialogSession session);

    /** Start the web flow. The result says whether the request was accepted, with a stable code. */
    OpenWebResult openWeb(SpiderWebOptions options);
}
