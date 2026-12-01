package com.orderbaaz.pro

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.location.Location
import android.location.LocationManager
import android.location.provider.ProviderProperties
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.TextUtils
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.orderbaaz.pro/dispatch"
    private val handler = Handler(Looper.getMainLooper())
    private var isPinning = false
    private var targetLat = 0.0
    private var targetLng = 0.0
    private var tickCount = 0

    private val gpsLoop = object : Runnable {
        override fun run() {
            if (!isPinning) return
            pushRealisticStoreLocation(targetLat, targetLng, tickCount++)
            handler.postDelayed(this, 800L)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getDeviceId" -> {
                    val id = Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: "unknown_device"
                    result.success(id)
                }
                "startPriorityPin" -> {
                    targetLat = call.argument<Double>("lat") ?: 0.0
                    targetLng = call.argument<Double>("lng") ?: 0.0
                    val ok = enableTestProvider()
                    if (ok) {
                        isPinning = true
                        handler.removeCallbacks(gpsLoop)
                        handler.post(gpsLoop)
                        result.success(true)
                    } else {
                        result.error("MOCK_DISABLED", "Enable OrderBaaz Pro in Developer Options -> Select mock location app", null)
                    }
                }
                "stopPriorityPin" -> {
                    isPinning = false
                    handler.removeCallbacks(gpsLoop)
                    disableTestProvider()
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
                "openDeveloperSettings" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
                    result.success(true)
                }
                "openAccessibilitySettings" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(true)
                }
                "openNotificationListenerSettings" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    result.success(true)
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
                "getUpdateDir" -> {
                    result.success(cacheDir.absolutePath)
                }
                "showUpdateNotification" -> {
                    val title = call.argument<String>("title") ?: "OrderBaaz Update Available"
                    val body = call.argument<String>("body") ?: "Tap to update to the latest version."
                    postUpdateNotification(title, body)
                    result.success(true)
                }
                "installApk" -> {
                    val path = call.argument<String>("path") ?: ""
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                        val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                        startActivity(intent)
                        result.success("PERMISSION_REQUIRED")
                    } else {
                        val file = File(path)
                        if (!file.exists()) {
                            result.error("NO_FILE", "APK file not found", null)
                        } else {
                            val apkUri = FileProvider.getUriForFile(this, "${packageName}.fileprovider", file)
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(installIntent)
                            result.success("INSTALLING")
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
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

    private fun checkAccessibilityEnabled(): Boolean {
        val expected = "${packageName}/${OrderAutoAcceptService::class.java.canonicalName}"
        val enabledServices = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(enabledServices)
        while (splitter.hasNext()) {
            if (splitter.next().equals(expected, ignoreCase = true)) return true
        }
        return false
    }

    private fun checkNotificationListenerEnabled(): Boolean {
        val cn = ComponentName(this, OrderNotificationListener::class.java).flattenToString()
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        return flat.contains(cn)
    }

    private fun enableTestProvider(): Boolean {
        return try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            try { lm.removeTestProvider(LocationManager.GPS_PROVIDER) } catch (_: Exception) {}
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                lm.addTestProvider(
                    LocationManager.GPS_PROVIDER, false, false, false, false,
                    true, true, true,
                    ProviderProperties.POWER_USAGE_LOW,
                    ProviderProperties.ACCURACY_FINE
                )
            } else {
                @Suppress("DEPRECATION")
                lm.addTestProvider(
                    LocationManager.GPS_PROVIDER, false, false, false, false,
                    true, true, true, 1, 1
                )
            }
            lm.setTestProviderEnabled(LocationManager.GPS_PROVIDER, true)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun pushRealisticStoreLocation(baseLat: Double, baseLng: Double, step: Int) {
        try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            val angle = (step * 0.65)
            val radiusMeters = 1.8 + Random.nextDouble(0.0, 1.8)
            val dLat = (radiusMeters / 111320.0) * cos(angle)
            val dLng = (radiusMeters / (111320.0 * cos(Math.toRadians(baseLat)))) * sin(angle)

            val loc = Location(LocationManager.GPS_PROVIDER).apply {
                latitude = baseLat + dLat
                longitude = baseLng + dLng
                altitude = 290.0 + Random.nextDouble(-0.4, 0.4)
                accuracy = 2.8f + Random.nextFloat() * 1.2f
                speed = 0.6f + Random.nextFloat() * 0.8f
                bearing = ((step * 28) % 360).toFloat()
                time = System.currentTimeMillis()
                elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
            }
            lm.setTestProviderLocation(LocationManager.GPS_PROVIDER, loc)
        } catch (_: Exception) {}
    }

    private fun disableTestProvider() {
        try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            lm.setTestProviderEnabled(LocationManager.GPS_PROVIDER, false)
            lm.removeTestProvider(LocationManager.GPS_PROVIDER)
        } catch (_: Exception) {}
    }
}
