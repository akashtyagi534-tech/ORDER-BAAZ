package com.orderbaaz.pro

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class OrderNotificationListener : NotificationListenerService() {

    private val packageMeta = mapOf(
        "com.olacabs.oladriver" to Pair("Ola", "ola"),
        "com.ola.partner" to Pair("Ola", "ola"),
        "com.ubercab.driver" to Pair("Uber", "uber"),
        "com.rapido.rider" to Pair("Rapido", "rapido"),
        "com.rapido.captain" to Pair("Rapido", "rapido"),
        "com.grofers.partner" to Pair("Blinkit", "blinkit"),
        "com.zeptorider.app" to Pair("Zepto", "zepto"),
        "in.shadowfax.gandalf" to Pair("Shadowfax", "shadowfax"),
        "com.shadowfax.partner" to Pair("Shadowfax", "shadowfax"),
        "com.application.zomato.partner" to Pair("Zomato", "zomato"),
        "in.swiggy.deliveryapp" to Pair("Swiggy", "swiggy"),
        "com.theporter.android.driverapp" to Pair("Porter", "porter"),
        "com.bigbasket.delivery" to Pair("BigBasket", "bigbasket")
    )

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val pkg = sbn?.packageName ?: return
        val meta = packageMeta[pkg] ?: return
        val platformName = meta.first
        val appKey = meta.second

        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val autoPickEnabled = prefs.getBoolean("flutter.auto_pick_enabled", true)
        val clashPaused = prefs.getBoolean("flutter.clash_guard_paused", false)
        val tripPaused = prefs.getBoolean("flutter.trip_paused", false)
        if (!autoPickEnabled || clashPaused || tripPaused) return

        val olaTurbo = prefs.getBoolean("flutter.ola_turbo_mode", false)
        if (olaTurbo && appKey != "ola") return

        val appEnabled = if (appKey == "swiggy") {
            prefs.getBoolean("flutter.toggle_swiggy", true) || prefs.getBoolean("flutter.toggle_instamart", true)
        } else {
            prefs.getBoolean("flutter.toggle_$appKey", true)
        }
        if (!appEnabled) return

        val extras = sbn.notification?.extras
        val rawTitle = extras?.getCharSequence("android.title")?.toString() ?: ""
        val rawText = extras?.getCharSequence("android.text")?.toString() ?: ""
        val combined = "${rawTitle.lowercase()} ${rawText.lowercase()}"

        if (combined.contains("new order") ||
            combined.contains("new ride") ||
            combined.contains("ride request") ||
            combined.contains("booking") ||
            combined.contains("trip") ||
            combined.contains("order") ||
            combined.contains("delivery") ||
            combined.contains("₹") ||
            combined.contains("rs") ||
            combined.contains("accept") ||
            combined.contains("km") ||
            combined.contains("gig")
        ) {
            try {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                @Suppress("DEPRECATION")
                val wl = pm.newWakeLock(
                    PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
                    "OrderBaaz:OrderWakeJump"
                )
                wl.acquire(4000L)

                val canOverlay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) Settings.canDrawOverlays(this) else true
                if (canOverlay) {
                    val alertIntent = Intent(this, FloatingOverlayService::class.java).apply {
                        action = FloatingOverlayService.ACTION_SHOW_ORDER_ALERT
                        putExtra("platform", platformName)
                        putExtra("summary", "$rawTitle $rawText".trim().ifEmpty { "Incoming ride/order ready!" })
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

                OrderRaceBus.triggerBurstScan(pkg)
            } catch (_: Exception) {}
        }
    }
}
