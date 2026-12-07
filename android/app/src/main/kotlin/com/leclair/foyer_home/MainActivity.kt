package com.leclair.foyer_home

import android.annotation.TargetApi
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.app.PendingIntent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import com.google.zxing.client.android.Intents
import com.journeyapps.barcodescanner.ScanIntentResult
import com.journeyapps.barcodescanner.ScanOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

/**
 * Foyer Home's Android side: keeps the screen on, and answers the "foyer_home" channel
 * (settings, battery level, screen brightness, version, home-app settings, installing updates,
 * scanning the access token's QR code).
 */
class MainActivity : FlutterActivity() {
    private var scanResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        CrashCatcher.install(File(filesDir, "last-crash.txt"))
        super.onCreate(savedInstanceState)
        // a wall panel never sleeps; Foyer Home dims itself at night instead
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "foyer_home").setMethodCallHandler { call, result ->
            when (call.method) {
                "load" -> result.success(prefs().getString("json", null))
                "save" -> {
                    prefs().edit().putString("json", call.argument<String>("json")).apply()
                    result.success(true)
                }
                "battery" -> {
                    val i = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                    val level = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
                    val scale = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
                    val status = i?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
                    val pct = if (level >= 0 && scale > 0) level * 100 / scale else -1
                    val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                        status == BatteryManager.BATTERY_STATUS_FULL
                    result.success(mapOf("level" to pct, "charging" to charging))
                }
                "brightness" -> {
                    val v = (call.argument<Double>("value") ?: -1.0).toFloat()
                    val lp = window.attributes
                    lp.screenBrightness =
                        if (v < 0f) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else v.coerceIn(0.01f, 1f)
                    window.attributes = lp
                    result.success(true)
                }
                "version" -> {
                    val name = try {
                        packageManager.getPackageInfo(packageName, 0).versionName ?: ""
                    } catch (e: Exception) {
                        ""
                    }
                    result.success(name)
                }
                "homeSettings" -> {
                    val ok = try {
                        startActivity(Intent(Settings.ACTION_HOME_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        true
                    } catch (e: Exception) {
                        try {
                            startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (e2: Exception) {
                        }
                        false
                    }
                    result.success(ok)
                }
                "deviceInfo" -> result.success(
                    mapOf(
                        "manufacturer" to Build.MANUFACTURER,
                        "model" to Build.MODEL,
                        "release" to Build.VERSION.RELEASE,
                        "sdk" to Build.VERSION.SDK_INT,
                    )
                )
                "share" -> {
                    try {
                        val send = Intent(Intent.ACTION_SEND)
                            .setType("text/plain")
                            .putExtra(Intent.EXTRA_SUBJECT, call.argument<String>("subject") ?: "Foyer Home")
                            .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text") ?: "")
                        startActivity(Intent.createChooser(send, "Send the report").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "cameras" -> result.success(mapOf("front" to (cameraId(true) >= 0), "back" to (cameraId(false) >= 0)))
                "scanQr" -> scanQr(call.argument<Boolean>("front") == true, result)
                "updatePath" -> result.success(File(filesDir, "update.apk").absolutePath)
                "exits" -> result.success(exits())
                "isHome" -> result.success(isHome())
                "installApk" -> result.success(installApk(call.argument<String>("path") ?: ""))
                else -> result.notImplemented()
            }
        }
    }

    private fun prefs() = getSharedPreferences("foyer_home", Context.MODE_PRIVATE)

    /** Whether Foyer Home is the tablet's home screen (so Android reopens it after it stops). */
    private fun isHome(): Boolean = try {
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        packageManager.resolveActivity(home, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.packageName == packageName
    } catch (e: Exception) {
        false
    }

    /**
     * Why Foyer Home's earlier runs ended, newest first, as Android recorded it (Android 11 and
     * later): when, the reason code, Android's description, memory in use, and for a freeze or a
     * native crash, where it was.
     */
    @TargetApi(Build.VERSION_CODES.R)
    private fun exits(): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        return try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            am.getHistoricalProcessExitReasons(packageName, 0, 12).map { x ->
                mapOf(
                    "time" to x.timestamp,
                    "reason" to x.reason,
                    "status" to x.status,
                    "description" to (x.description ?: ""),
                    "pss" to x.pss,
                    "trace" to trace(x),
                )
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    @TargetApi(Build.VERSION_CODES.R)
    private fun trace(x: ApplicationExitInfo): String? {
        val anr = x.reason == ApplicationExitInfo.REASON_ANR
        if (!anr && x.reason != ApplicationExitInfo.REASON_CRASH_NATIVE) return null
        return try {
            val bytes = x.traceInputStream?.use { s ->
                val buf = ByteArray(1 shl 20)
                var n = 0
                while (n < buf.size) {
                    val r = s.read(buf, n, buf.size - n)
                    if (r < 0) break
                    n += r
                }
                buf.copyOf(n)
            } ?: return null
            if (anr) {
                // the main thread's stack: where it was stuck
                val lines = String(bytes).lines()
                val start = lines.indexOfFirst { it.startsWith("\"main\"") }
                if (start < 0) null else lines.drop(start).takeWhile { it.isNotBlank() }.take(40).joinToString("\n")
            } else {
                // a tombstone (binary on newer Android): its readable bits that name the crash
                Regex("[\\x20-\\x7e]{6,}").findAll(String(bytes, Charsets.ISO_8859_1)).map { it.value }
                    .filter { v -> listOf(".so", "Abort", "abort", "SIG", "signal", "Cause", "fault").any { v.contains(it) } }
                    .distinct().take(30).joinToString("\n")
            }
        } catch (e: Exception) {
            null
        }
    }
    /** The camera facing the room (front) or the wall (back), or -1 if there isn't one. */
    @Suppress("DEPRECATION")
    private fun cameraId(front: Boolean): Int {
        val want = if (front) android.hardware.Camera.CameraInfo.CAMERA_FACING_FRONT
        else android.hardware.Camera.CameraInfo.CAMERA_FACING_BACK
        return try {
            val info = android.hardware.Camera.CameraInfo()
            (0 until android.hardware.Camera.getNumberOfCameras()).firstOrNull {
                android.hardware.Camera.getCameraInfo(it, info)
                info.facing == want
            } ?: -1
        } catch (e: Exception) {
            -1
        }
    }

    /**
     * Scans a QR code (the access token Home Assistant shows) with ZXing's scanner, which asks
     * for the camera itself the first time. Answers the text, null if cancelled, or an error.
     */
    private fun scanQr(front: Boolean, result: MethodChannel.Result) {
        if (scanResult != null) {
            result.error("busy", "Already scanning", null)
            return
        }
        val id = cameraId(front)
        val options = ScanOptions()
        options.setDesiredBarcodeFormats(ScanOptions.QR_CODE)
        options.setPrompt(
            if (front) "Hold Home Assistant's QR code up to the camera above the screen"
            else "Point the tablet at Home Assistant's QR code"
        )
        options.setBeepEnabled(false)
        options.setOrientationLocked(false)
        if (id >= 0) options.setCameraId(id)
        scanResult = result
        try {
            startActivityForResult(options.createScanIntent(this), SCAN_REQUEST)
        } catch (e: Exception) {
            scanResult = null
            result.error("noScanner", e.message, null)
        }
    }

    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == SCAN_REQUEST) {
            val r = scanResult
            scanResult = null
            if (data?.hasExtra(Intents.Scan.MISSING_CAMERA_PERMISSION) == true) {
                r?.error("noPermission", "No camera permission", null)
            } else {
                r?.success(ScanIntentResult.parseActivityResult(resultCode, data).contents)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    companion object {
        private const val SCAN_REQUEST = 4711
    }

    /**
     * Hands a downloaded update to Android's session installer (as Foyer TV does). The first
     * time, Android wants "Install unknown apps" allowed for Foyer Home: that screen opens and
     * this returns "needsPermission"; after that, Android asks "Update Foyer Home?" once per update.
     */
    private fun installApk(path: String): String {
        val f = File(path)
        if (!f.exists() || f.length() == 0L) return "error"
        if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
            try {
                startActivity(
                    Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (e: Exception) {
            }
            return "needsPermission"
        }
        return try {
            val pi = packageManager.packageInstaller
            val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
            params.setAppPackageName(packageName)
            if (Build.VERSION.SDK_INT >= 31) {
                params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
            val id = pi.createSession(params)
            pi.openSession(id).use { s ->
                s.openWrite("foyer-home.apk", 0, f.length()).use { out ->
                    f.inputStream().use { it.copyTo(out) }
                    s.fsync(out)
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                val done = PendingIntent.getBroadcast(this, id, Intent(this, InstallReceiver::class.java), flags)
                s.commit(done.intentSender)
            }
            "started"
        } catch (e: Exception) {
            "error"
        }
    }
}

/**
 * Notes a crash on the Android side (when, the thread and the stack) in last-crash.txt for the
 * next start to report, then lets Android handle it as usual.
 */
class CrashCatcher(private val file: File, private val previous: Thread.UncaughtExceptionHandler?) :
    Thread.UncaughtExceptionHandler {
    override fun uncaughtException(t: Thread, e: Throwable) {
        try {
            val sw = StringWriter()
            e.printStackTrace(PrintWriter(sw))
            file.writeText("${System.currentTimeMillis()}\n${t.name}\n$sw")
        } catch (_: Throwable) {
        }
        previous?.uncaughtException(t, e)
    }

    companion object {
        fun install(file: File) {
            val current = Thread.getDefaultUncaughtExceptionHandler()
            if (current is CrashCatcher) return
            Thread.setDefaultUncaughtExceptionHandler(CrashCatcher(file, current))
        }
    }
}
