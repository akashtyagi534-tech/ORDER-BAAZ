package com.orderbaaz.pro

import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class OrderNotificationListener : NotificationListenerService() {

    private val deliveryPackages = setOf(
        "com.grofers.partner",              // Blinkit
        "com.application.zomato.partner",   // Zomato
        "in.swiggy.deliveryapp",            // Swiggy & Instamart
        "com.zeptorider.app",               // Zepto
        "com.bigbasket.delivery"            // BigBasket
    )

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val pkg = sbn?.packageName ?: return
        if (!deliveryPackages.contains(pkg)) return

        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val autoPickEnabled = prefs.getBoolean("flutter.auto_pick_enabled", true)
        val tripPaused = prefs.getBoolean("flutter.trip_paused", false)
        if (!autoPickEnabled || tripPaused) return

        val extras = sbn.notification?.extras
        val title = extras?.getCharSequence("android.title")?.toString()?.lowercase() ?: ""
        val text = extras?.getCharSequence("android.text")?.toString()?.lowercase() ?: ""
        val combined = "$title $text"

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
                wl.acquire(3000L)

                val bringForeground = prefs.getBoolean("flutter.auto_bring_foreground", true)
                if (bringForeground) {
                    val launch = packageManager.getLaunchIntentForPackage(pkg)?.apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    }
                    if (launch != null) {
                        startActivity(launch)
                    }
                }

                // Trigger zero-latency 15ms burst scan in AccessibilityService
                OrderRaceBus.triggerBurstScan(pkg)
            } catch (_: Exception) {}
        }
    }
}
