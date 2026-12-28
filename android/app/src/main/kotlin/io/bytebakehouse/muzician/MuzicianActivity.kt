package io.bytebakehouse.muzician

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MuzicianActivity : FlutterActivity() {
    private var iconTheme: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "io.bytebakehouse.muzician/app_icon",
        ).setMethodCallHandler { call, result ->
            if (call.method == "setIcon") {
                iconTheme = call.arguments as? String
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    /**
     * The icon changes only once the app is out of sight: changing the launcher
     * entry in use while on screen can close the app.
     */
    override fun onStop() {
        super.onStop()
        iconTheme?.let { AppIcon.show(this, it) }
    }
}
