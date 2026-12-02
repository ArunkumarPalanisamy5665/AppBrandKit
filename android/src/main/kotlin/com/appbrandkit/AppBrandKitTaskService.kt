package com.appbrandkit

import android.app.Service
import android.content.Intent
import android.os.IBinder

/**
 * Applies a queued launcher icon switch only when the user actually removes/kills
 * the app task from Recents, keeping the app alive during normal pause/resume.
 */
class AppBrandKitTaskService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        AppBrandKitPlugin.flushPendingFromPrefs(applicationContext)
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }
}
