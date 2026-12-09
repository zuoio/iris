package com.example.iris_mobile

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private data class Request(val source: File, val name: String, val mime: String, val result: MethodChannel.Result)
    private val io = Executors.newSingleThreadExecutor()
    private var generationChannel: MethodChannel? = null
    private var channel: MethodChannel? = null
    private var pending: Request? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        generationChannel = GenerationService.connect(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "iris/media").also {
            it.setMethodCallHandler(::handle)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        generationChannel?.setMethodCallHandler(null)
        GenerationService.stop(applicationContext)
        channel?.setMethodCallHandler(null)
        pending?.result?.error("interrupted", "操作已中断，请重试。", null)
        pending = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        io.shutdown()
        super.onDestroy()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method !in setOf("saveToGallery", "exportFile")) return result.notImplemented()
        if (pending != null) return result.error("busy", "请先完成当前保存操作。", null)
        val args = call.arguments as? Map<*, *>
        val path = args?.get("path") as? String
        val name = args?.get("name") as? String
        val mime = args?.get("mime") as? String
        if (path == null || !File(path).isAbsolute || name.isNullOrBlank() || name == "." || name == ".." ||
            name.toByteArray().size > 255 || name.any { it == '/' || it == '\\' || it.isISOControl() } ||
            mime == null || !MIME.matches(mime) || (call.method == "saveToGallery" && !mime.startsWith("image/"))) {
            return result.error("invalid_arguments", "文件参数无效。", null)
        }
        try {
            val file = File(path).canonicalFile
            val roots = listOf(filesDir, File(dataDir, "app_flutter"), cacheDir)
            if (roots.none { file.path.startsWith(it.canonicalPath + File.separator) } || !file.isFile || !file.canRead()) {
                return result.error("source_unavailable", "找不到可读取的原文件。", null)
            }
            val request = Request(file, name, mime, result)
            pending = request
            if (call.method == "exportFile") {
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(mime).putExtra(Intent.EXTRA_TITLE, name)
                startActivityForResult(intent, EXPORT_DOCUMENT)
            } else if (Build.VERSION.SDK_INT < 29 && checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), WRITE_PERMISSION)
            } else copy(request, null)
        } catch (_: Exception) {
            pending = null
            result.error("unavailable", "无法打开系统保存服务，请重试。", null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode != WRITE_PERMISSION) return super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val request = pending ?: return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) copy(request, null)
        else finishRequest(request, "permission_denied", "没有相册写入权限，可改用导出文件。")
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != EXPORT_DOCUMENT) return super.onActivityResult(requestCode, resultCode, data)
        val request = pending ?: return
        val uri = data?.data
        when {
            resultCode == Activity.RESULT_CANCELED -> { pending = null; request.result.success(false) }
            resultCode == Activity.RESULT_OK && uri?.scheme == "content" -> copy(request, uri)
            else -> finishRequest(request, "export_failed", "未能获取保存位置，请重试。")
        }
    }

    private fun copy(request: Request, document: Uri?) {
        io.execute {
            try {
                if (document == null) saveImage(request) else write(request, document)
                runOnUiThread { finishRequest(request) }
            } catch (_: SecurityException) {
                runOnUiThread { finishRequest(request, "permission_denied", "没有写入权限，请更换位置或检查系统设置。") }
            } catch (_: Exception) {
                runOnUiThread { finishRequest(request, "write_failed", "无法保存原文件，请检查空间、格式或更换位置。") }
            }
        }
    }

    private fun finishRequest(request: Request, code: String? = null, message: String? = null) {
        if (pending !== request) return
        pending = null
        if (code == null) request.result.success(true) else request.result.error(code, message, null)
    }

    private fun write(request: Request, uri: Uri) {
        request.source.inputStream().use { input ->
            val output = contentResolver.openOutputStream(uri, "wt") ?: throw IOException()
            output.use { input.copyTo(it) }
        }
    }

    @Suppress("DEPRECATION")
    private fun saveImage(request: Request) {
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, request.name)
            put(MediaStore.Images.Media.MIME_TYPE, request.mime)
        }
        var legacyFile: File? = null
        var row: Uri? = null
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                values.put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Iris")
                values.put(MediaStore.Images.Media.IS_PENDING, 1)
            } else {
                val folder = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "Iris")
                if (!folder.mkdirs() && !folder.isDirectory) throw IOException()
                // Reserve a fresh path; an existing user photo must never be overwritten.
                var target = File(folder, request.name)
                if (!target.createNewFile()) {
                    target = File(folder, "${UUID.randomUUID()}.${target.extension.take(12)}")
                    if (!target.createNewFile()) throw IOException()
                }
                legacyFile = target
                values.put(MediaStore.Images.Media.DATA, target.absolutePath)
            }
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: throw IOException()
            row = uri
            write(request, uri)
            if (Build.VERSION.SDK_INT >= 29) {
                val publish = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
                if (contentResolver.update(uri, publish, null, null) != 1) throw IOException()
            }
        } catch (error: Exception) {
            row?.let { runCatching { contentResolver.delete(it, null, null) } }
            legacyFile?.delete()
            throw error
        }
    }

    private companion object {
        const val EXPORT_DOCUMENT = 0x4951
        const val WRITE_PERMISSION = 0x4952
        val MIME = Regex("[a-zA-Z0-9.+_-]+/[a-zA-Z0-9.+_-]+")
    }
}
