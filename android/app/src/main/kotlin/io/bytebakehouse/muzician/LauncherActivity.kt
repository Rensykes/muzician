package io.bytebakehouse.muzician

import android.app.Activity
import android.app.ActivityOptions
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.window.SplashScreen

/**
 * What the launcher entries open: it shows nothing, brings [MuzicianActivity]
 * to the front and goes away. The app then runs in a task that does not belong
 * to the entry: Android removes the task of an entry when it is disabled, and
 * with it the song on screen.
 */
class LauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .setClass(this, MuzicianActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        // Without this the splash started by another activity has no icon.
        val options = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ActivityOptions.makeBasic()
                .setSplashScreenStyle(SplashScreen.SPLASH_SCREEN_STYLE_ICON)
                .toBundle()
        } else {
            null
        }
        startActivity(app, options)
        finishAndRemoveTask()
    }
}
