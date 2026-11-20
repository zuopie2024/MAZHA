package com.m3catvod

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException

/**
 * D 阶段 P3：面向用户的备份交付（SAF）。
 *
 * 为什么必须走系统选择器：
 * `Android/data/<pkg>/files/backups/...` 虽然在 `adb` 下可读，但对用户来说
 * 那是个隐藏目录 —— 「文件存在」不等于「用户已经拿到备份」。这里用
 * `ACTION_CREATE_DOCUMENT` 让用户自己选位置（下载/文档/网盘 App 都行），
 * 再用 `ACTION_OPEN_DOCUMENT` 让他能把文件选回来。
 *
 * 只做两件事，不碰任何登录/凭证实现：
 * * `exportText`：把整包文本写进用户选的文件（覆盖写，UTF-8）；
 * * `pickText`：读用户选的文件全文（用于恢复）。
 */
class DocumentBridge(private val activity: Activity) {

    companion object {
        const val CHANNEL = "m3catvod/documents"
        private const val TAG = "M3C"
        private const val REQ_CREATE = 4921
        private const val REQ_OPEN = 4922
        private const val MIME_JSON = "application/json"
    }

    private var channel: MethodChannel? = null
    private var pendingCreate: MethodChannel.Result? = null
    private var pendingOpen: MethodChannel.Result? = null
    private var pendingContent: String? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, CHANNEL).also { ch ->
            ch.setMethodCallHandler { call, result -> handle(call, result) }
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "exportText" -> exportText(call, result)
            "pickText" -> pickText(result)
            else -> result.notImplemented()
        }
    }

    private fun exportText(call: MethodCall, result: MethodChannel.Result) {
        val content = call.argument<String>("content")
        val fileName = call.argument<String>("fileName") ?: "mazha-backup.json"
        if (content == null) {
            result.error("bad_args", "content 为空", null)
            return
        }
        if (pendingCreate != null) {
            result.error("busy", "已经有一个导出请求在进行", null)
            return
        }
        pendingCreate = result
        pendingContent = content
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = MIME_JSON
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        try {
            activity.startActivityForResult(intent, REQ_CREATE)
        } catch (e: Exception) {
            pendingCreate = null
            pendingContent = null
            result.error("no_picker", e.message, null)
        }
    }

    private fun pickText(result: MethodChannel.Result) {
        if (pendingOpen != null) {
            result.error("busy", "已经有一个选择请求在进行", null)
            return
        }
        pendingOpen = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf(MIME_JSON, "text/plain", "application/octet-stream"),
            )
        }
        try {
            activity.startActivityForResult(intent, REQ_OPEN)
        } catch (e: Exception) {
            pendingOpen = null
            result.error("no_picker", e.message, null)
        }
    }

    /** @return true 表示这个 requestCode 归本桥处理。 */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        when (requestCode) {
            REQ_CREATE -> {
                val result = pendingCreate ?: return true
                pendingCreate = null
                val content = pendingContent ?: ""
                pendingContent = null
                val uri: Uri? = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null) // 用户取消：不是错误
                    return true
                }
                try {
                    activity.contentResolver.openOutputStream(uri, "wt")?.use { out ->
                        out.write(content.toByteArray(Charsets.UTF_8))
                        out.flush()
                    } ?: throw FileNotFoundException(uri.toString())
                    Log.i(TAG, "DOC export ok uri=$uri bytes=${content.toByteArray(Charsets.UTF_8).size}")
                    result.success(uri.toString())
                } catch (e: Exception) {
                    Log.w(TAG, "DOC export failed: ${e.message}")
                    result.error("write_failed", e.message, null)
                }
                return true
            }
            REQ_OPEN -> {
                val result = pendingOpen ?: return true
                pendingOpen = null
                val uri: Uri? = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                    return true
                }
                try {
                    val text = activity.contentResolver.openInputStream(uri)?.use { input ->
                        input.readBytes().toString(Charsets.UTF_8)
                    } ?: throw FileNotFoundException(uri.toString())
                    Log.i(TAG, "DOC pick ok name=${displayName(uri)} bytes=${text.toByteArray(Charsets.UTF_8).size}")
                    result.success(text)
                } catch (e: Exception) {
                    Log.w(TAG, "DOC pick failed: ${e.message}")
                    result.error("read_failed", e.message, null)
                }
                return true
            }
        }
        return false
    }

    private fun displayName(uri: Uri): String {
        return try {
            activity.contentResolver.query(uri, null, null, null, null)?.use { c ->
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0 && c.moveToFirst()) c.getString(idx) else uri.lastPathSegment ?: ""
            } ?: (uri.lastPathSegment ?: "")
        } catch (e: Exception) {
            uri.lastPathSegment ?: ""
        }
    }
}
