package com.m3catvod

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.util.Base64
import android.util.TypedValue
import android.view.Gravity
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.m3catvod.catvod.spiderhost.OpenWebResult
import com.m3catvod.catvod.spiderhost.SpiderDialogSession
import com.m3catvod.catvod.spiderhost.SpiderHostException
import com.m3catvod.catvod.spiderhost.SpiderHostPresenter
import com.m3catvod.catvod.spiderhost.SpiderWebOptions
import org.json.JSONArray
import org.json.JSONObject

/**
 * Android presentation for the FongMi Spider dialog / openWeb contract.
 *
 * The dialog state machine lives in [SpiderDialogSession] (pure Java, unit tested); this class only
 * renders snapshots and forwards clicks. Invalid options never reach this class (the service fails
 * them synchronously). Rendering failures fail the session with a stable SPIDER_HOST_* code rather
 * than leaving an empty dialog that looks successful.
 *
 * Upstream FongMi keeps one AlertDialog per dialog request (dialogs can stack), so every session
 * gets its own [Rendered] entry; none of the state is shared between concurrently open dialogs.
 */
class SpiderHostUi(private val activity: Activity) : SpiderHostPresenter {
    /** Per-session view state; touched on the main thread only. */
    private class Rendered(
        val dialog: AlertDialog,
        val root: LinearLayout,
        var snapshot: JSONObject,
        var values: LinkedHashMap<String, () -> Any?> = LinkedHashMap(),
        var suppressDismiss: Boolean = false,
        var ownedWindow: Boolean = false,
    )

    private val main = Handler(Looper.getMainLooper())
    private val rendered = LinkedHashMap<String, Rendered>()

    override fun isAvailable(): Boolean = !activity.isFinishing && !activity.isDestroyed

    override fun present(session: SpiderDialogSession) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            presentOnMain(session)
        } else {
            main.post { presentOnMain(session) }
        }
    }

    private fun presentOnMain(session: SpiderDialogSession) {
        if (!isAvailable()) {
            session.fail(SpiderHostException.PRESENTER_FAILED, "No foreground Activity for dialog")
            return
        }
        if (session.isFinished()) return
        if (rendered.containsKey(session.getId())) return
        val snapshot = try {
            JSONObject(session.snapshot().toString())
        } catch (error: Throwable) {
            session.fail(SpiderHostException.PRESENTER_FAILED, "Dialog snapshot failed: $error")
            return
        }
        val root = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(8), dp(20), dp(8))
        }
        val scroll = ScrollView(activity).apply {
            addView(root, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        val title = snapshot.optString("title")
        val builder = AlertDialog.Builder(activity)
        builder.setTitle(if (title.isBlank()) "Dialog" else title)
        builder.setView(scroll)
        // Upstream: setCancelable(flag(json, "cancelable", true)); busy does not change it.
        builder.setCancelable(snapshot.optBoolean("cancelable", true))
        val created = builder.create()
        val entry = Rendered(created, root, snapshot)
        created.setOnDismissListener { onDialogDismissed(session, entry) }
        rendered[session.getId()] = entry
        try {
            AppWindowGuard.enterOwnedWindow()
            entry.ownedWindow = true
            created.show()
            if (!render(session, entry)) {
                dismissRendered(session, entry)
            }
        } catch (error: Throwable) {
            dismissRendered(session, entry)
            session.fail(SpiderHostException.PRESENTER_FAILED, "Dialog show failed: $error")
        }
    }

    override fun refresh(session: SpiderDialogSession) {
        main.post {
            if (session.isFinished()) return@post
            val entry = rendered[session.getId()] ?: return@post
            try {
                if (!render(session, entry)) dismissRendered(session, entry)
            } catch (error: Throwable) {
                dismissRendered(session, entry)
                session.fail(SpiderHostException.PRESENTER_FAILED, "Dialog refresh failed: $error")
            }
        }
    }

    override fun dismiss(session: SpiderDialogSession) {
        main.post {
            val entry = rendered[session.getId()] ?: return@post
            dismissRendered(session, entry)
        }
    }

    override fun openWeb(options: SpiderWebOptions): OpenWebResult {
        if (!isAvailable()) {
            return OpenWebResult.failure(
                SpiderHostException.OPENWEB_NO_ACTIVITY, "No foreground Activity for openWeb")
        }
        return try {
            activity.startActivity(SpiderWebActivity.intent(activity, options.toJson()))
            OpenWebResult.success()
        } catch (error: Throwable) {
            OpenWebResult.failure(
                SpiderHostException.OPENWEB_START_FAILED, "openWeb launch failed: $error")
        }
    }

    /** Called from MainActivity.onDestroy; the service is detached first so late completions are ignored. */
    fun release() {
        val work = Runnable {
            val entries = rendered.values.toList()
            rendered.clear()
            for (entry in entries) {
                entry.suppressDismiss = true
                try { entry.dialog.dismiss() } catch (_: Throwable) {}
                releaseOwnedWindow(entry)
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) work.run() else main.post(work)
    }

    private fun dismissRendered(session: SpiderDialogSession, entry: Rendered) {
        entry.suppressDismiss = true
        if (rendered[session.getId()] === entry) rendered.remove(session.getId())
        try { entry.dialog.dismiss() } catch (_: Throwable) {}
        releaseOwnedWindow(entry)
    }

    private fun onDialogDismissed(session: SpiderDialogSession, entry: Rendered) {
        val wasSuppressed = entry.suppressDismiss
        if (rendered[session.getId()] === entry) rendered.remove(session.getId())
        releaseOwnedWindow(entry)
        if (!wasSuppressed) session.dismissByUser()
    }

    private fun releaseOwnedWindow(entry: Rendered) {
        if (!entry.ownedWindow) return
        entry.ownedWindow = false
        AppWindowGuard.exitOwnedWindow()
    }

    /**
     * Re-render [entry] from a fresh snapshot. Returns false when rendering failed and the
     * session was failed with a stable code (QR encode / image decode), so the caller tears the
     * window down instead of leaving a half-rendered dialog that could still "succeed".
     */
    private fun render(session: SpiderDialogSession, entry: Rendered): Boolean {
        val oldSnapshot = entry.snapshot
        val oldInputs = indexInputs(oldSnapshot)
        val drafts = LinkedHashMap<String, Any?>()
        for ((name, getter) in entry.values) {
            try { drafts[name] = getter.invoke() } catch (_: Throwable) {}
        }
        val snapshot = JSONObject(session.snapshot().toString())
        val root = entry.root
        root.removeAllViews()
        val newValues = LinkedHashMap<String, () -> Any?>()
        val busy = snapshot.optBoolean("busy", false)

        val message = snapshot.optString("message")
        if (message.isNotEmpty()) {
            root.addView(TextView(activity).apply {
                text = message
                setTextIsSelectable(true)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
                setPadding(0, dp(4), 0, dp(8))
            })
        }
        val qrcode = snapshot.optString("qrcode")
        if (qrcode.isNotEmpty()) {
            val size = snapshot.optInt("qrcodeSize", SpiderDialogSession.DEFAULT_QRCODE_SIZE)
            val bitmap = encodeQr(qrcode, size)
            if (bitmap == null) {
                session.fail(SpiderHostException.QR_ENCODE_FAILED, "Dialog qrcode cannot be encoded")
                return false
            }
            root.addView(ImageView(activity).apply {
                setImageBitmap(bitmap)
                adjustViewBounds = true
                contentDescription = qrcode
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                    gravity = Gravity.CENTER_HORIZONTAL
                    topMargin = dp(4)
                    bottomMargin = dp(8)
                }
            })
        }
        val image = snapshot.optString("image")
        if (image.isNotEmpty()) {
            val bitmap = decodeImage(image)
            if (bitmap == null) {
                session.fail(SpiderHostException.IMAGE_DECODE_FAILED, "Dialog image could not be decoded")
                return false
            }
            root.addView(ImageView(activity).apply {
                setImageBitmap(bitmap)
                adjustViewBounds = true
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            })
        }

        val inputs = snapshot.optJSONArray("inputs") ?: JSONArray()
        for (index in 0 until inputs.length()) {
            val input = inputs.optJSONObject(index) ?: continue
            val name = input.optString("name")
            val old = oldInputs[name]
            val initial = chooseInitialValue(input, old, drafts[name])
            renderInput(root, input, name, initial, newValues)
        }

        val buttonRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
            setPadding(0, dp(12), 0, 0)
        }
        if (snapshot.optBoolean("copyable", false) && message.isNotEmpty()) {
            buttonRow.addView(actionButton("Copy", !busy) {
                val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                clipboard.setPrimaryClip(ClipData.newPlainText("Dialog", message))
                Toast.makeText(activity, "Copied", Toast.LENGTH_SHORT).show()
            })
        }
        val activeButton = snapshot.optString("activeButton", "")
        val buttons = snapshot.optJSONArray("buttons") ?: JSONArray()
        for (index in 0 until buttons.length()) {
            val button = buttons.optJSONObject(index) ?: continue
            val id = button.optString("id")
            val enabled = button.optBoolean("enabled", true)
            val label = if (busy && id == activeButton) "Processing" else button.optString("label", id)
            buttonRow.addView(actionButton(label, enabled) {
                submit(session, entry, id)
            })
        }
        // Upstream only adds the implicit negative "Cancel" button for the default OK dialog.
        // Custom-button dialogs rely on cancelable (back / outside) for a null result.
        if (snapshot.optBoolean("defaultButtons", false)) {
            buttonRow.addView(actionButton("Cancel", true) { session.dismissByUser() })
        }
        val buttonScroll = HorizontalScrollView(activity).apply {
            isHorizontalScrollBarEnabled = false
            addView(buttonRow)
        }
        root.addView(buttonScroll)

        entry.snapshot = snapshot
        entry.values = newValues
        return true
    }

    private fun indexInputs(snapshot: JSONObject): Map<String, JSONObject> {
        val out = LinkedHashMap<String, JSONObject>()
        val inputs = snapshot.optJSONArray("inputs") ?: JSONArray()
        for (index in 0 until inputs.length()) {
            val input = inputs.optJSONObject(index) ?: continue
            out[input.optString("name")] = input
        }
        return out
    }

    /**
     * Preserve the user's in-progress edit unless the new snapshot changed this input's value
     * programmatically (a callback `values` patch); upstream applyUpdate only writes changed fields.
     */
    private fun chooseInitialValue(input: JSONObject, old: JSONObject?, draft: Any?): Any? {
        val current = snapshotValue(input)
        if (old == null || draft == null) return current
        val previous = snapshotValue(old)
        return if (snapshotValuesEqual(previous, current)) draft else current
    }

    private fun snapshotValue(input: JSONObject): Any? {
        return if (input.optBoolean("multiple", false)) {
            val array = input.optJSONArray("value") ?: JSONArray()
            val list = ArrayList<String>()
            for (index in 0 until array.length()) list.add(array.optString(index))
            list
        } else {
            input.optString("value", "")
        }
    }

    private fun snapshotValuesEqual(a: Any?, b: Any?): Boolean = when {
        a is List<*> && b is List<*> -> a.size == b.size && a.indices.all { a[it] == b[it] }
        else -> a == b
    }

    private fun renderInput(
        root: LinearLayout,
        input: JSONObject,
        name: String,
        initial: Any?,
        out: MutableMap<String, () -> Any?>,
    ) {
        val type = input.optString("type", "text")
        val label = input.optString("label", name)
        val helper = input.optString("helperText")
        val required = input.optBoolean("required", false)
        // snapshot already folds busy into each input's enabled flag.
        val enabled = input.optBoolean("enabled", true)
        root.addView(TextView(activity).apply {
            text = if (required) "$label *" else label
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setPadding(0, dp(8), 0, 0)
        })
        if (helper.isNotEmpty()) {
            root.addView(TextView(activity).apply {
                text = helper
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                alpha = 0.7f
            })
        }
        when (type) {
            "select" -> renderSelect(root, input, name, initial as? String ?: "", enabled, out)
            "multiselect" -> renderMultiSelect(root, input, name, initial as? List<*> ?: emptyList<Any>(), enabled, out)
            else -> {
                val editor = EditText(activity).apply {
                    isEnabled = enabled
                    setText(initial as? String ?: "")
                    when (type) {
                        "password" -> inputType =
                            InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
                        "number" -> inputType = InputType.TYPE_CLASS_NUMBER
                        "phone" -> inputType = InputType.TYPE_CLASS_PHONE
                        "textarea" -> {
                            inputType = InputType.TYPE_CLASS_TEXT or
                                InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                            minLines = 3
                            gravity = Gravity.TOP or Gravity.START
                        }
                        else -> inputType = InputType.TYPE_CLASS_TEXT
                    }
                }
                root.addView(editor, LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
                out[name] = { editor.text?.toString() ?: "" }
            }
        }
        val error = input.optJSONObject("error")
        if (error != null) {
            root.addView(TextView(activity).apply {
                text = "${error.optString("message", error.optString("code"))} " +
                    "[${error.optString("code")}]"
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setTextColor(Color.rgb(211, 47, 47))
            })
        }
    }

    private fun renderSelect(
        root: LinearLayout,
        input: JSONObject,
        name: String,
        initial: String,
        enabled: Boolean,
        out: MutableMap<String, () -> Any?>,
    ) {
        val entries = ArrayList(readChoices(input))
        // Upstream keeps an initially empty select empty (autoComplete TextView); Spinner needs a
        // leading placeholder row so index 0 does not silently mean "first choice".
        if (entries.none { it.first == initial }) {
            entries.add(0, "" to "")
        }
        val labels = entries.map { it.second }
        val spinner = Spinner(activity).apply {
            isEnabled = enabled
            adapter = ArrayAdapter(
                activity, android.R.layout.simple_spinner_item, labels).apply {
                setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item)
            }
            val position = entries.indexOfFirst { it.first == initial }.let { if (it < 0) 0 else it }
            setSelection(position)
        }
        root.addView(spinner, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        out[name] = { entries.getOrNull(spinner.selectedItemPosition)?.first ?: "" }
    }

    private fun renderMultiSelect(
        root: LinearLayout,
        input: JSONObject,
        name: String,
        initial: List<*>,
        enabled: Boolean,
        out: MutableMap<String, () -> Any?>,
    ) {
        val entries = readChoices(input)
        val selected = HashSet<String>()
        for (item in initial) if (item is String) selected.add(item)
        val boxes = ArrayList<Pair<String, CheckBox>>()
        for ((value, label) in entries) {
            val box = CheckBox(activity).apply {
                text = label
                isChecked = selected.contains(value)
                isEnabled = enabled
            }
            boxes.add(value to box)
            root.addView(box)
        }
        out[name] = {
            val chosen = ArrayList<String>()
            for ((value, box) in boxes) if (box.isChecked) chosen.add(value)
            chosen
        }
    }

    private fun readChoices(input: JSONObject): List<Pair<String, String>> {
        val choices = input.optJSONArray("choices") ?: JSONArray()
        val entries = ArrayList<Pair<String, String>>()
        for (index in 0 until choices.length()) {
            val choice = choices.optJSONObject(index) ?: continue
            entries.add(choice.optString("value") to choice.optString("label", choice.optString("value")))
        }
        return entries
    }

    private fun submit(session: SpiderDialogSession, entry: Rendered, buttonId: String) {
        val payload = HashMap<String, Any?>()
        for ((name, getter) in entry.values) payload[name] = getter.invoke()
        try {
            session.submit(buttonId, payload)
        } catch (error: Throwable) {
            // submit() itself is fail-closed, this is a defensive guard only.
            session.fail(SpiderHostException.SUBMIT_INVALID, "Dialog submit failed: $error")
        }
    }

    private fun actionButton(label: String, enabled: Boolean, onClick: () -> Unit): Button =
        Button(activity).apply {
            text = label
            isEnabled = enabled
            setOnClickListener { onClick() }
        }

    private fun encodeQr(text: String, sizeDp: Int): Bitmap? {
        return try {
            val pixels = (sizeDp * activity.resources.displayMetrics.density).toInt()
                .coerceIn(64, 2048)
            val hints = HashMap<EncodeHintType, Any>()
            hints[EncodeHintType.MARGIN] = 1
            hints[EncodeHintType.CHARACTER_SET] = "UTF-8"
            val matrix = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, pixels, pixels, hints)
            val width = matrix.width
            val height = matrix.height
            val argb = IntArray(width * height)
            for (y in 0 until height) {
                val offset = y * width
                for (x in 0 until width) {
                    argb[offset + x] = if (matrix[x, y]) Color.BLACK else Color.WHITE
                }
            }
            Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply {
                setPixels(argb, 0, width, 0, 0, width, height)
            }
        } catch (error: Throwable) {
            null
        }
    }

    private fun decodeImage(data: String): Bitmap? {
        return try {
            val comma = data.indexOf(',')
            if (!data.startsWith("data:image/") || comma < 0) return null
            val bytes = Base64.decode(data.substring(comma + 1), Base64.DEFAULT)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } catch (error: Throwable) {
            null
        }
    }

    private fun dp(value: Int): Int =
        (value * activity.resources.displayMetrics.density).toInt()
}
