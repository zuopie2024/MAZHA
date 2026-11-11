package com.m3catvod

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * SOURCE-P2-08B2-2：把导出的诊断 JSONL 交给 Android 系统分享面板。
 *
 * 只做一件事：`shareFile(path, name, mime)` → FileProvider URI → ACTION_SEND。
 * 不读取文件内容、不上传、不决定保存位置（由系统面板里的用户选择）。
 */
class ShareBridge(
    private val messenger: BinaryMessenger,
    private val context: Context,
) {

    companion object {
        const val CHANNEL = "m3catvod/share"
    }

    fun attach() {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "shareFile") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            val name = call.argument<String>("name") ?: "diagnostics.jsonl"
            val mime = call.argument<String>("mime") ?: "application/x-ndjson"
            if (path.isNullOrEmpty()) {
                result.error("bad_args", "path is required", null)
                return@setMethodCallHandler
            }
            try {
                val file = File(path)
                if (!file.exists()) {
                    result.error("missing", "export file not found", path)
                    return@setMethodCallHandler
                }
                val authority = "${context.packageName}.fileprovider"
                val uri: Uri = FileProvider.getUriForFile(context, authority, file)
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = mime
                    putExtra(Intent.EXTRA_STREAM, uri)
                    putExtra(Intent.EXTRA_TITLE, name)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                val chooser = Intent.createChooser(send, "保存诊断文件").apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(chooser)
                result.success(true)
            } catch (t: Throwable) {
                result.error("share_failed", t.message ?: t.javaClass.simpleName, null)
            }
        }
    }
}
