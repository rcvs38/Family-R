package com.familyr.family_r

import android.content.ContentValues
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Debug
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterFragmentActivity() {
    private val storageChannel = "com.familyr.family_r/storage"
    private val securityChannel = "com.familyr.family_r/security"
    private val systemChannel = "com.familyr.family_r/system"
    private var systemMethodChannel: MethodChannel? = null
    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingSos = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleSosIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleSosIntent(intent)
    }

    private fun handleSosIntent(intent: Intent?) {
        if (intent == null) return
        val isSos = intent.action == FamilyRSosWidget.ACTION_SOS ||
            intent.getBooleanExtra(FamilyRSosWidget.EXTRA_SOS_TRIGGER, false)
        if (!isSos) return
        pendingSos = true
        intent.removeExtra(FamilyRSosWidget.EXTRA_SOS_TRIGGER)
        intent.action = null
        systemMethodChannel?.invokeMethod("sosTriggered", null)
    }

    private val openTextFileLauncher = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        val result = pendingFileResult
        pendingFileResult = null
        if (result == null) return@registerForActivityResult
        if (uri == null) {
            result.success(null)
            return@registerForActivityResult
        }
        try {
            val text = contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }
            result.success(text)
        } catch (e: Exception) {
            result.error("READ_FAILED", e.message, null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "saveToDownloads") {
                    val fileName = call.argument<String>("fileName")
                    val bytes = call.argument<ByteArray>("bytes")
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    if (fileName.isNullOrBlank() || bytes == null) {
                        result.error("INVALID_ARGS", "fileName and bytes are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        result.success(saveToDownloads(fileName, bytes, mimeType))
                    } catch (e: Exception) {
                        result.error("SAVE_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "getDebugStatus") {
                    val debuggerConnected =
                        Debug.isDebuggerConnected() || Debug.waitingForDebugger()
                    val debuggable =
                        (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
                    result.success(
                        mapOf(
                            "debuggerConnected" to debuggerConnected,
                            "debuggable" to debuggable
                        )
                    )
                } else {
                    result.notImplemented()
                }
            }

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemChannel)
        systemMethodChannel = channel
        channel
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeSosIntent" -> {
                        val trigger = pendingSos
                        pendingSos = false
                        result.success(trigger)
                    }
                    "openAppSettings" -> {
                        try {
                            val intent = Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            )
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_SETTINGS_FAILED", e.message, null)
                        }
                    }
                    "pickTextFile" -> {
                        if (pendingFileResult != null) {
                            result.error("BUSY", "A file picker is already open", null)
                        } else {
                            pendingFileResult = result
                            try {
                                openTextFileLauncher.launch(arrayOf("application/json", "text/plain", "*/*"))
                            } catch (e: Exception) {
                                pendingFileResult = null
                                result.error("PICK_FAILED", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun saveToDownloads(fileName: String, bytes: ByteArray, mimeType: String): String {
        val relative = "Download/$EvidenceConstants.FOLDER"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IOException("MediaStore insert failed")
            resolver.openOutputStream(uri)?.use { output ->
                output.write(bytes)
                output.flush()
            } ?: throw IOException("MediaStore output stream failed")
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "/storage/emulated/0/$relative/$fileName"
        } else {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                EvidenceConstants.FOLDER
            )
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, fileName)
            file.writeBytes(bytes)
            return file.absolutePath
        }
    }

    private object EvidenceConstants {
        const val FOLDER = "Family-R"
    }
}
