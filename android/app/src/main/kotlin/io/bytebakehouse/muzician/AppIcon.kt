package io.bytebakehouse.muzician

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.PackageManager.ComponentEnabledSetting
import android.os.Build

/**
 * Switches the launcher entry between the Lime and Mint aliases of the
 * manifest. Exactly one stays enabled.
 */
object AppIcon {
    private const val LIME = "io.bytebakehouse.muzician.MainActivity"
    private const val MINT = "io.bytebakehouse.muzician.MainActivityMint"

    fun show(context: Context, theme: String) {
        val packages = context.packageManager
        val lime = ComponentName(context.packageName, LIME)
        val mint = ComponentName(context.packageName, MINT)
        val wantsMint = theme == "flowMint"
        val showsMint = packages.getComponentEnabledSetting(mint) ==
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        if (wantsMint == showsMint) return

        // For Lime both go back to what the manifest says: Lime on, Mint off.
        // The entry to turn on comes first, so the app never lacks one.
        val changes = if (wantsMint) {
            listOf(
                mint to PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                lime to PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            )
        } else {
            listOf(
                lime to PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
                mint to PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
            )
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packages.setComponentEnabledSettings(
                changes.map { (entry, state) ->
                    ComponentEnabledSetting(entry, state, PackageManager.DONT_KILL_APP)
                },
            )
        } else {
            for ((entry, state) in changes) {
                packages.setComponentEnabledSetting(entry, state, PackageManager.DONT_KILL_APP)
            }
        }
    }
}
