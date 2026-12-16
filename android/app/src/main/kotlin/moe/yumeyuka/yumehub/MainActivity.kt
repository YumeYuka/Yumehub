package moe.yumeyuka.yumehub

import android.content.ContentValues
import android.content.Intent
import android.content.pm.ActivityInfo
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var systemProxy: SystemProxy? = null
    private var picker: MethodChannel.Result? = null
    private val files = Executors.newSingleThreadExecutor()
    private val preferences by lazy { getSharedPreferences("downloads", MODE_PRIVATE) }
    private val folder get() = preferences.getString("tree", null)?.let(Uri::parse)
    private val folderName get() = folder?.let { DocumentsContract.getTreeDocumentId(it).substringAfter(':') } ?: "Download/Yumehub"

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        systemProxy = SystemProxy(applicationContext, engine.dartExecutor.binaryMessenger)
        MethodChannel(engine.dartExecutor.binaryMessenger, "yumehub/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "directory" -> result.success(folderName)
                "resetDirectory" -> { setFolder(null); result.success(folderName) }
                "chooseDirectory" -> {
                    if (picker != null) result.error("busy", null, null)
                    else {
                        picker = result
                        try {
                            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), 786)
                        } catch (error: Exception) {
                            picker = null
                            result.error("picker", error.message, null)
                        }
                    }
                }
                "linkSettings" -> {
                    val data = Uri.fromParts("package", packageName, null)
                    val settings = if (Build.VERSION.SDK_INT >= 31) Settings.ACTION_APP_OPEN_BY_DEFAULT_SETTINGS else Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                    runCatching { startActivity(Intent(settings, data)) }
                        .onSuccess { result.success(null) }.onFailure { result.error("settings", null, null) }
                }
                "hdr" -> {
                    if (Build.VERSION.SDK_INT >= 26) {
                        window.colorMode = if (call.arguments == true) ActivityInfo.COLOR_MODE_HDR else ActivityInfo.COLOR_MODE_DEFAULT
                    }
                    result.success(null)
                }
                "save" -> {
                    val file = File(call.argument<String>("file") ?: "")
                    val name = call.argument<String>("name") ?: ""
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    files.execute {
                        runCatching { save(file, name, mime) }
                            .onSuccess { path -> runOnUiThread { result.success(path) } }
                            .onFailure { runOnUiThread { result.error("save", null, null) } }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        systemProxy?.close()
        systemProxy = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        files.shutdown()
        super.onDestroy()
    }

    private fun setFolder(tree: Uri?) {
        val previous = folder
        if (previous == tree) return
        val write = Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        if (tree != null) contentResolver.takePersistableUriPermission(tree, write)
        preferences.edit().putString("tree", tree?.toString()).apply()
        if (previous != null) runCatching { contentResolver.releasePersistableUriPermission(previous, write) }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 786) return super.onActivityResult(requestCode, resultCode, data)
        val result = picker ?: return
        picker = null
        try {
            if (resultCode == RESULT_OK && data?.data != null) setFolder(data.data)
            result.success(folderName)
        } catch (error: Exception) {
            result.error("directory", error.message, null)
        }
    }

    private fun save(file: File, name: String, mime: String): String {
        require(file.canonicalFile.startsWith(cacheDir.canonicalFile) && file.isFile)
        require(name.isNotBlank() && File(name).name == name && name != "." && name != "..")
        val tree = folder
        val target = if (tree != null) {
            val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
            DocumentsContract.createDocument(contentResolver, parent, mime, name)
        } else if (Build.VERSION.SDK_INT >= 29) {
            contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/Yumehub")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            })
        } else null
        requireNotNull(target)
        try {
            requireNotNull(contentResolver.openOutputStream(target)).use { output -> file.inputStream().use { it.copyTo(output) } }
            if (tree == null && Build.VERSION.SDK_INT >= 29) {
                contentResolver.update(target, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            }
        } catch (error: Exception) {
            if (tree == null) contentResolver.delete(target, null, null) else DocumentsContract.deleteDocument(contentResolver, target)
            throw error
        }
        return "$folderName/$name"
    }
}
