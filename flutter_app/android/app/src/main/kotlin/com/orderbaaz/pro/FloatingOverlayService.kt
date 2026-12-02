package com.orderbaaz.pro

import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

class FloatingOverlayService : Service() {

    private var windowManager: WindowManager? = null
    private var capsuleView: LinearLayout? = null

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
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            if (capsuleView != null) {
                windowManager?.removeView(capsuleView)
                capsuleView = null
            }
        } catch (_: Exception) {}
    }
}
