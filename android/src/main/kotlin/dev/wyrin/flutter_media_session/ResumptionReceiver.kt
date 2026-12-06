package dev.wyrin.flutter_media_session

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager

/**
 * Keeps Media3's `MediaButtonReceiver` enabled only while the app has an item saved to resume.
 *
 * Media3 treats a declared `MediaButtonReceiver` as the app's promise that it can resume playback.
 * With one present it answers System UI's resumption check itself, before any session callback
 * runs, and System UI then keeps an ended session as a "resume" card that stays after the app
 * closes. The plugin can only resume an item saved with `setResumptionItem`, so the receiver ships
 * disabled and is turned on when an item is saved, and off again when it is cleared. Media3 reads
 * it when the session is built, so a change applies from the next session.
 */
internal object ResumptionReceiver {
    const val CLASS_NAME = "dev.wyrin.flutter_media_session.MediaButtonReceiver"

    fun sync(context: Context) {
        sync(context.packageManager, context.packageName, MediaLibraryPrefs.hasResumptionItem(context))
    }

    fun sync(packageManager: PackageManager, packageName: String, hasResumptionItem: Boolean) {
        val component = ComponentName(packageName, CLASS_NAME)
        val current = try {
            packageManager.getComponentEnabledSetting(component)
        } catch (_: IllegalArgumentException) {
            return // The app removed the receiver from its manifest.
        }
        val wanted = stateToWrite(current, hasResumptionItem) ?: return
        try {
            packageManager.setComponentEnabledSetting(component, wanted, PackageManager.DONT_KILL_APP)
        } catch (_: IllegalArgumentException) {
            // The setter validates against the merged manifest and can throw even when the getter
            // succeeded, for example when the app removed the receiver with tools:node="remove".
        }
    }

    /** The enabled state to write, or null when [current] already matches. */
    fun stateToWrite(current: Int, hasResumptionItem: Boolean): Int? = when {
        hasResumptionItem && current != PackageManager.COMPONENT_ENABLED_STATE_ENABLED ->
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        // DEFAULT is the manifest's disabled state, which already means "no item".
        !hasResumptionItem && current == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ->
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        else -> null
    }
}
