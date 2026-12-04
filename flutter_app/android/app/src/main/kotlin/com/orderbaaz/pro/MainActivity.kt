package com.orderbaaz.pro

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.text.TextUtils
import android.view.WindowManager
import android.view.accessibility.AccessibilityManager
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.orderbaaz.pro/dispatch"
    private val SESSION_INSTALL_ACTION = "com.orderbaaz.pro.SESSION_INSTALL_STATUS"
    private var installReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getDeviceId" -> {
                    val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    val cached = prefs.getString("flutter.persistent_device_id", "") ?: ""
                    if (cached.isNotEmpty()) {
                        result.success(cached)
                    } else {
                        val rawId = Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: "unknown_device"
                        prefs.edit().putString("flutter.persistent_device_id", rawId).apply()
                        result.success(rawId)
                    }
                }
                "setKeepScreenOn" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(true)
                }
                "startKeepAlive" -> {
                    try {
                        val intent = Intent(this, OrderKeepAliveService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "stopKeepAlive" -> {
                    stopService(Intent(this, OrderKeepAliveService::class.java))
                    result.success(true)
                }
                "startFloatingCapsule" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                        val intent = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName"))
                        startActivity(intent)
                        result.success(false)
                    } else {
                        startService(Intent(this, FloatingOverlayService::class.java))
                        result.success(true)
                    }
                }
                "refreshFloatingCapsule" -> {
                    try {
                        val canOverlay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) Settings.canDrawOverlays(this) else true
                        if (canOverlay) {
                            startService(Intent(this, FloatingOverlayService::class.java).apply {
                                action = FloatingOverlayService.ACTION_REFRESH_CAPSULE
                            })
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "openAccessibilitySettings" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(true)
                }
                "openAppInfoSettings" -> {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:$packageName")
                    ).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                }
                "openSecuritySettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        })
                    } catch (_: Exception) {
                        startActivity(Intent(Settings.ACTION_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        })
                    }
                    result.success(true)
                }
                "openNotificationListenerSettings" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    result.success(true)
                }
                "openBatterySettings" -> {
                    startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    result.success(true)
                }
                "stopFloatingCapsule" -> {
                    stopService(Intent(this, FloatingOverlayService::class.java))
                    result.success(true)
                }
                "isBatteryOptimizationIgnored" -> {
                    val ignored = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        pm.isIgnoringBatteryOptimizations(packageName)
                    } else true
                    result.success(ignored)
                }
                "isOverlayEnabled" -> {
                    val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) Settings.canDrawOverlays(this) else true
                    result.success(ok)
                }
                "isAccessibilityEnabled" -> {
                    result.success(checkAccessibilityEnabled())
                }
                "isNotificationListenerEnabled" -> {
                    result.success(checkNotificationListenerEnabled())
                }
                "launchApp" -> {
                    val pkg = call.argument<String>("package") ?: ""
                    val launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                    if (launchIntent != null) {
                        startActivity(launchIntent)
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                "showUpdateNotification" -> {
                    val title = call.argument<String>("title") ?: "OrderBaaz Update Available"
                    val body = call.argument<String>("body") ?: "Tap to update to the latest version."
                    postUpdateNotification(title, body)
                    result.success(true)
                }
                "installApkViaSession" -> {
                    val apkUrl = call.argument<String>("url") ?: ""
                    if (apkUrl.isEmpty()) {
                        result.error("INVALID_URL", "Missing APK download URL", null)
                    } else {
                        installViaPackageSession(apkUrl, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun installViaPackageSession(apkUrl: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success("needs_unknown_apps_permission")
            return
        }

        registerSessionReceiverIfNeeded()

        Thread {
            try {
                val apkFile = File(cacheDir, "orderbaaz-session-install.apk")
                val conn = (URL(apkUrl).openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = true
                    connectTimeout = 20000
                    readTimeout = 60000
                }
                conn.inputStream.use { input ->
                    FileOutputStream(apkFile).use { output ->
                        input.copyTo(output)
                    }
                }

                val installer = packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                val sessionId = installer.createSession(params)
                val session = installer.openSession(sessionId)

                FileInputStream(apkFile).use { fis ->
                    session.openWrite("orderbaaz_update", 0, apkFile.length()).use { out ->
                        fis.copyTo(out)
                        session.fsync(out)
                    }
                }

                val callbackIntent = Intent(SESSION_INSTALL_ACTION).apply {
                    setPackage(packageName)
                }
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pendingIntent = PendingIntent.getBroadcast(this, sessionId, callbackIntent, piFlags)
                session.commit(pendingIntent.intentSender)
                session.close()

                runOnUiThread { result.success("session_started") }
            } catch (e: Exception) {
                runOnUiThread { result.error("SESSION_INSTALL_FAILED", e.message ?: "Install error", null) }
            }
        }.start()
    }

    private fun registerSessionReceiverIfNeeded() {
        if (installReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val status = intent?.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE) ?: return
                if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                    val confirmIntent: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(Intent.EXTRA_INTENT)
                    }
                    confirmIntent?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    if (confirmIntent != null) {
                        try {
                            startActivity(confirmIntent)
                        } catch (_: Exception) {}
                    }
                }
            }
        }
        val filter = IntentFilter(SESSION_INSTALL_ACTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
        installReceiver = receiver
    }

    override fun onDestroy() {
        try {
            if (installReceiver != null) {
                unregisterReceiver(installReceiver)
                installReceiver = null
            }
        } catch (_: Exception) {}
        super.onDestroy()
    }

    private fun checkAccessibilityEnabled(): Boolean {
        if (OrderRaceBus.serviceInstance != null) return true
        try {
            val am = getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
            val enabledList = am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
            if (enabledList.any { it.resolveInfo?.serviceInfo?.packageName == packageName }) {
                return true
            }
        } catch (_: Exception) {}

        val expectedCn = ComponentName(this, OrderAutoAcceptService::class.java)
        val enabledServices = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(enabledServices)
        while (splitter.hasNext()) {
            val entry = splitter.next()
            val cn = ComponentName.unflattenFromString(entry)
            if (cn == expectedCn || entry.contains(expectedCn.flattenToString(), ignoreCase = true) || entry.contains(expectedCn.flattenToShortString(), ignoreCase = true)) {
                return true
            }
        }
        return false
    }

    private fun checkNotificationListenerEnabled(): Boolean {
        val expectedCn = ComponentName(this, OrderNotificationListener::class.java)
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(flat)
        while (splitter.hasNext()) {
            val entry = splitter.next()
            if (ComponentName.unflattenFromString(entry) == expectedCn || entry.contains("OrderNotificationListener", ignoreCase = true)) {
                return true
            }
        }
        return false
    }

    private fun postUpdateNotification(title: String, body: String) {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channelId = "orderbaaz_updates"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = NotificationChannel(channelId, "App Updates", NotificationManager.IMPORTANCE_HIGH)
                nm.createNotificationChannel(ch)
            }
            val openIntent = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                this,
                404,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val notif = NotificationCompat.Builder(this, channelId)
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle(title)
                .setContentText(body)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(pending)
                .build()
            nm.notify(404, notif)
        } catch (_: Exception) {}
    }
}
