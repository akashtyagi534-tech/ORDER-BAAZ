package com.orderbaaz.pro

import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

class FloatingOverlayService : Service() {

    companion object {
        const val ACTION_SHOW_ORDER_ALERT = "com.orderbaaz.pro.SHOW_ORDER_ALERT"
    }

    private var windowManager: WindowManager? = null
    private var capsuleView: LinearLayout? = null
    private var alertBannerView: LinearLayout? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val hideAlertRunnable = Runnable { removeOrderAlertBanner() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager

        val bg = GradientDrawable().apply {
            setColor(Color.parseColor("#EB080C14"))
            cornerRadius = 52f
            setStroke(3, Color.parseColor("#00E676"))
        }

        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            background = bg
            setPadding(24, 14, 24, 14)
        }

        val statusBtn = TextView(this).apply {
            text = "⚡ OrderBaaz ON"
            setTextColor(Color.parseColor("#00E676"))
            textSize = 12f
        }

        val reArmBtn = TextView(this).apply {
            text = "  |  🔄 Re-Arm"
            setTextColor(Color.parseColor("#00B0FF"))
            textSize = 12f
        }

        statusBtn.setOnClickListener {
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val cur = prefs.getBoolean("flutter.auto_pick_enabled", false)
            prefs.edit().putBoolean("flutter.auto_pick_enabled", !cur).apply()
            statusBtn.text = if (!cur) "⚡ Auto-Pick ON" else "⏸ Paused"
            statusBtn.setTextColor(if (!cur) Color.parseColor("#00E676") else Color.parseColor("#FFAB00"))
        }

        reArmBtn.setOnClickListener {
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            prefs.edit()
                .putBoolean("flutter.trip_paused", false)
                .putBoolean("flutter.auto_pick_enabled", true)
                .apply()
            statusBtn.text = "⚡ Auto-Pick ON"
            statusBtn.setTextColor(Color.parseColor("#00E676"))
        }

        layout.addView(statusBtn)
        layout.addView(reArmBtn)
        capsuleView = layout

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 24
            y = 260
        }

        var initX = 0
        var initY = 0
        var touchX = 0f
        var touchY = 0f

        layout.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initX = params.x
                    initY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    false
                }
                MotionEvent.ACTION_MOVE -> {
                    params.x = initX + (event.rawX - touchX).toInt()
                    params.y = initY + (event.rawY - touchY).toInt()
                    windowManager?.updateViewLayout(capsuleView, params)
                    true
                }
                else -> false
            }
        }

        try {
            windowManager?.addView(capsuleView, params)
        } catch (_: Exception) {}
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_SHOW_ORDER_ALERT) {
            val platform = intent.getStringExtra("platform") ?: "Delivery"
            val summary = intent.getStringExtra("summary") ?: "New high-priority order incoming!"
            val targetPackage = intent.getStringExtra("targetPackage") ?: ""
            mainHandler.post { showOrderAlertBanner(platform, summary, targetPackage) }
        }
        return START_NOT_STICKY
    }

    private fun playChimeAndVibrate() {
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            RingtoneManager.getRingtone(applicationContext, uri)?.play()
        } catch (_: Exception) {}
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                vm.defaultVibrator.vibrate(VibrationEffect.createOneShot(450L, VibrationEffect.DEFAULT_AMPLITUDE))
            } else {
                @Suppress("DEPRECATION")
                val v = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v.vibrate(VibrationEffect.createOneShot(450L, VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    v.vibrate(450L)
                }
            }
        } catch (_: Exception) {}
    }

    private fun showOrderAlertBanner(platform: String, summary: String, targetPackage: String) {
        removeOrderAlertBanner()
        playChimeAndVibrate()

        val bannerBg = GradientDrawable().apply {
            setColor(Color.parseColor("#F50F172A"))
            cornerRadius = 36f
            setStroke(4, Color.parseColor("#10B981"))
        }

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = bannerBg
            setPadding(32, 24, 32, 24)
        }

        val headerRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val titleView = TextView(this).apply {
            text = "⚡ NEW $platform ORDER ALERT"
            setTextColor(Color.parseColor("#34D399"))
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }

        val closeBtn = TextView(this).apply {
            text = "  ✕  "
            setTextColor(Color.WHITE)
            textSize = 16f
            setTypeface(null, Typeface.BOLD)
            setOnClickListener { removeOrderAlertBanner() }
        }

        headerRow.addView(titleView)
        headerRow.addView(closeBtn)

        val bodyView = TextView(this).apply {
            text = summary.take(120)
            setTextColor(Color.WHITE)
            textSize = 13f
            setPadding(0, 8, 0, 14)
        }

        val btnBg = GradientDrawable().apply {
            setColor(Color.parseColor("#10B981"))
            cornerRadius = 28f
        }

        val acceptNowBtn = TextView(this).apply {
            text = "⚡ ACCEPT NOW (OPEN ${platform.uppercase()})"
            setTextColor(Color.WHITE)
            textSize = 15f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            background = btnBg
            setPadding(24, 24, 24, 24)
            setOnClickListener {
                if (targetPackage.isNotEmpty()) {
                    try {
                        packageManager.getLaunchIntentForPackage(targetPackage)?.apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                        }?.let { startActivity(it) }
                        OrderRaceBus.triggerBurstScan(targetPackage)
                    } catch (_: Exception) {}
                }
                removeOrderAlertBanner()
            }
        }

        container.addView(headerRow)
        container.addView(bodyView)
        container.addView(acceptNowBtn)
        alertBannerView = container

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = 90
        }

        try {
            windowManager?.addView(alertBannerView, params)
            mainHandler.removeCallbacks(hideAlertRunnable)
            mainHandler.postDelayed(hideAlertRunnable, 10000L)
        } catch (_: Exception) {}
    }

    private fun removeOrderAlertBanner() {
        mainHandler.removeCallbacks(hideAlertRunnable)
        try {
            if (alertBannerView != null) {
                windowManager?.removeView(alertBannerView)
                alertBannerView = null
            }
        } catch (_: Exception) {}
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        super.onDestroy()
        removeOrderAlertBanner()
        try {
            if (capsuleView != null) {
                windowManager?.removeView(capsuleView)
                capsuleView = null
            }
        } catch (_: Exception) {}
    }
}
