package dev.wyrin.flutter_media_session

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.CommandButton
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaNotification
import androidx.core.app.NotificationCompat
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/**
 * A Media3 MediaLibraryService that manages the media session lifecycle and player state.
 * It uses a ForwardingPlayer to handle media control commands (play, pause, seek, etc.) 
 * and notifies the Flutter side via the plugin's event channel.
 *
 * It is a library service so that apps can opt into a browsable media library (Android Auto
 * and other Media3 browsers) with `setMediaLibrary` on the Dart side. Until they do, browse
 * requests are refused and it behaves as a plain media session service.
 */
@UnstableApi
class FlutterMediaSessionService : MediaLibraryService() {
    private var mediaSession: MediaLibrarySession? = null
    private lateinit var player: ForwardingPlayer

    companion object {
        /** Marks a pause or play caused by an audio interruption (a call, a navigation prompt), not by the user. */
        private val INTERRUPTION = mapOf("reason" to "interruption")

        /**
         * An extra set (to `true`) on the intent that opens the app from its media notification or
         * the system's media controls, so the app can tell that from being opened from the launcher
         * (for example to show what is playing).
         */
        const val EXTRA_OPENED_FROM_SESSION = "dev.wyrin.flutter_media_session.OPENED_FROM_SESSION"

        /**
         * Singleton instance for the service, set during onCreate.
         */
        var instance: FlutterMediaSessionService? = null
            private set
    }

    private var isReceiverRegistered = false

    /** Library items handed to browsers, by id, so [CustomMediaSessionCallback.onGetItem] can answer. */
    private val libraryItems = mutableMapOf<String, LibraryItemData>()

    private var customLayout: List<androidx.media3.session.CommandButton> = emptyList()
    private var activeActionSlotNames: List<String>? = null
    private var activeCompactIndices: List<Int>? = null
    private var currentAvailableActions: List<Any>? = null
    private var currentActionSlots: List<Any>? = null

    private fun buttonMatchesAction(button: CommandButton, actionName: String): Boolean {
        button.sessionCommand?.customAction?.let {
            if (it == actionName) return true
        }
        return when (button.playerCommand) {
            Player.COMMAND_PLAY_PAUSE -> actionName == "play" || actionName == "pause"
            Player.COMMAND_SEEK_TO_PREVIOUS, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM -> actionName == "skipToPrevious"
            Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM -> actionName == "skipToNext"
            Player.COMMAND_SEEK_BACK -> actionName == "rewind"
            Player.COMMAND_SEEK_FORWARD -> actionName == "fastForward"
            Player.COMMAND_STOP -> actionName == "stop"
            else -> false
        }
    }

    inner class FlutterMediaNotificationProvider(context: Context) :
        DefaultMediaNotificationProvider(context) {

        override fun getMediaButtons(
            session: MediaSession,
            playerCommands: Player.Commands,
            customLayout: ImmutableList<CommandButton>,
            showPauseButton: Boolean
        ): ImmutableList<CommandButton> {
            val defaultButtons = super.getMediaButtons(session, playerCommands, customLayout, showPauseButton)
            val slotNames = activeActionSlotNames
            if (slotNames.isNullOrEmpty()) {
                return defaultButtons
            }

            val orderedButtons = mutableListOf<CommandButton>()
            val remainingButtons = defaultButtons.toMutableList()

            for (slotName in slotNames) {
                val matched = remainingButtons.firstOrNull { buttonMatchesAction(it, slotName) }
                if (matched != null) {
                    orderedButtons.add(matched)
                    remainingButtons.remove(matched)
                }
            }

            return ImmutableList.copyOf(orderedButtons)
        }

        override fun addNotificationActions(
            mediaSession: MediaSession,
            mediaButtons: ImmutableList<CommandButton>,
            builder: NotificationCompat.Builder,
            actionFactory: MediaNotification.ActionFactory
        ): IntArray {
            val slotNames = activeActionSlotNames
            if (slotNames.isNullOrEmpty()) {
                return super.addNotificationActions(mediaSession, mediaButtons, builder, actionFactory)
            }

            val orderedButtons = mutableListOf<CommandButton>()
            val remainingButtons = mediaButtons.toMutableList()

            for (slotName in slotNames) {
                val matched = remainingButtons.firstOrNull { buttonMatchesAction(it, slotName) }
                if (matched != null) {
                    orderedButtons.add(matched)
                    remainingButtons.remove(matched)
                }
            }

            super.addNotificationActions(
                mediaSession,
                ImmutableList.copyOf(orderedButtons),
                builder,
                actionFactory
            )

            val customCompact = activeCompactIndices
            if (!customCompact.isNullOrEmpty()) {
                val validIndices = customCompact.filter { it in orderedButtons.indices }
                if (validIndices.isNotEmpty()) {
                    return validIndices.toIntArray()
                }
            }

            val compactList = mutableListOf<Int>()
            for ((index, button) in orderedButtons.withIndex()) {
                if (button.playerCommand == Player.COMMAND_SEEK_TO_PREVIOUS ||
                    button.playerCommand == Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM ||
                    button.playerCommand == Player.COMMAND_PLAY_PAUSE ||
                    button.playerCommand == Player.COMMAND_SEEK_TO_NEXT ||
                    button.playerCommand == Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM
                ) {
                    compactList.add(index)
                    if (compactList.size == 3) break
                }
            }
            return if (compactList.isNotEmpty()) compactList.toIntArray() else IntArray(minOf(3, orderedButtons.size)) { it }
        }
    }

    private val baseControllerCommands = object : LinkedHashMap<androidx.media3.session.MediaSession.ControllerInfo, Pair<androidx.media3.session.SessionCommands, androidx.media3.common.Player.Commands>>() {
        override fun removeEldestEntry(eldest: Map.Entry<androidx.media3.session.MediaSession.ControllerInfo, Pair<androidx.media3.session.SessionCommands, androidx.media3.common.Player.Commands>>?): Boolean {
            return size > 100
        }
    }

    private val audioManager: AudioManager by lazy {
        getSystemService(Context.AUDIO_SERVICE) as AudioManager
    }
    private var audioFocusRequest: AudioFocusRequest? = null
    private var hasAudioFocus = false

    // ---------------------------------------------------------------------------
    // Background keep-alive (CPU + Wi-Fi) — opt-in
    //
    // A backgrounded session whose audio is rendered off-device — most notably a
    // Chromecast/DLNA control socket living on the local Wi-Fi network — is reaped
    // by Doze / app-standby a few minutes after the app is paused: the CPU sleeps
    // and the Wi-Fi radio is parked, so the socket dies ("Broken pipe"). The
    // foreground media service alone does not prevent this on many OEMs.
    //
    // Opt-in via [applyBackgroundKeepAlive] (the `setBackgroundKeepAlive` API):
    // while enabled we hold a partial wake lock (CPU) and a high-perf Wi-Fi lock
    // (radio) for the whole session, released when disabled or on service
    // destroy. Off by default so normal on-device playback pays no battery cost.
    // ---------------------------------------------------------------------------
    private val powerManager: PowerManager by lazy {
        getSystemService(Context.POWER_SERVICE) as PowerManager
    }
    private var wakeLock: PowerManager.WakeLock? = null

    private val wifiManager: WifiManager by lazy {
        applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    }
    private var wifiLock: WifiManager.WifiLock? = null

    private fun acquirePlaybackLocks() {
        try {
            val wl = wakeLock ?: powerManager.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "flutter_media_session:playback"
            ).also {
                it.setReferenceCounted(false)
                wakeLock = it
            }
            if (!wl.isHeld) wl.acquire()
        } catch (e: Exception) {
            android.util.Log.w("FlutterMediaSession", "acquire wake lock failed", e)
        }
        try {
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            val lock = wifiLock ?: wifiManager.createWifiLock(
                mode,
                "flutter_media_session:playback"
            ).also {
                it.setReferenceCounted(false)
                wifiLock = it
            }
            if (!lock.isHeld) lock.acquire()
        } catch (e: Exception) {
            android.util.Log.w("FlutterMediaSession", "acquire wifi lock failed", e)
        }
    }

    private fun releasePlaybackLocks() {
        try {
            wakeLock?.let { if (it.isHeld) it.release() }
        } catch (e: Exception) {
            android.util.Log.w("FlutterMediaSession", "release wake lock failed", e)
        }
        try {
            wifiLock?.let { if (it.isHeld) it.release() }
        } catch (e: Exception) {
            android.util.Log.w("FlutterMediaSession", "release wifi lock failed", e)
        }
    }
    /**
     * Set when we lose focus transiently (e.g. an incoming call) while playing,
     * so we can ask the Flutter side to resume once focus returns. Permanent
     * losses do not set this — the user gave focus to another app on purpose.
     */
    private var resumeOnFocusGain = false

    /**
     * BroadcastReceiver to handle ACTION_AUDIO_BECOMING_NOISY, which typically happens
     * when headphones are unplugged. It notifies the Flutter side to pause playback.
     */
    private val noisyReceiver = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: android.content.Context, intent: android.content.Intent) {
            if (AudioManager.ACTION_AUDIO_BECOMING_NOISY == intent.action) {
                // Notify Flutter side to pause playback
                FlutterMediaSessionPlugin.instance?.sendAction("pause")
            }
        }
    }

    /**
     * Listens for audio focus changes (e.g. phone calls, navigation prompts).
     * Permanent and transient losses both ask Flutter to pause; transient losses
     * additionally trigger a resume when focus returns. Duckable losses are left
     * to the system to handle by lowering the volume automatically.
     */
    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                hasAudioFocus = false
                resumeOnFocusGain = false
                FlutterMediaSessionPlugin.instance?.sendAction("pause", INTERRUPTION)
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                resumeOnFocusGain = hasAudioFocus
                hasAudioFocus = false
                FlutterMediaSessionPlugin.instance?.sendAction("pause", INTERRUPTION)
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                // By default the system ducks playback volume (willPauseWhenDucked is false on the
                // focus request). Spoken-word apps opt into pausing instead: lowered speech under a
                // navigation prompt is unintelligible. Focus is kept, so GAIN comes back after.
                if (FlutterMediaSessionPlugin.instance?.pauseWhenDucked == true) {
                    resumeOnFocusGain = hasAudioFocus
                    FlutterMediaSessionPlugin.instance?.sendAction("pause", INTERRUPTION)
                }
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                hasAudioFocus = true
                if (resumeOnFocusGain) {
                    resumeOnFocusGain = false
                    FlutterMediaSessionPlugin.instance?.sendAction("play", INTERRUPTION)
                }
            }
        }
    }

    private fun requestAudioFocus() {
        if (hasAudioFocus) return
        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val spoken = FlutterMediaSessionPlugin.instance?.pauseWhenDucked == true
            val request = audioFocusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    android.media.AudioAttributes.Builder()
                        .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                        .setContentType(if (spoken) android.media.AudioAttributes.CONTENT_TYPE_SPEECH else android.media.AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setOnAudioFocusChangeListener(audioFocusListener)
                .setWillPauseWhenDucked(spoken)
                .build()
                .also { audioFocusRequest = it }
            audioManager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                audioFocusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
        if (granted) {
            hasAudioFocus = true
        }
    }

    private fun abandonAudioFocus() {
        if (!hasAudioFocus && audioFocusRequest == null) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(audioFocusListener)
        }
        hasAudioFocus = false
        // Note: do NOT reset resumeOnFocusGain here. abandonAudioFocus() runs
        // after we've already sent "pause" to Flutter on a transient loss,
        // and the next "paused" status update from Flutter will trip this.
        // We need the flag preserved so AUDIOFOCUS_GAIN can resume.
    }

    /**
     * The app switched pausing instead of ducking on or off: the focus request is built again (its
     * attributes change), and re-requested if focus is held.
     */
    fun onPauseWhenDuckedChanged() {
        val hadFocus = hasAudioFocus
        // Abandon with the old request still in place: abandonAudioFocus() uses it,
        // so clearing it first would leak any active or transiently-lost focus request.
        abandonAudioFocus()
        audioFocusRequest = null
        if (hadFocus) {
            requestAudioFocus()
        } else {
            resumeOnFocusGain = false
        }
        if (::player.isInitialized) player.refreshCommands()
    }

    /**
     * Called by the plugin when the user toggles `setAutoHandleInterruptions`.
     * If turning off, drops any focus we currently hold so other audio
     * plugins (audioplayers, just_audio) can take it back without
     * fighting us.
     */
    fun onHandlesInterruptionsChanged(enabled: Boolean) {
        if (!enabled) {
            abandonAudioFocus()
            resumeOnFocusGain = false
        } else if (player.isCurrentlyPlaying()) {
            // If enabled while already playing, request focus immediately.
            requestAudioFocus()
        }
    }

    override fun onCreate() {
        instance = this
        player = ForwardingPlayer()
        
        // Use the launch intent of the app for the session activity, marked so the app can tell
        // it was opened from the media controls.
        val intent = packageManager.getLaunchIntentForPackage(packageName)?.putExtra(EXTRA_OPENED_FROM_SESSION, true)
        val pendingIntent = PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

        // Parse any initial actions passed before service creation
        val pendingLayout = FlutterMediaSessionPlugin.instance?.pendingActionLayout
        val pendingActions = FlutterMediaSessionPlugin.instance?.pendingAvailableActions
        if (pendingLayout != null) {
            @Suppress("UNCHECKED_CAST")
            val slots = pendingLayout["slots"] as? List<Any>
            @Suppress("UNCHECKED_CAST")
            activeCompactIndices = pendingLayout["compactIndices"] as? List<Int>
            val slotNames = mutableListOf<String>()
            slots?.forEach { item ->
                if (item is String) {
                    slotNames.add(item)
                } else if (item is Map<*, *>) {
                    (item["name"] as? String)?.takeIf { it.isNotBlank() }?.let { slotNames.add(it) }
                }
            }
            activeActionSlotNames = slotNames
            currentActionSlots = slots
        }
        currentAvailableActions = pendingActions

        val layoutSource = currentActionSlots ?: currentAvailableActions
        val (initialCustomLayout, _) = parseCustomLayout(layoutSource)
        customLayout = initialCustomLayout

        val combinedInitialActions = mutableSetOf<String>()
        currentAvailableActions?.forEach { action ->
            if (action is String) combinedInitialActions.add(action)
            else if (action is Map<*, *>) (action["name"] as? String)?.takeIf { it.isNotBlank() }?.let { combinedInitialActions.add(it) }
        }
        currentActionSlots?.forEach { action ->
            if (action is String) combinedInitialActions.add(action)
            else if (action is Map<*, *>) (action["name"] as? String)?.takeIf { it.isNotBlank() }?.let { combinedInitialActions.add(it) }
        }
        if (combinedInitialActions.isNotEmpty()) {
            player.updateAvailableActions(combinedInitialActions.toList())
        }

        // Media3 decides at build time whether to offer System UI playback resumption.
        ResumptionReceiver.sync(this)

        // Build the session
        mediaSession = MediaLibrarySession.Builder(this, player, CustomMediaSessionCallback())
            .setSessionActivity(pendingIntent)
            // .setCustomLayout(initialCustomLayout)
            .build()
            
        setMediaNotificationProvider(FlutterMediaNotificationProvider(this))
        super.onCreate()

        // Register the session with the service so Media3's
        // MediaNotificationManager creates its internal MediaController
        // and starts the notification pipeline.
        addSession(mediaSession!!)

        // Sync any data that was sent to the plugin before the service was ready
        FlutterMediaSessionPlugin.instance?.syncPendingData()
        FlutterMediaSessionPlugin.instance?.onServiceCreated()

        // On Android 11 (API 30) and older, route media buttons using compatibility helper
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.R) {
            MediaButtonRoutingCompat.setupLegacyRouting(this, mediaSession)
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaLibrarySession? {
        return mediaSession
    }

    /**
     * The app turned the media library on or off: the player's commands change (setting media
     * items is how a browser asks to play an item), and browsers that already asked (Android Auto,
     * possibly while the app wasn't running) are told the library changed, so they load it again.
     */
    fun onMediaLibraryEnabledChanged() {
        if (::player.isInitialized) player.refreshCommands()
        val plugin = FlutterMediaSessionPlugin.instance ?: return
        if (!plugin.mediaLibraryEnabled) return
        // Requests made while the app's Flutter side was starting (a cold start) can be answered now.
        val waiting = waitingForLibrary.toList()
        waitingForLibrary.clear()
        waiting.forEach { it() }
        val plays = pendingPlayRequests.toList()
        pendingPlayRequests.clear()
        plays.forEach { (action, args) -> plugin.sendAction(action, args) }
        plugin.requestLibraryChildren(LibraryItemData.ROOT_ID) { items ->
            mediaSession?.notifyChildrenChanged(LibraryItemData.ROOT_ID, items?.size ?: 0, null)
        }
    }

    fun onResumptionItemChanged() {
        if (::player.isInitialized) player.refreshCommands()
    }

    /** Library requests waiting for the app's Flutter side to start and turn its library on. */
    private val waitingForLibrary = mutableListOf<() -> Unit>()

    /** The action and arguments a set media item asks the app for, or null when it asks for nothing. */
    private fun playRequestFor(item: MediaItem, startPositionMs: Long): Pair<String, Map<String, Any>>? =
        PlayRequest.of(
            mediaId = item.mediaId,
            searchQuery = item.requestMetadata.searchQuery,
            resumed = item.requestMetadata.extras?.getBoolean(MediaLibraryPrefs.RESUMED_EXTRA) == true,
            startPositionMs = startPositionMs,
        )

    /** Sends a play request to the app, or keeps it until the app's Flutter side is ready (cold start). */
    private fun sendPlayRequest(request: Pair<String, Map<String, Any>>) {
        val plugin = FlutterMediaSessionPlugin.instance
        if (plugin != null && (plugin.mediaLibraryEnabled || request.second["resumed"] == true)) {
            plugin.sendAction(request.first, request.second)
        } else if (FlutterMediaSessionEngine.startForService(applicationContext)) {
            pendingPlayRequests.add(request)
        }
    }

    /** Play requests (a voice request) that came before the app's Flutter side was ready. */
    private val pendingPlayRequests = mutableListOf<Pair<String, Map<String, Any>>>()

    /** How long a library request waits for a cold start before it gets an empty list. */
    private val coldStartWaitMs = 15_000L

    override fun onTaskRemoved(rootIntent: Intent?) {
        // With the shared engine the app's Dart side outlives its screen, so swiping the app away
        // no longer ends playback by itself. Ask the app to stop, as swiping did before; the service
        // stops once nothing is bound to it, and the process ends as usual.
        if (FlutterMediaSessionEngine.isRunning()) {
            // A bound browser (Android Auto) keeps the service alive past stopSelf(); clear the
            // loaded state so reconnecting routes to playback resumption rather than plain play.
            player.clearLoaded()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            abandonAudioFocus()
            FlutterMediaSessionPlugin.instance?.sendAction("stop")
            stopSelf()
            super.onTaskRemoved(rootIntent)
            return
        }
        val player = mediaSession?.player
        if (player == null || !player.playWhenReady || player.mediaItemCount == 0) {
            stopSelf()
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        instance = null
        if (isReceiverRegistered) {
            unregisterReceiver(noisyReceiver)
            isReceiverRegistered = false
        }
        abandonAudioFocus()
        releasePlaybackLocks()
        mediaSession?.let {
            removeSession(it)
            player.release()
            it.release()
            mediaSession = null
        }
        MediaButtonRoutingCompat.onSessionDestroy()
        super.onDestroy()
    }

    /**
     * Deactivates the media session service: stops foreground, removes notification,
     * releases media session and player, and terminates the service.
     */
    fun deactivate() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        if (isReceiverRegistered) {
            try {
                unregisterReceiver(noisyReceiver)
            } catch (e: Exception) {
                android.util.Log.w("FlutterMediaSession", "Failed to unregister noisyReceiver", e)
            }
            isReceiverRegistered = false
        }
        abandonAudioFocus()
        releasePlaybackLocks()

        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.R) {
            MediaButtonRoutingCompat.teardownLegacyRouting(mediaSession)
        } else {
            MediaButtonRoutingCompat.onSessionDestroy()
        }
        try {
            (getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager)?.cancelAll()
        } catch (_: Exception) {}

        mediaSession?.let {
            removeSession(it)
            player.release()
            it.release()
            mediaSession = null
        }
        instance = null
        stopSelf()
    }

    /**
     * Updates the media metadata displayed in the system controls.
     */
    fun updateMetadata(title: String?, artist: String?, album: String?, artworkUri: String?, durationMs: Long) {
        player.updateMetadata(title, artist, album, artworkUri, durationMs)
    }

    /**
     * Updates the playback state (status, position, speed) in the system controls.
     */
    fun updatePlaybackState(status: String, positionMs: Long, speed: Float, bufferedPositionMs: Long, repeatMode: Int, shuffleModeEnabled: Boolean) {
        player.updatePlaybackState(status, positionMs, speed, bufferedPositionMs, repeatMode, shuffleModeEnabled)
    }

    /**
     * Whether the opt-in background keep-alive window is active. While true the
     * service must stay a *foreground* service even when playback is paused:
     * on Android 12+ a cached (non-foreground) process is frozen by the
     * cached-apps freezer regardless of held wake locks — the freezer disables
     * a frozen app's wake locks, Dart timers stop, the cast heartbeat stops,
     * and the receiver aborts the control socket (observed as
     * "SocketException: Software caused connection abort, errno = 103" on
     * resume). See [onUpdateNotification].
     */
    private var backgroundKeepAliveEnabled = false

    /**
     * Media3 demotes the service from the foreground whenever the player is
     * not actively playing (`startInForegroundRequired == false`, e.g. the
     * user paused the cast from the TV remote). Forcing the flag while the
     * keep-alive window is active keeps the process exempt from the
     * cached-apps freezer, which is what actually keeps a paused cast's
     * control socket alive — the wake/Wi-Fi locks alone cannot survive a
     * process freeze.
     */
    override fun onUpdateNotification(session: MediaSession, startInForegroundRequired: Boolean) {
        super.onUpdateNotification(session, startInForegroundRequired || backgroundKeepAliveEnabled)
    }

    /**
     * Media3's own criterion for "playback needs a foreground service":
     * playing or about to play. Used to re-evaluate the foreground state when
     * the keep-alive window toggles, so disabling keep-alive while paused
     * demotes the service, but disabling it mid-playback does not.
     */
    private fun playbackRequiresForeground(): Boolean {
        val p = mediaSession?.player ?: return false
        return p.playWhenReady &&
            (p.playbackState == Player.STATE_READY || p.playbackState == Player.STATE_BUFFERING)
    }

    /**
     * Toggle the background keep-alive window (opt-in `setBackgroundKeepAlive`
     * API). While enabled we hold a partial wake lock + high-perf Wi-Fi lock
     * AND pin the service in the foreground (see [onUpdateNotification]) for
     * the whole window — NOT gated on play/pause — because a paused cast still
     * needs its control socket on the LAN kept alive.
     */
    fun applyBackgroundKeepAlive(enabled: Boolean) {
        backgroundKeepAliveEnabled = enabled
        if (enabled) acquirePlaybackLocks() else releasePlaybackLocks()
        // Re-evaluate the foreground state immediately: enabling while paused
        // must promote before the freezer can act; disabling must demote
        // unless playback itself still requires the foreground.
        mediaSession?.let { session ->
            try {
                onUpdateNotification(session, playbackRequiresForeground())
            } catch (e: Exception) {
                // Promotion can fail if Android denies a background
                // foreground-service (re)start; the locks are still held and
                // the next playback state change retries via media3.
                android.util.Log.w("FlutterMediaSession", "keep-alive foreground update failed", e)
            }
        }
    }

    /**
     * Parses custom actions list into a list of Media3 CommandButton objects and action names.
     */
    fun parseCustomLayout(actions: List<Any>?): Pair<List<androidx.media3.session.CommandButton>, List<String>> {
        val newCustomLayout = mutableListOf<androidx.media3.session.CommandButton>()
        val allActionNames = mutableListOf<String>()
        val seenActionNames = mutableSetOf<String>()

        if (actions != null) {
            for (action in actions) {
                if (action is String) {
                    allActionNames.add(action)
                } else if (action is Map<*, *>) {
                    val name = (action["name"] as? String)?.takeIf { it.isNotBlank() } ?: continue
                    if (seenActionNames.contains(name)) continue
                    seenActionNames.add(name)
                    allActionNames.add(name)
                    val customLabel = (action["customLabel"] as? String)?.takeIf { it.isNotBlank() }
                    val customIconResource = (action["customIconResource"] as? String)?.takeIf { it.isNotBlank() }
                    
                    if (customLabel == null || customIconResource == null) {
                        continue
                    }
                    
                    if (!customIconResource.matches(Regex("^[a-z0-9_]+$"))) {
                        android.util.Log.w("FlutterMediaSession", "Invalid resource name format: $customIconResource")
                        continue
                    }

                    @Suppress("UNCHECKED_CAST")
                    val customExtras = action["customExtras"] as? Map<String, Any>

                    val extrasBundle = Bundle()
                    
                    if (customExtras != null && customExtras.size > 50) {
                        android.util.Log.w("FlutterMediaSession", "customExtras exceeds size limit")
                        continue
                    }

                    customExtras?.forEach { (key, value) ->
                        if (!key.matches(Regex("^[a-zA-Z0-9_]+$"))) {
                            android.util.Log.w("FlutterMediaSession", "Invalid extra key format: $key")
                            return@forEach
                        }
                        when (value) {
                            is String -> {
                                if (value.length > 1000) return@forEach
                                extrasBundle.putString(key, value)
                            }
                            is Int -> extrasBundle.putInt(key, value)
                            is Boolean -> extrasBundle.putBoolean(key, value)
                            is Double -> extrasBundle.putDouble(key, value)
                            is Float -> extrasBundle.putFloat(key, value)
                        }
                    }

                    var iconResId = resources.getIdentifier(customIconResource, "drawable", packageName)
                    if (iconResId == 0 && applicationContext != null && applicationContext.packageName != packageName) {
                        iconResId = resources.getIdentifier(customIconResource, "drawable", applicationContext.packageName)
                    }
                    if (iconResId == 0) {
                        iconResId = resources.getIdentifier(customIconResource, "mipmap", packageName)
                    }

                    if (iconResId != 0) {
                        try {
                            val sessionCommand = androidx.media3.session.SessionCommand(name, extrasBundle)
                            val button = androidx.media3.session.CommandButton.Builder()
                                .setSessionCommand(sessionCommand)
                                .setIconResId(iconResId)
                                .setDisplayName(customLabel)
                                .setEnabled(true)
                                .build()
                            newCustomLayout.add(button)
                        } catch (e: Exception) {
                            android.util.Log.e("FlutterMediaSession", "Failed to create custom action '$name'", e)
                        }
                    } else {
                        android.util.Log.w("FlutterMediaSession", "Custom action icon resource '$customIconResource' not found in package '$packageName' for action '$name'. Action will be ignored.")
                    }
                }
            }
        }
        return Pair(newCustomLayout, allActionNames)
    }

    /**
     * Updates the customized action slot layout for system media controls.
     */
    fun setActionLayout(layoutData: Map<String, Any?>?) {
        if (layoutData == null) {
            activeActionSlotNames = null
            activeCompactIndices = null
            currentActionSlots = null
        } else {
            @Suppress("UNCHECKED_CAST")
            val slots = layoutData["slots"] as? List<Any>
            @Suppress("UNCHECKED_CAST")
            val compactIndices = layoutData["compactIndices"] as? List<Int>

            activeCompactIndices = compactIndices
            currentActionSlots = slots

            val slotNames = mutableListOf<String>()
            if (slots != null) {
                for (item in slots) {
                    if (item is String) {
                        slotNames.add(item)
                    } else if (item is Map<*, *>) {
                        (item["name"] as? String)?.takeIf { it.isNotBlank() }?.let { slotNames.add(it) }
                    }
                }
            }
            activeActionSlotNames = slotNames
        }

        applyActionsAndLayout()
    }

    /**
     * Updates the set of media actions available in the system controls.
     */
    fun updateAvailableActions(actions: List<Any>?) {
        currentAvailableActions = actions
        applyActionsAndLayout()
    }

    private fun applyActionsAndLayout() {
        val layoutSource = currentActionSlots ?: currentAvailableActions
        val (newCustomLayout, _) = parseCustomLayout(layoutSource)
        customLayout = newCustomLayout

        val combinedActionNames = mutableSetOf<String>()
        currentAvailableActions?.forEach { action ->
            if (action is String) {
                combinedActionNames.add(action)
            } else if (action is Map<*, *>) {
                (action["name"] as? String)?.takeIf { it.isNotBlank() }?.let { combinedActionNames.add(it) }
            }
        }
        currentActionSlots?.forEach { action ->
            if (action is String) {
                combinedActionNames.add(action)
            } else if (action is Map<*, *>) {
                (action["name"] as? String)?.takeIf { it.isNotBlank() }?.let { combinedActionNames.add(it) }
            }
        }

        val actionNamesList = if (currentAvailableActions == null && currentActionSlots == null) {
            null
        } else {
            combinedActionNames.toList()
        }
        player.updateAvailableActions(actionNamesList)

        // Notify all controllers (including legacy controllers) about the new custom layout and updated commands
        mediaSession?.let { session ->
            session.setCustomLayout(customLayout)
            val updatedPlayerCommands = player.availableCommands

            val allControllers = mutableSetOf<MediaSession.ControllerInfo>()
            allControllers.addAll(baseControllerCommands.keys)
            allControllers.addAll(session.connectedControllers)

            for (controller in allControllers) {
                val baseCommands = baseControllerCommands[controller]
                val sessionCommandsBuilder = (baseCommands?.first ?: MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS).buildUpon()
                for (button in customLayout) {
                    button.sessionCommand?.let { sessionCommandsBuilder.add(it) }
                }
                session.setAvailableCommands(controller, sessionCommandsBuilder.build(), updatedPlayerCommands)
                session.setCustomLayout(controller, customLayout)
            }
        }
    }

    /**
     * Callback handler for MediaSession events, and for the media library once the app opts in.
     */
    inner class CustomMediaSessionCallback : MediaLibrarySession.Callback {
        /** The app's Flutter side is running and has turned its library on. */
        private val libraryEnabled: Boolean
            get() = FlutterMediaSessionPlugin.instance?.mediaLibraryEnabled == true

        /**
         * The app offers a library: turned on now, or (after a cold start, before the app's Flutter
         * side runs) the last time it said. Browsers then get the root and an empty list instead of
         * a refusal, so they stay subscribed and reload when the app starts and turns it on.
         */
        private val libraryOffered: Boolean
            get() = libraryEnabled || MediaLibraryPrefs.saved(applicationContext)

        override fun onGetLibraryRoot(
            session: MediaLibrarySession,
            browser: MediaSession.ControllerInfo,
            params: MediaLibraryService.LibraryParams?
        ): ListenableFuture<LibraryResult<MediaItem>> {
            if (!libraryOffered) return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_NOT_SUPPORTED))
            // Not starting the app here: browsers ask every media app for its root when they connect
            // (Android Auto fills its launcher). The app starts when its library is opened or it is asked to play.
            return Futures.immediateFuture(LibraryResult.ofItem(LibraryItemData.root.toMediaItem(), params))
        }

        override fun onGetChildren(
            session: MediaLibrarySession,
            browser: MediaSession.ControllerInfo,
            parentId: String,
            page: Int,
            pageSize: Int,
            params: MediaLibraryService.LibraryParams?
        ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> {
            val plugin = FlutterMediaSessionPlugin.instance
            if (!libraryOffered) return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_NOT_SUPPORTED))
            val future = com.google.common.util.concurrent.SettableFuture.create<LibraryResult<ImmutableList<MediaItem>>>()
            if (!libraryEnabled || plugin == null) {
                // Offered but the app's Flutter side isn't running yet (a cold start). With the shared
                // engine it is started and the request answered once the app turns its library on;
                // otherwise (or if that takes too long) an empty list, and the browser is told to load
                // again when the app starts.
                if (!FlutterMediaSessionEngine.startForService(applicationContext)) {
                    return Futures.immediateFuture(LibraryResult.ofItemList(ImmutableList.of(), params))
                }
                val handler = android.os.Handler(mainLooper)
                lateinit var answer: () -> Unit
                val giveUp = Runnable {
                    waitingForLibrary.remove(answer)
                    future.set(LibraryResult.ofItemList(ImmutableList.of(), params))
                }
                answer = {
                    handler.removeCallbacks(giveUp)
                    future.setFuture(onGetChildren(session, browser, parentId, page, pageSize, params))
                }
                waitingForLibrary.add(answer)
                handler.postDelayed(giveUp, coldStartWaitMs)
                return future
            }
            plugin.requestLibraryChildren(parentId) { items ->
                if (items == null) {
                    future.set(LibraryResult.ofError(LibraryResult.RESULT_ERROR_UNKNOWN))
                } else {
                    items.forEach { libraryItems[it.id] = it }
                    // Paging is the browser's: hand out the requested slice.
                    val from = (page.coerceAtLeast(0).toLong() * pageSize).coerceAtMost(items.size.toLong()).toInt()
                    val to = if (pageSize <= 0) items.size else (from + pageSize).coerceAtMost(items.size)
                    future.set(LibraryResult.ofItemList(ImmutableList.copyOf(items.subList(from, to).map { it.toMediaItem() }), params))
                }
            }
            return future
        }

        override fun onGetItem(
            session: MediaLibrarySession,
            browser: MediaSession.ControllerInfo,
            mediaId: String
        ): ListenableFuture<LibraryResult<MediaItem>> {
            if (!libraryEnabled) return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_NOT_SUPPORTED))
            if (mediaId == LibraryItemData.ROOT_ID) return Futures.immediateFuture(LibraryResult.ofItem(LibraryItemData.root.toMediaItem(), null))
            val item = libraryItems[mediaId] ?: return Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
            return Futures.immediateFuture(LibraryResult.ofItem(item.toMediaItem(), null))
        }

        /**
         * A browser asks to play something: an item picked from the library (its media id), or a
         * voice request ("play X on <app>", its search query). Both go to the Dart side as actions;
         * the app starts playback and updates the session as usual.
         */
        override fun onSetMediaItems(
            mediaSession: MediaSession,
            controller: MediaSession.ControllerInfo,
            mediaItems: MutableList<MediaItem>,
            startIndex: Int,
            startPositionMs: Long
        ): ListenableFuture<MediaSession.MediaItemsWithStartPosition> {
            // Accepted as they are; the player passes them on to the app (ForwardingPlayer.handleSetMediaItems).
            return Futures.immediateFuture(MediaSession.MediaItemsWithStartPosition(mediaItems, startIndex, startPositionMs))
        }

        override fun onAddMediaItems(
            mediaSession: MediaSession,
            controller: MediaSession.ControllerInfo,
            mediaItems: MutableList<MediaItem>
        ): ListenableFuture<MutableList<MediaItem>> {
            return Futures.immediateFuture(mediaItems)
        }

        /**
         * A system controller (Android Auto on connect, Bluetooth, the system's resume card) asks to
         * play while nothing is loaded. Resumes the item the app saved with `setResumptionItem`, at
         * its position; without one, declines, so nothing starts on its own.
         */
        override fun onPlaybackResumption(
            mediaSession: MediaSession,
            controller: MediaSession.ControllerInfo
        ): ListenableFuture<MediaSession.MediaItemsWithStartPosition> {
            val (item, positionMs) = MediaLibraryPrefs.resumption(this@FlutterMediaSessionService)
                ?: return Futures.immediateFailedFuture(UnsupportedOperationException("Nothing to resume"))
            val resumed = item.toMediaItem().buildUpon()
                .setRequestMetadata(
                    MediaItem.RequestMetadata.Builder()
                        .setExtras(android.os.Bundle().apply { putBoolean(MediaLibraryPrefs.RESUMED_EXTRA, true) })
                        .build()
                )
                .build()
            return Futures.immediateFuture(MediaSession.MediaItemsWithStartPosition(listOf(resumed), 0, positionMs))
        }

        override fun onConnect(
            session: MediaSession,
            controller: MediaSession.ControllerInfo
        ): MediaSession.ConnectionResult {
            val connectionResult = super.onConnect(session, controller)
            
            // Store the default commands for this controller so we can append custom commands to them later dynamically
            baseControllerCommands[controller] = Pair(connectionResult.availableSessionCommands, connectionResult.availablePlayerCommands)
            
            val sessionCommandsBuilder = connectionResult.availableSessionCommands.buildUpon()
            for (button in customLayout) {
                button.sessionCommand?.let { sessionCommandsBuilder.add(it) }
            }
            
            return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
                .setAvailableSessionCommands(sessionCommandsBuilder.build())
                .setAvailablePlayerCommands(session.player.availableCommands)
                .setCustomLayout(customLayout)
                .build()
        }

        override fun onDisconnected(session: MediaSession, controller: MediaSession.ControllerInfo) {
            baseControllerCommands.remove(controller)
            super.onDisconnected(session, controller)
        }

        override fun onPostConnect(session: MediaSession, controller: MediaSession.ControllerInfo) {
            session.setCustomLayout(controller, customLayout)
        }

        override fun onCustomCommand(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
            customCommand: androidx.media3.session.SessionCommand,
            args: Bundle
        ): ListenableFuture<androidx.media3.session.SessionResult> {
            val actionName = customCommand.customAction
            if (actionName.isNotEmpty()) {
                val extrasMap = mutableMapOf<String, Any>()
                for (key in customCommand.customExtras.keySet()) {
                    customCommand.customExtras.get(key)?.let { extrasMap[key] = it }
                }
                
                if (extrasMap.isEmpty()) {
                    FlutterMediaSessionPlugin.instance?.sendAction(actionName)
                } else {
                    FlutterMediaSessionPlugin.instance?.sendAction(actionName, extrasMap)
                }
                return Futures.immediateFuture(androidx.media3.session.SessionResult(androidx.media3.session.SessionResult.RESULT_SUCCESS))
            }
            return super.onCustomCommand(session, controller, customCommand, args)
        }

        override fun onMediaButtonEvent(
            session: MediaSession,
            controllerInfo: MediaSession.ControllerInfo,
            intent: Intent
        ): Boolean {
            val keyEvent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, android.view.KeyEvent::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT) as? android.view.KeyEvent
            }
            if (keyEvent != null) {
                if (handleMediaKeyEvent(keyEvent)) {
                    return true
                }
            }
            return super.onMediaButtonEvent(session, controllerInfo, intent)
        }
    }

    internal fun handleMediaKeyEvent(keyEvent: android.view.KeyEvent): Boolean {
        android.util.Log.i("FlutterMediaSession", "handleMediaKeyEvent: action=${keyEvent.action}, keyCode=${keyEvent.keyCode}")
        if (keyEvent.action == android.view.KeyEvent.ACTION_DOWN) {
            when (keyEvent.keyCode) {
                android.view.KeyEvent.KEYCODE_MEDIA_PLAY -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("play")
                    return true
                }
                android.view.KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("pause")
                    return true
                }
                android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                android.view.KeyEvent.KEYCODE_HEADSETHOOK -> {
                    val action = if (player.isCurrentlyPlaying()) "pause" else "play"
                    FlutterMediaSessionPlugin.instance?.sendAction(action)
                    return true
                }
                android.view.KeyEvent.KEYCODE_MEDIA_NEXT,
                android.view.KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("skipToNext")
                    return true
                }
                android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS,
                android.view.KeyEvent.KEYCODE_MEDIA_REWIND -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("skipToPrevious")
                    return true
                }
                android.view.KeyEvent.KEYCODE_MEDIA_STOP -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("stop")
                    return true
                }
            }
        } else if (keyEvent.action == android.view.KeyEvent.ACTION_UP) {
            // Consume ACTION_UP for handled keys so default media receivers don't double trigger
            when (keyEvent.keyCode) {
                android.view.KeyEvent.KEYCODE_MEDIA_PLAY,
                android.view.KeyEvent.KEYCODE_MEDIA_PAUSE,
                android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                android.view.KeyEvent.KEYCODE_HEADSETHOOK,
                android.view.KeyEvent.KEYCODE_MEDIA_NEXT,
                android.view.KeyEvent.KEYCODE_MEDIA_FAST_FORWARD,
                android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS,
                android.view.KeyEvent.KEYCODE_MEDIA_REWIND,
                android.view.KeyEvent.KEYCODE_MEDIA_STOP -> return true
            }
        }
        return false
    }

    /**
     * Custom player implementation that forwards state changes to Media3 and commands to Flutter.
     */
    inner class ForwardingPlayer : androidx.media3.common.SimpleBasePlayer(mainLooper) {
        private var currentMetadata: MediaMetadata = MediaMetadata.EMPTY
        private var playbackStatus: String = "paused"

        /** Whether the app has provided metadata or playback state. */
        private var loaded = false
        private var clearedOnTaskRemoval = false

        /** Clears the loaded state (e.g. when the app task is swiped away) so future play requests use resumption. */
        fun clearLoaded() {
            loaded = false
            clearedOnTaskRemoval = true
            playbackStatus = "idle"
            lastPositionMs = 0
            invalidateState()
        }


        /** Outer-class accessor — `playbackStatus` is private to this inner
         *  class so [FlutterMediaSessionService.onHandlesInterruptionsChanged]
         *  cannot read the field directly. */
        fun isCurrentlyPlaying(): Boolean = playbackStatus == "playing"
        private var lastPositionMs: Long = 0
        private var lastPositionUpdateTimeMs: Long = android.os.SystemClock.elapsedRealtime()
        private var speed: Float = 1.0f
        private var bufferedPositionMs: Long = 0
        private var durationMs: Long = C.TIME_UNSET
        private var repeatMode: Int = Player.REPEAT_MODE_OFF
        private var availableActions: List<String>? = null

        /**
         * Updates the internal metadata state and triggers a state invalidation.
         */
        fun updateMetadata(title: String?, artist: String?, album: String?, artworkUri: String?, durationMs: Long) {
            loaded = true
            clearedOnTaskRemoval = false
            currentMetadata = MediaMetadata.Builder()
                .setTitle(title)
                .setDisplayTitle(title)
                .setArtist(artist)
                .setSubtitle(artist)
                .setAlbumTitle(album)
                .setAlbumArtist(artist)
                .setArtworkUri(artworkUri?.let { android.net.Uri.parse(it) })
                .build()
            this.durationMs = if (durationMs > 0) durationMs else C.TIME_UNSET
            invalidateState()
        }

        /**
         * Updates which actions are available in the system controls.
         */
        fun updateAvailableActions(actions: List<String>?) {
            this.availableActions = actions
            invalidateState()
        }

        /** Refreshes the state and commands after a library, resumption, or audio focus setting changes. */
        fun refreshCommands() {
            invalidateState()
        }

        private var shuffleModeEnabled: Boolean = false

        /**
         * Updates the internal playback state and triggers a state invalidation.
         * Also manages the registration of the ACTION_AUDIO_BECOMING_NOISY receiver.
         */
        fun updatePlaybackState(status: String, positionMs: Long, speed: Float, bufferedPositionMs: Long, repeatMode: Int, shuffleModeEnabled: Boolean) {
            val isPlaying = status == "playing"
            
            loaded = true
            clearedOnTaskRemoval = false
            this.playbackStatus = status
            this.lastPositionMs = positionMs
            this.lastPositionUpdateTimeMs = android.os.SystemClock.elapsedRealtime()
            this.speed = speed
            this.bufferedPositionMs = bufferedPositionMs
            this.repeatMode = when (repeatMode) {
                1 -> Player.REPEAT_MODE_ALL  // 1 = all in Dart
                2 -> Player.REPEAT_MODE_ONE  // 2 = one in Dart
                else -> Player.REPEAT_MODE_OFF
            }
            this.shuffleModeEnabled = shuffleModeEnabled
            invalidateState()

            // Manage AudioBecomingNoisy receiver based on playback state
            if (isPlaying) {
                MediaButtonRoutingCompat.ensureAudioPlaybackRegistration()
            }
            if (isPlaying && !isReceiverRegistered) {
                registerReceiver(noisyReceiver, android.content.IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
                isReceiverRegistered = true
            } else if (!isPlaying && isReceiverRegistered) {
                unregisterReceiver(noisyReceiver)
                isReceiverRegistered = false
            }

            // Manage audio focus alongside the noisy receiver, but only if the
            // user opted in. By default we stay out of the focus race so apps
            // that already manage focus (audioplayers, just_audio) keep working.
            if (FlutterMediaSessionPlugin.instance?.handlesInterruptions == true) {
                if (isPlaying) {
                    requestAudioFocus()
                } else if (status != "buffering" && !resumeOnFocusGain) {
                    // Only abandon focus if we're not waiting to resume from a transient loss.
                    // Abandoning focus removes the app from the focus stack, which would
                    // prevent us from ever receiving AUDIOFOCUS_GAIN back.
                    abandonAudioFocus()
                }
            }
        }

        override fun getState(): State {
            val libraryEnabled = FlutterMediaSessionPlugin.instance?.mediaLibraryEnabled == true ||
                MediaLibraryPrefs.saved(this@FlutterMediaSessionService)
            val hasResumptionItem = MediaLibraryPrefs.hasResumptionItem(this@FlutterMediaSessionService)
            // Keep the legacy placeholder for apps that use only transport controls.
            val hasMediaItem = loaded || (!clearedOnTaskRemoval && !libraryEnabled && !hasResumptionItem)
            val playerState = if (!hasMediaItem) Player.STATE_IDLE else when (playbackStatus) {
                "playing", "paused" -> Player.STATE_READY
                "buffering" -> Player.STATE_BUFFERING
                "ended" -> Player.STATE_ENDED
                else -> Player.STATE_IDLE
            }
            val playWhenReady = loaded && (playbackStatus == "playing" || playbackStatus == "buffering")

            val commandsBuilder = Player.Commands.Builder()
            val actions = availableActions
            if (actions == null) {
                commandsBuilder.addAllCommands()
            } else {
                // Basic commands that don't belong to actions
                commandsBuilder.add(Player.COMMAND_GET_CURRENT_MEDIA_ITEM)
                commandsBuilder.add(Player.COMMAND_GET_METADATA)
                commandsBuilder.add(Player.COMMAND_GET_TIMELINE)
                
                if (actions.contains("play") || actions.contains("pause")) {
                    commandsBuilder.add(Player.COMMAND_PLAY_PAUSE)
                }
                if (actions.contains("stop")) {
                    commandsBuilder.add(Player.COMMAND_STOP)
                }
                if (actions.contains("seekTo")) {
                    commandsBuilder.add(Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM)
                    commandsBuilder.add(Player.COMMAND_SEEK_TO_MEDIA_ITEM)
                    commandsBuilder.add(Player.COMMAND_SEEK_TO_DEFAULT_POSITION)
                }
                if (actions.contains("skipToNext")) {
                    commandsBuilder.add(Player.COMMAND_SEEK_TO_NEXT)
                    commandsBuilder.add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
                }
                if (actions.contains("skipToPrevious")) {
                    commandsBuilder.add(Player.COMMAND_SEEK_TO_PREVIOUS)
                    commandsBuilder.add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
                }
                if (actions.contains("rewind")) {
                    commandsBuilder.add(Player.COMMAND_SEEK_BACK)
                }
                if (actions.contains("fastForward")) {
                    commandsBuilder.add(Player.COMMAND_SEEK_FORWARD)
                }
            }
            // With the media library on, browsers (Android Auto) ask to play an item by setting it,
            // and a resumed item is set the same way (also while the app is still starting).
            if (libraryEnabled || hasResumptionItem) {
                commandsBuilder.add(Player.COMMAND_SET_MEDIA_ITEM)
                commandsBuilder.add(Player.COMMAND_CHANGE_MEDIA_ITEMS)
                commandsBuilder.add(Player.COMMAND_PREPARE)
            }

            return State.Builder()
                .setAvailableCommands(commandsBuilder.build())
                .setPlayWhenReady(playWhenReady, Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
                .setPlaybackState(playerState)
                .setRepeatMode(repeatMode)
                .setShuffleModeEnabled(shuffleModeEnabled)
                .setCurrentMediaItemIndex(0)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(C.USAGE_MEDIA)
                        .setContentType(if (FlutterMediaSessionPlugin.instance?.pauseWhenDucked == true) C.AUDIO_CONTENT_TYPE_SPEECH else C.AUDIO_CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setPlaylist(if (!hasMediaItem) emptyList() else listOf(
                    MediaItemData.Builder("channel_0")
                        .setMediaItem(MediaItem.Builder().setMediaId("channel_0").setMediaMetadata(currentMetadata).build())
                        .setMediaMetadata(currentMetadata)
                        .setDurationUs(if (durationMs != C.TIME_UNSET) durationMs * 1000 else C.TIME_UNSET)
                        .build()
                ))
                .setContentPositionMs {
                    val position = if (playbackStatus == "playing") {
                        val elapsed = android.os.SystemClock.elapsedRealtime() - lastPositionUpdateTimeMs
                        lastPositionMs + (elapsed * speed).toLong()
                    } else {
                        lastPositionMs
                    }
                    if (durationMs != C.TIME_UNSET && position > durationMs) durationMs else position
                }
                .setContentBufferedPositionMs { bufferedPositionMs }
                .setPlaybackParameters(PlaybackParameters(speed))
                .build()
        }

        override fun handleSetPlayWhenReady(playWhenReady: Boolean): ListenableFuture<*> {
            FlutterMediaSessionPlugin.instance?.sendAction(if (playWhenReady) "play" else "pause")
            return Futures.immediateVoidFuture()
        }

        override fun handleSeek(mediaItemIndex: Int, positionMs: Long, @Player.Command seekCommand: Int): ListenableFuture<*> {
            when (seekCommand) {
                Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("skipToNext")
                }
                Player.COMMAND_SEEK_TO_PREVIOUS, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("skipToPrevious")
                }
                Player.COMMAND_SEEK_BACK -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("rewind")
                }
                Player.COMMAND_SEEK_FORWARD -> {
                    FlutterMediaSessionPlugin.instance?.sendAction("fastForward")
                }
                else -> {
                    if (availableActions == null || availableActions?.contains("seekTo") == true) {
                        // Update internal state immediately for better responsiveness
                        this.lastPositionMs = positionMs
                        this.lastPositionUpdateTimeMs = android.os.SystemClock.elapsedRealtime()
                        invalidateState()
                        FlutterMediaSessionPlugin.instance?.sendAction("seekTo", positionMs)
                    }
                }
            }
            return Futures.immediateVoidFuture()
        }

        override fun handleStop(): ListenableFuture<*> {
            FlutterMediaSessionPlugin.instance?.sendAction("stop")
            return Futures.immediateVoidFuture()
        }

        override fun handlePrepare(): ListenableFuture<*> {
            return Futures.immediateVoidFuture()
        }

        override fun handleRelease(): ListenableFuture<*> {
            return Futures.immediateVoidFuture()
        }

        override fun handleSetRepeatMode(repeatMode: Int): ListenableFuture<*> {
            FlutterMediaSessionPlugin.instance?.sendAction("repeat")
            return Futures.immediateVoidFuture()
        }

        override fun handleSetShuffleModeEnabled(shuffleModeEnabled: Boolean): ListenableFuture<*> {
            FlutterMediaSessionPlugin.instance?.sendAction("shuffle")
            return Futures.immediateVoidFuture()
        }

        /**
         * A browser set the item to play (the session callback already passed the request to Dart as
         * `playFromMediaId` / `playFromSearch`). The Dart side drives playback and pushes the
         * metadata, so the stand-in player keeps nothing.
         */
        /**
         * Items set on the player are play requests: a library pick (its media id), a voice request
         * (its search query) or a playback resumption (marked in its request extras, with the saved
         * position). Each goes to the app as one action; the app plays it and updates the session.
         * Controllers usually send `play` afterwards, which the app treats like any play.
         */
        override fun handleSetMediaItems(mediaItems: MutableList<MediaItem>, startIndex: Int, startPositionMs: Long): ListenableFuture<*> {
            mediaItems.getOrNull(startIndex.coerceAtLeast(0))?.let { playRequestFor(it, startPositionMs) }?.let(::sendPlayRequest)
            return Futures.immediateVoidFuture()
        }

        override fun handleAddMediaItems(index: Int, mediaItems: MutableList<MediaItem>): ListenableFuture<*> {
            mediaItems.firstOrNull()?.let { playRequestFor(it, C.TIME_UNSET) }?.let(::sendPlayRequest)
            return Futures.immediateVoidFuture()
        }
    }
}
