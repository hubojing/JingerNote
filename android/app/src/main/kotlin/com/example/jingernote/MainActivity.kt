package com.example.jingernote

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.Settings
import android.util.Base64
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.jingernote/saf"
    private var pendingResult: MethodChannel.Result? = null
    private val PICK_DIR_REQ = 9301
    private val ioExecutor = Executors.newCachedThreadPool()

    companion object {
        private const val MIME_DIR = DocumentsContract.Document.MIME_TYPE_DIR
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickDirectory" -> {
                        pendingResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                            // 关键：必须声明授予的权限是「可持久化」的，否则在部分 ROM
                            // （如小米 HyperOS / Android 16）上 takePersistableUriPermission
                            // 会抛 SecurityException（被吞掉）→ 持久授权从未生效 →
                            // 会话内能写、重启后读不到（正是「列表为空」的根因）。
                            // PREFIX 标志保证 tree URI 的持久授权覆盖其下所有子文档。
                            intent.addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION
                                        or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                                        or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                                        or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
                            )
                            startActivityForResult(intent, PICK_DIR_REQ)
                        } catch (e: Exception) {
                            result.error("PICK_FAILED", e.message, null)
                            pendingResult = null
                        }
                    }
                    // 把 SAF tree URI 转换成真实文件系统绝对路径（仅主存储 primary 可行）。
                    // 纯字符串派生，不依赖任何授权——即使重启后 SAF 持久授权已失效，
                    // 也能把旧的 content:// tree URI 映射到同一物理文件夹，从而用 dart:io
                    // （配合「所有文件访问」权限）跨重启稳定读取，彻底绕开 SAF 持久授权
                    // 在部分 ROM（如小米 HyperOS）上失效导致「重启后列表空白」的问题。
                    // 非主存储（SD 卡等）无法安全转换，返回 null，上层自动退回 SAF 模式。
                    "treeUriToPath" -> {
                        val uriStr = call.argument<String>("treeUri")
                        var p: String? = null
                        if (uriStr != null) {
                            try {
                                p = treeUriToPath(Uri.parse(uriStr))
                            } catch (e: Exception) {
                                Log.w("JingerNote", "treeUriToPath 失败: ${e.message}")
                            }
                        }
                        result.success(p)
                    }
                    "safStat", "safList", "safMkdir", "safWrite", "safRead", "safDelete", "safExists" -> {
                        // 文件 IO 放到后台线程，避免阻塞 UI 线程（潜在的 ANR）。
                        ioExecutor.execute {
                            try {
                                val r = handleSaf(call.method, call.arguments)
                                result.success(r)
                            } catch (e: Exception) {
                                result.error("SAF_ERR", e.message ?: "unknown", null)
                            }
                        }
                    }
                    // 用原生 SharedPreferences 持久化关键配置（最可靠，不依赖 path_provider
                    // 在某些机型上返回不可写目录导致配置静默丢失、目录被默认覆盖）。
                    "getAppSetting" -> {
                        val key = call.argument<String>("key")
                        val prefs = getSharedPreferences("jingernote_cfg", MODE_PRIVATE)
                        result.success(prefs.getString(key, null))
                    }
                    "setAppSetting" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        val prefs = getSharedPreferences("jingernote_cfg", MODE_PRIVATE)
                        // 用 commit() 同步落盘，保证在用户重启前数据目录配置已写入，
                        // 避免 apply() 异步写在某些 ROM 上偶发未落盘导致「位置还原」。
                        val ok = prefs.edit().putString(key, value).commit()
                        result.success(ok)
                    }
                    // 检查 SAF tree URI 的持久授权是否仍然有效（重启 / 更新后可能失效）。
                    // 用「tree 文档 id」做匹配，避免 URI 字符串因编码/结尾斜杠等细微差异
                    // 导致精确相等判断漏判（漏判会让冷启动自愈弹窗永不出现）。
                    "safHasPermission" -> {
                        val uriStr = call.argument<String>("treeUri")
                        var has = false
                        if (uriStr != null) {
                            try {
                                val uri = Uri.parse(uriStr)
                                val targetTreeId = DocumentsContract.getTreeDocumentId(uri)
                                for (p in contentResolver.persistedUriPermissions) {
                                    val pTreeId = DocumentsContract.getTreeDocumentId(p.uri)
                                    if (pTreeId == targetTreeId) {
                                        has = true
                                        break
                                    }
                                }
                            } catch (e: Exception) {
                                android.util.Log.w(
                                    "JingerNote",
                                    "safHasPermission 解析失败: ${e.message}",
                                )
                            }
                        }
                        result.success(has)
                    }
                    // 是否已授予「所有文件访问」（MANAGE_EXTERNAL_STORAGE，Android 11+）。
                    // 用系统 Environment.isExternalStorageManager() 判断，比 permission_handler
                    // 在小米 HyperOS 上的返回值可靠得多（后者常报「未授权」实则已授权或反之）。
                    "hasAllFilesAccess" -> {
                        result.success(
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                                Environment.isExternalStorageManager(),
                        )
                    }
                    // 打开系统「所有文件访问」设置页（定位到本应用）。用
                    // ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION，直接跳转到本 App 的
                    // 「允许管理所有文件」开关页，用户开完返回即可。规避 permission_handler
                    // 在小米上打不开正确设置页、导致「未获得权限」的问题。
                    "openAllFilesAccessSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION)
                                intent.data = Uri.parse("package:$packageName")
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        } catch (e: Exception) {
                            result.error("OPEN_ALL_FILES_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_DIR_REQ) {
            val result = pendingResult
            pendingResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                val uri = data.data
                if (uri != null) {
                    try {
                        val takeFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                        contentResolver.takePersistableUriPermission(uri, takeFlags)
                        android.util.Log.i("JingerNote", "SAF 持久授权成功: $uri")
                    } catch (e: Exception) {
                        // 持久授权失败时明确记录（不再静默吞掉），便于真机定位。
                        // 本次会话仍可用（临时授权有效），但重启后可能需重新选择。
                        android.util.Log.e(
                            "JingerNote",
                            "SAF 持久授权失败（重启后可能需重新选择）: ${e.javaClass.simpleName}: ${e.message}",
                        )
                    }
                // 返回 tree URI 与（主存储下）真实绝对路径：
                // - 若已授予「所有文件访问」权限，Dart 侧优先用绝对路径走 dart:io，
                //   跨重启稳定，彻底规避 SAF 持久授权在部分 ROM 上失效的问题；
                // - 否则退回纯 tree URI，走 SAF 文档树读写。
                result?.success(
                    mapOf(
                        "treeUri" to uri.toString(),
                        "path" to (treeUriToPath(uri) ?: ""),
                    ),
                )
                } else {
                    result?.success(null)
                }
            } else {
                result?.success(null) // 用户取消
            }
        }
    }

    /// 把 SAF tree URI 解析为主存储上的真实绝对路径（仅 `primary:` 卷支持）。
    /// 例如 `content://.../tree/primary:JingerNoteData` ->
    /// `/storage/emulated/0/JingerNoteData`。纯字符串派生，无需任何授权。
    /// 非主存储（SD 卡等卷）返回 null，由上层退回 SAF 模式。
    private fun treeUriToPath(uri: Uri): String? {
        return try {
            val docId = DocumentsContract.getTreeDocumentId(uri)
            val idx = docId.indexOf(':')
            if (idx < 0) return null
            val volume = docId.substring(0, idx)
            val relative = docId.substring(idx + 1)
            val base = when (volume) {
                "primary" -> Environment.getExternalStorageDirectory().absolutePath
                else -> null
            }
            base?.let { basePath ->
                if (relative.isEmpty()) basePath else "$basePath/$relative"
            }
        } catch (e: Exception) {
            Log.w("JingerNote", "treeUriToPath 解析失败: ${e.message}")
            null
        }
    }

    private fun handleSaf(method: String, args: Any?): Any? {
        val map = args as? Map<*, *>
        val treeUriStr = map?.get("treeUri") as? String
        val rel = (map?.get("rel") as? String) ?: ""
        if (treeUriStr == null) throw IllegalArgumentException("treeUri 缺失")
        val treeUri = Uri.parse(treeUriStr)
        return when (method) {
            "safStat" -> safStat(treeUri, rel)
            "safList" -> safList(treeUri, rel)
            "safMkdir" -> safMkdir(treeUri, rel)
            "safWrite" -> {
                val mime = (map?.get("mime") as? String) ?: "application/octet-stream"
                val dataB64 = (map?.get("data") as? String) ?: ""
                val bytes = Base64.decode(dataB64, Base64.DEFAULT)
                safWrite(treeUri, rel, mime, bytes)
            }
            "safRead" -> {
                val bytes = safRead(treeUri, rel) ?: return null
                Base64.encodeToString(bytes, Base64.DEFAULT)
            }
            "safDelete" -> safDelete(treeUri, rel)
            "safExists" -> safStat(treeUri, rel) != null
            else -> null
        }
    }

    /// 在 parentDocId 目录下按 displayName 查找子项 docId。
    private fun childDocId(treeUri: Uri, parentDocId: String, name: String): String? {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
        )
        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val idIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            while (cursor.moveToNext()) {
                if (cursor.getString(nameIdx) == name) return cursor.getString(idIdx)
            }
        }
        return null
    }

    /// 逐层确保目录存在，返回最终目录的 docId（任意一级创建失败返回 null）。
    private fun mkdirs(treeUri: Uri, rel: String): String? {
        var docId = DocumentsContract.getTreeDocumentId(treeUri)
        val segs = rel.split("/").filter { it.isNotEmpty() }
        for (seg in segs) {
            val existing = childDocId(treeUri, docId, seg)
            docId = if (existing != null) {
                existing
            } else {
                val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                val created = DocumentsContract.createDocument(contentResolver, parentUri, MIME_DIR, seg)
                    ?: return null
                DocumentsContract.getDocumentId(created)
            }
        }
        return docId
    }

    /// 仅逐级查找目录 docId（不创建），任一中间目录缺失则返回 null。
    private fun mkdirsReadOnly(treeUri: Uri, rel: String): String? {
        var docId = DocumentsContract.getTreeDocumentId(treeUri)
        val segs = rel.split("/").filter { it.isNotEmpty() }
        for (seg in segs) {
            docId = childDocId(treeUri, docId, seg) ?: return null
        }
        return docId
    }

    private fun splitRel(rel: String): Pair<String, String> {
        val idx = rel.lastIndexOf('/')
        return if (idx < 0) "" to rel else rel.substring(0, idx) to rel.substring(idx + 1)
    }

    /// 逐级查找文件的 docId（不创建），不存在返回 null。
    private fun fileDocIdForRead(treeUri: Uri, rel: String): String? {
        val (parentRel, name) = splitRel(rel)
        if (name.isEmpty()) return null
        val parentDocId = mkdirsReadOnly(treeUri, parentRel) ?: return null
        return childDocId(treeUri, parentDocId, name)
    }

    private fun safStat(treeUri: Uri, rel: String): Map<String, Any>? {
        val docId = fileDocIdForRead(treeUri, rel) ?: return null
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        contentResolver.query(docUri, projection, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val mime = cursor.getString(0)
                val size = if (cursor.isNull(1)) 0L else cursor.getLong(1)
                val lastMod = if (cursor.isNull(2)) 0L else cursor.getLong(2)
                return mapOf(
                    "exists" to true,
                    "isDir" to (mime == MIME_DIR),
                    "size" to size,
                    "lastModified" to lastMod,
                )
            }
        }
        return null
    }

    private fun safList(treeUri: Uri, rel: String): List<Map<String, Any>> {
        val dirDocId = mkdirsReadOnly(treeUri, rel) ?: return emptyList()
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, dirDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val out = mutableListOf<Map<String, Any>>()
        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val nameIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_MIME_TYPE)
            val sizeIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_SIZE)
            val modIdx = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
            while (cursor.moveToNext()) {
                val mime = cursor.getString(mimeIdx)
                out.add(
                    mapOf(
                        "name" to (cursor.getString(nameIdx) ?: ""),
                        "isDir" to (mime == MIME_DIR),
                        "size" to (if (cursor.isNull(sizeIdx)) 0L else cursor.getLong(sizeIdx)),
                        "lastModified" to (if (cursor.isNull(modIdx)) 0L else cursor.getLong(modIdx)),
                    ),
                )
            }
        }
        return out
    }

    private fun safMkdir(treeUri: Uri, rel: String): Boolean = mkdirs(treeUri, rel) != null

    private fun safWrite(treeUri: Uri, rel: String, mime: String, bytes: ByteArray): Boolean {
        val (parentRel, name) = splitRel(rel)
        if (name.isEmpty()) return false
        val parentDocId = mkdirs(treeUri, parentRel) ?: return false
        val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentDocId)
        val existing = childDocId(treeUri, parentDocId, name)
        val targetUri = if (existing != null) {
            DocumentsContract.buildDocumentUriUsingTree(treeUri, existing)
        } else {
            DocumentsContract.createDocument(contentResolver, parentUri, mime, name)
                ?: return false
        }
        contentResolver.openOutputStream(targetUri, "w")?.use { os ->
            os.write(bytes)
            os.flush()
        } ?: return false
        return true
    }

    private fun safRead(treeUri: Uri, rel: String): ByteArray? {
        val docId = fileDocIdForRead(treeUri, rel) ?: return null
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
        contentResolver.openInputStream(docUri)?.use { `in` ->
            val buf = ByteArrayOutputStream()
            val chunk = ByteArray(8192)
            var n: Int
            while (`in`.read(chunk).also { n = it } >= 0) {
                buf.write(chunk, 0, n)
            }
            return buf.toByteArray()
        }
        return null
    }

    private fun safDelete(treeUri: Uri, rel: String): Boolean {
        val docId = fileDocIdForRead(treeUri, rel) ?: return false
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
        return try {
            DocumentsContract.deleteDocument(contentResolver, docUri)
        } catch (_: Exception) {
            false
        }
    }
}
