package com.orderbaaz.pro

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class OrderNotificationListener : NotificationListenerService() {

    private val deliveryPackages = mapOf(
        "com.grofers.partner" to "Blinkit",
        "com.application.zomato.partner" to "Zomato",
        "in.swiggy.deliveryapp" to "Swiggy",
        "com.zeptorider.app" to "Zepto",
        "com.bigbasket.delivery" to "BigBasket"
    )

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val pkg = sbn?.packageName ?: return
        val platformName = deliveryPackages[pkg] ?: return

        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val autoPickEnabled = prefs.getBoolean("flutter.auto_pick_enabled", true)
        val tripPaused = prefs.getBoolean("flutter.trip_paused", false)
        if (!autoPickEnabled || tripPaused) return

        val extras = sbn.notification?.extras
        val rawTitle = extras?.getCharSequence("android.title")?.toString() ?: ""
        val rawText = extras?.getCharSequence("android.text")?.toString() ?: ""
        val combined = "${rawTitle.lowercase()} ${rawText.lowercase()}"

        if (combined.contains("new order") ||
            combined.contains("order") ||
            combined.contains("delivery") ||
            combined.contains("₹") ||
            combined.contains("accept") ||
            combined.contains("gig")
        ) {
            try {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                @Suppress("DEPRECATION")
                val wl = pm.newWakeLock(
                    PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
                    "OrderBaaz:OrderWakeJump"
                )
                wl.acquire(3500L)

                // Notification-Only + Floating HUD Fallback Mode (works even without Accessibility)
                val canOverlay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) Settings.canDrawOverlays(this) else true
                if (canOverlay) {
                    val alertIntent = Intent(this, FloatingOverlayService::class.java).apply {
                        action = FloatingOverlayService.ACTION_SHOW_ORDER_ALERT
                        putExtra("platform", platformName)
                        putExtra("summary", "$rawTitle $rawText".trim().ifEmpty { "Incoming order ready!" })
                        putExtra("targetPackage", pkg)
                    }
                    startService(alertIntent)
                }

                val bringForeground = prefs.getBoolean("flutter.auto_bring_foreground", true)
                if (bringForeground) {
                    val launch = packageManager.getLaunchIntentForPackage(pkg)?.apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    }
                    if (launch != null) {
                        startActivity(launch)
                    }
                }

                // Trigger zero-latency 15ms burst scan if AccessibilityService is active
                OrderRaceBus.triggerBurstScan(pkg)
            } catch (_: Exception) {}
        }
    }
}
