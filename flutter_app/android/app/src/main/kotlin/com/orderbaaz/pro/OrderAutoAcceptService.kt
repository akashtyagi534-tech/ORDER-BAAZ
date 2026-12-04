package com.orderbaaz.pro

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Context
import android.content.Intent
import android.graphics.Path
import android.graphics.Rect
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.regex.Pattern
import kotlin.random.Random

object OrderRaceBus {
    @Volatile
    var serviceInstance: OrderAutoAcceptService? = null

    fun triggerBurstScan(pkg: String) {
        serviceInstance?.startBurstScan(pkg)
    }
}

class OrderAutoAcceptService : AccessibilityService() {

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

    private val amountPattern = Pattern.compile("(?:₹|Rs\\.?|INR)\\s*(\\d+(?:\\.\\d+)?)", Pattern.CASE_INSENSITIVE)
    private val distPattern = Pattern.compile("(\\d+(?:\\.\\d+)?)\\s*(?:km|kms)\\b", Pattern.CASE_INSENSITIVE)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var lastClickTimestamp = 0L
    private var lastKeepOnlineTimestamp = 0L
    private var lastSkipLogTimestamp = 0L
    private var burstActive = false

    override fun onServiceConnected() {
        super.onServiceConnected()
        OrderRaceBus.serviceInstance = this
    }

    override fun onDestroy() {
        if (OrderRaceBus.serviceInstance === this) {
            OrderRaceBus.serviceInstance = null
        }
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    fun startBurstScan(pkg: String) {
        if (burstActive) return
        burstActive = true
        var ticks = 0
        val maxTicks = 120

        val burstRunnable = object : Runnable {
            override fun run() {
                if (ticks >= maxTicks) {
                    burstActive = false
                    return
                }
                ticks++
                val accepted = scanAndAcceptWindow(pkg)
                if (accepted) {
                    burstActive = false
                    return
                }
                mainHandler.postDelayed(this, 12L)
            }
        }
        mainHandler.post(burstRunnable)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val pkg = event?.packageName?.toString() ?: return
        if (!packageMeta.containsKey(pkg)) return
        scanAndAcceptWindow(pkg)
    }

    private fun wakeScreenBrief() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            val wl = pm.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
                "OrderBaaz:AcceptWake"
            )
            wl.acquire(2500L)
        } catch (_: Exception) {}
    }

    private fun playAcceptAlert() {
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            RingtoneManager.getRingtone(applicationContext, uri)?.play()
        } catch (_: Exception) {}
        try {
            val pattern = longArrayOf(0L, 160L, 90L, 220L)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                vm.defaultVibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else {
                @Suppress("DEPRECATION")
                val v = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v.vibrate(VibrationEffect.createWaveform(pattern, -1))
                } else {
                    @Suppress("DEPRECATION")
                    v.vibrate(pattern, -1)
                }
            }
        } catch (_: Exception) {}
    }

    private fun appendScannerEvent(appLabel: String, fare: Long, km: Double, decision: String, nowMs: Long) {
        try {
            if (!decision.startsWith("ACCEPTED") && !decision.startsWith("KEEP-ONLINE")) {
                if (nowMs - lastSkipLogTimestamp < 2500L) return
                lastSkipLogTimestamp = nowMs
            }
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val prevStr = prefs.getString("flutter.scanner_events_json", "[]") ?: "[]"
            val arr = try { JSONArray(prevStr) } catch (_: Exception) { JSONArray() }
            val timeStr = SimpleDateFormat("HH:mm:ss", Locale.getDefault()).format(Date(nowMs))
            val obj = JSONObject().apply {
                put("ts", nowMs)
                put("time", timeStr)
                put("app", appLabel)
                put("fare", fare)
                put("km", if (km > 0) String.format(Locale.US, "%.1f", km) else "--")
                put("decision", decision)
            }
            val next = JSONArray()
            next.put(obj)
            val maxItems = 39
            for (i in 0 until minOf(arr.length(), maxItems)) {
                next.put(arr.get(i))
            }
            prefs.edit().putString("flutter.scanner_events_json", next.toString()).apply()
        } catch (_: Exception) {}
    }

    private fun appendOrderHistory(appLabel: String, fare: Long, km: Double, nowMs: Long) {
        try {
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val prevStr = prefs.getString("flutter.order_history_json", "[]") ?: "[]"
            val arr = try { JSONArray(prevStr) } catch (_: Exception) { JSONArray() }
            val timeStr = SimpleDateFormat("hh:mm a", Locale.getDefault()).format(Date(nowMs))
            val obj = JSONObject().apply {
                put("app", appLabel)
                put("amount", "₹$fare")
                put("km", if (km > 0) "${String.format(Locale.US, "%.1f", km)} km" else "Nearby")
                put("time", timeStr)
                put("status", "Auto-Accepted")
            }
            val next = JSONArray()
            next.put(obj)
            for (i in 0 until minOf(arr.length(), 49)) {
                next.put(arr.get(i))
            }
            prefs.edit().putString("flutter.order_history_json", next.toString()).apply()
        } catch (_: Exception) {}
    }

    private fun performClickOrGesture(node: AccessibilityNodeInfo) {
        val rect = Rect()
        node.getBoundsInScreen(rect)
        fun jitterOffset(): Float {
            val mag = Random.nextInt(5, 13).toFloat()
            return if (Random.nextBoolean()) mag else -mag
        }
        if (!rect.isEmpty) {
            val path = Path()
            val durationMs: Long
            if (rect.width() > 350) {
                val startX = (rect.left + 38f + jitterOffset()).coerceIn(rect.left + 8f, rect.right - 8f)
                val startY = (rect.centerY().toFloat() + jitterOffset()).coerceIn(rect.top + 6f, rect.bottom - 6f)
                val endX = (rect.right - 38f + jitterOffset()).coerceIn(rect.left + 8f, rect.right - 8f)
                val endY = (rect.centerY().toFloat() + jitterOffset()).coerceIn(rect.top + 6f, rect.bottom - 6f)
                val ctrlX = (startX + endX) / 2f + Random.nextInt(-16, 17)
                val arcY = (Random.nextInt(6, 15) * if (Random.nextBoolean()) 1 else -1).toFloat()
                val ctrlY = ((startY + endY) / 2f + arcY).coerceIn(rect.top.toFloat(), rect.bottom.toFloat())
                path.moveTo(startX, startY)
                path.quadTo(ctrlX, ctrlY, endX, endY)
                durationMs = Random.nextLong(65L, 95L)
            } else {
                val tapX = (rect.centerX().toFloat() + jitterOffset()).coerceIn(rect.left + 6f, rect.right - 6f)
                val tapY = (rect.centerY().toFloat() + jitterOffset()).coerceIn(rect.top + 6f, rect.bottom - 6f)
                path.moveTo(tapX, tapY)
                durationMs = Random.nextLong(35L, 55L)
            }
            val gesture = GestureDescription.Builder()
                .addStroke(GestureDescription.StrokeDescription(path, 0L, durationMs))
                .build()
            val dispatched = dispatchGesture(gesture, null, null)
            if (dispatched) return
        }

        var clickable: AccessibilityNodeInfo? = node
        while (clickable != null && !clickable.isClickable) {
            clickable = clickable.parent
        }
        clickable?.performAction(AccessibilityNodeInfo.ACTION_CLICK)
    }

    private fun handleKeepOnlinePopups(appLabel: String, allTexts: List<String>, keepOnlineNode: AccessibilityNodeInfo?, now: Long): Boolean {
        if (keepOnlineNode == null || now - lastKeepOnlineTimestamp < 2500L) return false
        val joined = allTexts.joinToString(" ").lowercase()
        val hasSafeContext = joined.contains("online") ||
            joined.contains("available") ||
            joined.contains("inactive") ||
            joined.contains("idle") ||
            joined.contains("still there") ||
            joined.contains("session") ||
            joined.contains("keep searching") ||
            joined.contains("ready to drive") ||
            joined.contains("go online")
        val hasDangerousWords = joined.contains("logout") ||
            joined.contains("log out") ||
            joined.contains("sign out") ||
            joined.contains("delete") ||
            joined.contains("cancel trip") ||
            joined.contains("end trip") ||
            joined.contains("decline") ||
            joined.contains("reject")
        if (!hasSafeContext || hasDangerousWords) return false

        lastKeepOnlineTimestamp = now
        performClickOrGesture(keepOnlineNode)
        appendScannerEvent(appLabel, 0L, -1.0, "KEEP-ONLINE", now)
        return true
    }

    private fun scanAndAcceptWindow(expectedPkg: String? = null): Boolean {
        val root = rootInActiveWindow ?: return false
        val pkg = root.packageName?.toString() ?: expectedPkg ?: return false
        val meta = packageMeta[pkg] ?: return false
        val appLabel = meta.first
        val appKey = meta.second

        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val autoPickEnabled = prefs.getBoolean("flutter.auto_pick_enabled", true)
        val clashPaused = prefs.getBoolean("flutter.clash_guard_paused", false)
        val tripPaused = prefs.getBoolean("flutter.trip_paused", false)

        val olaTurbo = prefs.getBoolean("flutter.ola_turbo_mode", false)
        if (olaTurbo && appKey != "ola") return false

        val platformAllowed = if (appKey == "swiggy") {
            prefs.getBoolean("flutter.toggle_swiggy", true) || prefs.getBoolean("flutter.toggle_instamart", true)
        } else {
            prefs.getBoolean("flutter.toggle_$appKey", true)
        }
        if (!platformAllowed) return false

        val allTexts = mutableListOf<String>()
        var acceptNode: AccessibilityNodeInfo? = null
        var keepOnlineNode: AccessibilityNodeInfo? = null

        fun scanTree(node: AccessibilityNodeInfo?) {
            if (node == null) return
            val txt = node.text?.toString()?.trim() ?: ""
            val desc = node.contentDescription?.toString()?.trim() ?: ""
            if (txt.isNotEmpty()) allTexts.add(txt)
            if (desc.isNotEmpty()) allTexts.add(desc)

            val combined = "$txt $desc".lowercase()
            if (acceptNode == null && (
                combined.contains("accept") ||
                combined.contains("confirm order") ||
                combined.contains("confirm ride") ||
                combined.contains("swipe to accept") ||
                combined.contains("slide to accept") ||
                combined.contains("स्वीकार") ||
                combined.contains("pick order") ||
                combined.contains("take ride") ||
                combined.contains("match")
            )) {
                if (!combined.contains("accepted")) {
                    acceptNode = node
                }
            }

            if (keepOnlineNode == null && (
                combined == "stay online" ||
                combined == "i'm available" ||
                combined == "im available" ||
                combined == "confirm" ||
                combined == "continue" ||
                combined == "got it" ||
                combined == "keep searching" ||
                combined.contains("stay online") ||
                combined.contains("i'm available")
            )) {
                keepOnlineNode = node
            }

            for (i in 0 until node.childCount) {
                scanTree(node.getChild(i))
            }
        }

        scanTree(root)
        val now = System.currentTimeMillis()

        if (acceptNode == null) {
            return handleKeepOnlinePopups(appLabel, allTexts, keepOnlineNode, now)
        }

        if (!autoPickEnabled || clashPaused || tripPaused) {
            return handleKeepOnlinePopups(appLabel, allTexts, keepOnlineNode, now)
        }

        val targetNode = acceptNode ?: return false

        var detectedAmount = -1.0
        val detectedKms = mutableListOf<Double>()

        for (line in allTexts) {
            if (detectedAmount < 0) {
                val m = amountPattern.matcher(line)
                if (m.find()) {
                    val parsed = m.group(1)?.toDoubleOrNull()
                    if (parsed != null && parsed in 10.0..10000.0) detectedAmount = parsed
                }
            }
            val dm = distPattern.matcher(line)
            while (dm.find()) {
                val kmVal = dm.group(1)?.toDoubleOrNull()
                if (kmVal != null && kmVal in 0.1..80.0) detectedKms.add(kmVal)
            }
        }

        val pickupKmParsed = if (detectedKms.isNotEmpty()) detectedKms.first() else -1.0
        val dropKmParsed = if (detectedKms.size > 1) detectedKms.last() else pickupKmParsed
        val logKm = if (dropKmParsed > 0) dropKmParsed else pickupKmParsed
        val logFare = if (detectedAmount > 0) detectedAmount.toLong() else 0L

        // Service category toggles (Passenger Ride vs Parcel / Goods Delivery)
        val joinedLower = allTexts.joinToString(" ").lowercase()
        val isParcelPopup = joinedLower.contains("parcel") ||
            joinedLower.contains("package") ||
            joinedLower.contains("courier") ||
            joinedLower.contains("goods") ||
            joinedLower.contains("porter") ||
            appKey in setOf("blinkit", "zepto", "shadowfax", "zomato", "swiggy", "porter", "bigbasket")
        val passengerAllowed = prefs.getBoolean("flutter.service_passenger", true)
        val parcelAllowed = prefs.getBoolean("flutter.service_parcel", true)
        if (isParcelPopup && !parcelAllowed && appKey in setOf("ola", "uber", "rapido", "porter")) {
            appendScannerEvent(appLabel, logFare, logKm, "SKIPPED (Parcel OFF)", now)
            return false
        }
        if (!isParcelPopup && !passengerAllowed && appKey in setOf("ola", "uber", "rapido")) {
            appendScannerEvent(appLabel, logFare, logKm, "SKIPPED (Passenger Ride OFF)", now)
            return false
        }

        val filterMode = prefs.getString("flutter.filter_mode", "min") ?: "min"
        val minPrice = prefs.getLong("flutter.min_price", 50L).toDouble()
        val maxPrice = prefs.getLong("flutter.max_price", 2000L).toDouble()
        val pickupLimitEnabled = prefs.getBoolean("flutter.pickup_range_limit", true)
        val maxPickupKm = try {
            prefs.getLong("flutter.pickup_range_km_x10", 30L).toDouble() / 10.0
        } catch (_: Exception) { 3.0 }
        val dropLimitEnabled = prefs.getBoolean("flutter.drop_range_limit", true)
        val maxDistKm = prefs.getLong("flutter.max_distance_km", 15L).toDouble()

        if (filterMode != "all") {
            if (detectedAmount <= 0.0) {
                appendScannerEvent(appLabel, 0L, logKm, "SKIPPED (No Fare Found)", now)
                return false
            }
            val payoutMatches = when (filterMode) {
                "max" -> detectedAmount <= maxPrice
                "range" -> detectedAmount in minPrice..maxPrice
                else -> detectedAmount >= minPrice
            }
            if (!payoutMatches) {
                appendScannerEvent(appLabel, logFare, logKm, "SKIPPED (Below Min ₹${minPrice.toInt()})", now)
                return false
            }
        }

        if (pickupLimitEnabled && maxPickupKm > 0.0 && detectedKms.size >= 2 && pickupKmParsed > maxPickupKm) {
            appendScannerEvent(appLabel, logFare, logKm, "SKIPPED (Pickup >${maxPickupKm}km)", now)
            return false
        }

        if (dropLimitEnabled && maxDistKm > 0.0 && dropKmParsed > maxDistKm) {
            appendScannerEvent(appLabel, logFare, logKm, "SKIPPED (Drop >${maxDistKm.toInt()}km)", now)
            return false
        }

        val goHomeEnabled = prefs.getBoolean("flutter.go_home_filter", false)
        val homeArea = (prefs.getString("flutter.home_area", "") ?: "").trim().lowercase()
        if (goHomeEnabled && homeArea.isNotEmpty() && homeArea != "home zone") {
            val matchesHome = allTexts.any { it.lowercase().contains(homeArea) }
            if (!matchesHome) {
                appendScannerEvent(appLabel, logFare, logKm, "SKIPPED (Off Go-Home Route)", now)
                return false
            }
        }

        if (now - lastClickTimestamp < 1200L) return false
        lastClickTimestamp = now

        val finalAmount = if (detectedAmount > 0.0) detectedAmount.toLong() else 0L
        val prevEarnings = prefs.getLong("flutter.today_earnings", 0L)
        val prevOrders = prefs.getLong("flutter.today_orders", 0L)
        val prevAppCount = prefs.getLong("flutter.count_$appKey", 0L)
        val reactionDelayMs = prefs.getLong("flutter.reaction_delay_ms", 45L)
        val clashGuardEnabled = prefs.getBoolean("flutter.clash_guard_enabled", true)

        val editor = prefs.edit()
            .putString("flutter.last_picked_info", "$appLabel ka ₹$finalAmount ride/order auto-pick ho gaya!")
            .putLong("flutter.last_picked_ts", now)
            .putLong("flutter.last_picked_amount", finalAmount)
            .putString("flutter.last_picked_app", appLabel)
            .putLong("flutter.today_earnings", prevEarnings + finalAmount)
            .putLong("flutter.today_orders", prevOrders + 1L)
            .putLong("flutter.count_$appKey", prevAppCount + 1L)
        if (clashGuardEnabled) {
            editor.putBoolean("flutter.clash_guard_paused", true)
        }
        editor.apply()

        appendScannerEvent(appLabel, finalAmount, logKm, "ACCEPTED", now)
        appendOrderHistory(appLabel, finalAmount, logKm, now)
        wakeScreenBrief()

        val delay = if (reactionDelayMs <= 80L) {
            Random.nextLong(5L, 19L)
        } else {
            (reactionDelayMs - 45L) + Random.nextLong(10L, 25L)
        }

        mainHandler.postDelayed({
            performClickOrGesture(targetNode)
            playAcceptAlert()
            if (clashGuardEnabled) {
                try {
                    val canOverlay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) Settings.canDrawOverlays(this) else true
                    if (canOverlay) {
                        startService(Intent(this, FloatingOverlayService::class.java).apply {
                            action = FloatingOverlayService.ACTION_REFRESH_CAPSULE
                        })
                    }
                } catch (_: Exception) {}
            }
        }, delay)
        return true
    }

    override fun onInterrupt() {}
}
