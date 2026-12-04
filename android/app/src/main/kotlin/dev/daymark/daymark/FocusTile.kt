package dev.daymark.daymark

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.service.quicksettings.TileService

class FocusTile : TileService() {
    override fun onClick() {
        super.onClick()
        val activity = Intent(this, MainActivity::class.java)
            .setAction(MainActivity.OPEN_FOCUS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        unlockAndRun {
            if (Build.VERSION.SDK_INT >= 34) {
                val launch = PendingIntent.getActivity(this, 33, activity, PendingIntent.FLAG_IMMUTABLE)
                startActivityAndCollapse(launch)
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(activity)
            }
        }
    }
}
