package dev.daymark.daymark

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingAction: String? = null
    private var pendingImport: Uri? = null
    private var readingImport = false

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingAction = surfaceAction(intent)
        pendingImport = studyUri(intent)
        super.onCreate(savedInstanceState)
        getSystemService(ShortcutManager::class.java)?.let { manager ->
            if (!manager.isRateLimitingActive) {
                val shortcut = ShortcutInfo.Builder(this, "daymark_focus")
                    .setShortLabel(getString(R.string.widget_focus))
                    .setIcon(Icon.createWithResource(this, R.drawable.ic_daymark))
                    .setIntent(Intent(this, MainActivity::class.java).setAction(OPEN_FOCUS))
                    .build()
                manager.addDynamicShortcuts(listOf(shortcut))
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        studyUri(intent)?.let {
            pendingImport = it
            channel?.invokeMethod("studyImportReady", null)
            return
        }
        val action = surfaceAction(intent) ?: return
        pendingAction = action
        channel?.invokeMethod("action", action, object : MethodChannel.Result {
            override fun success(result: Any?) { if (pendingAction == action) pendingAction = null }
            override fun error(code: String, message: String?, details: Any?) {}
            override fun notImplemented() {}
        })
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, DaymarkSurface.CHANNEL)
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "androidColors" -> result.success(
                    if (Build.VERSION.SDK_INT >= 31) mapOf(
                        "light" to getColor(android.R.color.system_accent1_600),
                        "dark" to getColor(android.R.color.system_accent1_300)
                    ) else emptyMap<String, Int>()
                )
                "updateSurface" -> {
                    val state = call.arguments as? Map<*, *>
                    if (state != null) DaymarkSurface.update(this, state)
                    result.success(null)
                }
                "clearSurface" -> {
                    pendingAction = null
                    pendingImport = null
                    DaymarkSurface.clear(this)
                    result.success(null)
                }
                "consumeAction" -> {
                    result.success(pendingAction)
                    pendingAction = null
                }
                "consumeStudyImport" -> {
                    val uri = pendingImport.takeUnless { readingImport }
                    if (uri != null) pendingImport = null
                    if (uri == null) result.success(null)
                    else {
                        readingImport = true
                        Thread {
                        val bytes = try {
                            contentResolver.openInputStream(uri)?.use { stream ->
                                val output = ByteArrayOutputStream()
                                val buffer = ByteArray(8192)
                                while (true) {
                                    val count = stream.read(buffer)
                                    if (count < 0) break
                                    if (output.size() + count > 1572864) throw IllegalArgumentException("File too large")
                                    output.write(buffer, 0, count)
                                }
                                output.toByteArray()
                            }
                        } catch (_: Exception) {
                            null
                        }
                            runOnUiThread {
                                readingImport = false
                                result.success(bytes)
                                if (pendingImport != null) channel?.invokeMethod("studyImportReady", null)
                            }
                        }.start()
                    }
                }
                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 179)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun surfaceAction(intent: Intent): String? = when (intent.action) {
        OPEN_FOCUS -> "openFocus"
        else -> DaymarkSurface.verifiedAction(this, intent)
    }

    private fun studyUri(intent: Intent): Uri? {
        if (intent.action != Intent.ACTION_SEND ||
            intent.type !in setOf("application/json", "text/csv", "text/tab-separated-values")) return null
        val uri = if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        }
        return uri?.takeIf { it.scheme == "content" }
    }

    companion object {
        const val OPEN_FOCUS = "dev.daymark.daymark.OPEN_FOCUS"
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(engine)
    }
}
