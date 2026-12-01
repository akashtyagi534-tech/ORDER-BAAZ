package com.orderbaaz.pro

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Context
import android.graphics.Path
import android.graphics.Rect
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.regex.Pattern

class OrderAutoAcceptService : AccessibilityService() {

    private val targetPackages = setOf(
        "com.grofers.partner",              // Blinkit
        "com.application.zomato.partner",   // Zomato
        "in.swiggy.deliveryapp",            // Swiggy & Instamart
        "com.zeptorider.app",               // Zepto
        "com.bigbasket.delivery"            // BigBasket
    )

    private val amountPattern = Pattern.compile("(?:₹|Rs\\.?|INR)\\s*(\\d+(?:\\.\\d+)?)", Pattern.CASE_INSENSITIVE)
    private val distPattern = Pattern.compile("(\\d+(?:\\.\\d+)?)\\s*(?:km|kms)\\b", Pattern.CASE_INSENSITIVE)
    private var lastClickTimestamp = 0L

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val pkg = event?.packageName?.toString() ?: return
        if (!targetPackages.contains(pkg)) return

        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val autoPickEnabled = prefs.getBoolean("flutter.auto_pick_enabled", false)
        val tripPaused = prefs.getBoolean("flutter.trip_paused", false)
        if (!autoPickEnabled || tripPaused) return

        val platformAllowed = when (pkg) {
            "com.grofers.partner" -> prefs.getBoolean("flutter.toggle_blinkit", true)
            "com.application.zomato.partner" -> prefs.getBoolean("flutter.toggle_zomato", true)
            "in.swiggy.deliveryapp" -> prefs.getBoolean("flutter.toggle_swiggy", true) || prefs.getBoolean("flutter.toggle_instamart", true)
            "com.zeptorider.app" -> prefs.getBoolean("flutter.toggle_zepto", false)
            "com.bigbasket.delivery" -> prefs.getBoolean("flutter.toggle_bigbasket", true)
            else -> false
        }
        if (!platformAllowed) return

        val root = rootInActiveWindow ?: return
        val allTexts = mutableListOf<String>()
        var acceptNode: AccessibilityNodeInfo? = null

        fun scanTree(node: AccessibilityNodeInfo?) {
            if (node == null) return
            val txt = node.text?.toString()?.trim() ?: ""
            val desc = node.contentDescription?.toString()?.trim() ?: ""
            if (txt.isNotEmpty()) allTexts.add(txt)
            if (desc.isNotEmpty()) allTexts.add(desc)

            val combined = "$txt $desc".lowercase()
            if (combined.contains("accept") ||
                combined.contains("confirm order") ||
                combined.contains("swipe to accept") ||
                combined.contains("स्वीकार") ||
                combined.contains("pick order")
            ) {
                acceptNode = node
            }
            for (i in 0 until node.childCount) {
                scanTree(node.getChild(i))
            }
        }

        scanTree(root)
        if (acceptNode == null) return

        var detectedAmount = -1.0
        var detectedKm = -1.0

        for (line in allTexts) {
            if (detectedAmount < 0) {
                val m = amountPattern.matcher(line)
                if (m.find()) {
                    val parsed = m.group(1)?.toDoubleOrNull()
                    if (parsed != null && parsed in 10.0..5000.0) detectedAmount = parsed
                }
            }
            if (detectedKm < 0) {
                val dm = distPattern.matcher(line)
                if (dm.find()) {
                    val kmVal = dm.group(1)?.toDoubleOrNull()
                    if (kmVal != null && kmVal in 0.1..50.0) detectedKm = kmVal
                }
            }
        }

        if (detectedAmount <= 0.0) return

        val filterMode = prefs.getString("flutter.filter_mode", "min") ?: "min"
        val minPrice = prefs.getLong("flutter.min_price", 40L).toDouble()
        val maxPrice = prefs.getLong("flutter.max_price", 100L).toDouble()
        val minPerKm = prefs.getLong("flutter.min_per_km", 0L).toDouble()

        val payoutMatches = when (filterMode) {
            "max" -> detectedAmount <= maxPrice
            "range" -> detectedAmount in minPrice..maxPrice
            else -> detectedAmount >= minPrice
        }
        if (!payoutMatches) return

        if (minPerKm > 0.0 && detectedKm > 0.0) {
            val ratePerKm = detectedAmount / detectedKm
            if (ratePerKm < minPerKm) return
        }

        val now = System.currentTimeMillis()
        if (now - lastClickTimestamp < 1200L) return
        lastClickTimestamp = now

        val appLabel = when (pkg) {
            "com.grofers.partner" -> "Blinkit"
            "com.application.zomato.partner" -> "Zomato"
            "in.swiggy.deliveryapp" -> "Swiggy"
            "com.zeptorider.app" -> "Zepto"
            "com.bigbasket.delivery" -> "BigBasket"
            else -> "Delivery"
        }

        val autoPauseOthers = prefs.getBoolean("flutter.auto_pause_others", true)
        val prevEarnings = prefs.getLong("flutter.today_earnings", 0L)
        val prevOrders = prefs.getLong("flutter.today_orders", 0L)

        prefs.edit()
            .putString("flutter.last_picked_info", "$appLabel ka ₹${detectedAmount.toInt()} ka order auto-pick ho gaya!")
            .putLong("flutter.last_picked_ts", now)
            .putLong("flutter.last_picked_amount", detectedAmount.toLong())
            .putString("flutter.last_picked_app", appLabel)
            .putLong("flutter.today_earnings", prevEarnings + detectedAmount.toLong())
            .putLong("flutter.today_orders", prevOrders + 1L)
            .putBoolean("flutter.trip_paused", autoPauseOthers)
            .apply()

        var clickable: AccessibilityNodeInfo? = acceptNode
        while (clickable != null && !clickable.isClickable) {
            clickable = clickable.parent
        }
        if (clickable != null && clickable.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
            return
        }

        val rect = Rect()
        acceptNode?.getBoundsInScreen(rect)
        if (!rect.isEmpty) {
            val path = Path()
            if (rect.width() > 350) {
                path.moveTo((rect.left + 40).toFloat(), rect.centerY().toFloat())
                path.lineTo((rect.right - 40).toFloat(), rect.centerY().toFloat())
            } else {
                path.moveTo(rect.centerX().toFloat(), rect.centerY().toFloat())
            }
            val gesture = GestureDescription.Builder()
                .addStroke(GestureDescription.StrokeDescription(path, 0L, 55L))
                .build()
            dispatchGesture(gesture, null, null)
        }
    }

    override fun onInterrupt() {}
}
