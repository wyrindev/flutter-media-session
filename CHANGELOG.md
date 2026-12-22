## Unreleased

### Bug Fixes

* **Core**: `setAppId` is now a no-op on platforms without app identity support (Android, iOS, macOS, Web) instead of throwing, matching its documentation.
* **Core**: `onMediaAction` subscriptions now share one native event channel subscription, so an adapter and an app listener (or several adapters) all receive actions on Android, iOS, macOS, Windows, and Linux.
* **Core**: `PlaybackState.fromJson` and `MediaMetadata.fromJson` no longer throw on missing or malformed fields.
* **Core**: Corrected the `setWindowsAppUserModelId` deprecation message to match the changelog (deprecated since 3.2.0, removed in 4.0.0).
* **Android**: Fixed an audio focus leak when toggling `pauseWhenDucked` while focus was held or transiently lost.
* **Android**: Notification rewind/fast-forward buttons now dispatch `MediaAction.rewind` / `MediaAction.fastForward` instead of `seekTo`.
* **Darwin**: `activate()` is idempotent; repeated calls no longer duplicate remote command targets or route change observers.
* **Darwin**: `setAutoHandleInterruptions` is a no-op instead of a `MissingPluginException`, `setSkipIntervals` and `setBackgroundKeepAlive` take effect even before `activate()`, and switching to an item without a duration clears the previous `MPMediaItemPropertyPlaybackDuration`.
* **Windows**: Timeline and position updates are kept in sync with wall-clock interpolation, and seeking is properly disabled (and snaps the SMTC timeline back) when `seekTo` is not available. Duration-only metadata changes update the timeline without re-running `DisplayUpdater`, clearing duration clears the timeline, and missing metadata fields clear previous values.
* **Windows**: `deactivate()` resets SMTC display/timeline state and releases background keep-alive.
* **Linux**: `repeatMode` is parsed from the integer payload and `LoopStatus`/`Shuffle` changes sync immediately on D-Bus `Properties.Set`, so MPRIS controls stay in lockstep with the player.
* **Linux**: `updateAvailableActions(null)` enables all supported actions as documented, `play` and `pause` are paired for `CanPlay`/`CanPause`, `buffering` keeps MPRIS `"Paused"` instead of dropping to `"Stopped"`, `Position` is interpolated smoothly, and `CanSeek` tracks `seekTo` and snaps optimistic sliders back via `Seeked` when disabled.
* **Linux**: Background keep-alive (screen saver inhibit) is released on `deactivate()`.
* **Linux**: MPRIS `Rate` and `Volume` are declared read-only (they were never settable), non-positive speeds fall back to `1.0`, and the rate range always contains the reported rate.
* **Web**: `deactivate()` clears metadata, position state, media session action handlers, and the screen wake lock. `buffering` keeps the media session paused instead of dropping to `'none'`, position state is clamped (or cleared immediately without a duration), wake locks can be re-acquired after browser visibility release, and artwork MIME types are derived from the URI.

## 3.3.1

### Bug Fixes

  * **Android**: Fixed Bluetooth media button routing on Android 12+ and One UI devices where hardware play/pause events could be misrouted to another app or ignored while the service was running.
  * **Android**: A session that ends no longer leaves a "resume" card in the notification shade when the app has no resumption item saved. Media3 offers System UI playback resumption whenever a `MediaButtonReceiver` is declared, so the plugin now keeps its receiver disabled until `setResumptionItem` saves an item.

## 3.3.0

### Features

  * **Android**: Added Android Auto support via `setMediaLibrary(getChildren: ...)`, which exposes a browsable library of `MediaLibraryItem`s. Call `setMediaLibrary()` without arguments to disable it. See the usage guide for the manifest declaration and cold start.
  * **Android**: Added `MediaAction.playFromMediaId` and `MediaAction.playFromSearch`, handled with `onPlayFromMediaId` and `onPlayFromSearch` in `setActionHandler`.
  * **Android**: Added `pauseWhenDucked` to `setAutoHandleInterruptions` to pause instead of duck during navigation prompts. Interruption-triggered pauses and resumes carry `MediaAction.isInterruption`.
  * **Android**: Added background start for apps using a shared Flutter engine (`FlutterMediaSessionActivity` or `FlutterMediaSessionFragmentActivity`) when Android Auto requests the library while the app is closed. Use `wasStartedInBackground()` to defer activation until playback is requested.
  * **Android**: Added `setResumptionItem` for playback resumption from Android Auto, Bluetooth, or the system resume card. The request arrives as `playFromMediaId` with `MediaAction.isResumption` and `MediaAction.startPosition`; it is declined when no item is saved.
  * **Android**: Added `FlutterMediaSessionService.EXTRA_OPENED_FROM_SESSION` to the intent that opens the app from the media notification.

### Improvements

  * **Android**: `FlutterMediaSessionService` is now a `MediaLibraryService`. Browsing requires an enabled media library.
  * **Android**: With the media library enabled or a resumption item saved, the session starts with an empty playlist. Until the app sends metadata or playback state, system controllers can request playback resumption.

### Bug Fixes

  * **Android**: Restored the paused initial session state for apps without a media library or a saved resumption item. Calling `activate()` still exposes a paused session and a placeholder item before the first metadata or playback state update. Existing apps can keep their current activation flow.

## 3.2.1

### Bug Fixes

  * **Linux**: Fixed MPRIS `Seek` and `SetPosition` commands delivering a `seekTo` action with a null `seekPosition` on the Dart side. The plugin now emits the seek target under the `args` key, matching the channel contract used by all other platforms.
  * **Core**: `onMediaAction` now reads `positionMs` as a fallback when `args` is absent in a `seekTo` event, ensuring forward compatibility with any plugin that emits the legacy key.

## 3.2.0

### Features

* **Linux**: Added native MPRIS 2 support via D-Bus (`org.mpris.MediaPlayer2`), enabling media controls in GNOME, KDE Plasma, Cinnamon, XFCE, and other desktop environments, as well as CLI tools such as `playerctl`.
* **Core**: Added `setAppId(String id, {String? displayName, String? iconPath})` as a unified cross-platform replacement for `setWindowsAppUserModelId`. On Windows it sets the AUMID; on Linux it sets the MPRIS `DesktopEntry` and `Identity`.

### Deprecations

* **Core**: `setWindowsAppUserModelId` is deprecated in favour of `setAppId`. It will be removed in `v4.0.0`. Migrate by renaming the call and removing the `Platform.isWindows` guard where appropriate.

## 3.1.0

### Features

* **Android**: Added `ActionSlotLayout` and `setActionLayout` to customize media notification button ordering and compact view slots.

### Improvements

* **Android**: Cleaned up duplicate media button and action registration logs.
* **Example**: Added action slot layout configuration in the settings panel.

### Bug Fixes

* **Android**: Fixed media notification momentarily disappearing during track changes by maintaining buffering state during track transitions instead of transitioning to idle.
* **Web**: Fixed media card pause action not updating playback status and button to play by ensuring both play and pause handlers remain registered when either action is available.
* **Windows**: Fixed SMTC play/pause state desynchronization by enabling both play and pause controls when either action is available and applying immediate status updates on transport control clicks.
* **Core**: Included both `MediaAction.play` and `MediaAction.pause` in `ActionSlotLayout.allActions` when either action is present in slots.
* **Core**: Made `setActionLayout` a safe no-op on non-Android platforms, preventing slot layouts from overwriting previously configured available actions.
* **Darwin**: Ensured both play and pause commands are enabled in `MPRemoteCommandCenter` when either action is available.

## 3.0.9

### Bug Fixes

* **Android**: Removed redundant `onStartCommand` media button handling in `FlutterMediaSessionService` to eliminate duplicate event dispatch and prevent state desynchronization between the service notification and player callback.

## 3.0.8

### Improvements

* Added library documentation comments and explicit constructor documentation across public API elements.
* Fixed unresolved doc references and refined comment formatting for pub.dev analysis.

## 3.0.7

### Bug Fixes

* **Android**: Cleaned up legacy media button routing and explicitly canceled notifications on deactivation to ensure complete dismissal.

## 3.0.6

### Bug Fixes

* **Android**:
  * Added `MediaButtonRoutingCompat` audio track hook to ensure OS hardware media button dispatch routes to the active session UID.
  * Enhanced `MediaButtonReceiver` and `FlutterMediaSessionService` foreground lifecycle and media button event routing.
  * Added consumer ProGuard rules (`consumer-rules.pro`) for Android media button compatibility classes.

## 3.0.5

### Bug Fixes

* **Android**:
  * Registered explicit `MediaButtonReceiver` `PendingIntent` onto legacy `SessionCompat` to ensure hardware media buttons are routed to the session.
  * Started `FlutterMediaSessionService` via `ContextCompat.startForegroundService` to keep background media controls reliable.
* **Windows**:
  * Fixed an Access Violation crash (`0xc0000005`) in `updateMetadata` when using local artwork paths with `seekTo` enabled by passing variables as by-value coroutine parameters.
  * Handled `Stop`, `FastForward`, and `Rewind` button events in SMTC `ButtonPressed` callbacks.

### Improvements

* **Example**:
  * Displayed application version in the AppBar using `package_info_plus`.
  * Added `stop` action handling and simplified platform-specific settings.

## 3.0.4

### Bug Fixes

* **Android**:
  * Fixed lingering notifications and zombie media controls on deactivation, and ensured state recovery upon re-activation.
  * Directly intercepted and dispatched `ACTION_DOWN` media button events (play, pause, next, previous, stop) to Flutter in `onMediaButtonEvent`.
  * Automatically deactivated and released media session resources when the Flutter engine detaches.
* **Example**: Re-bound adapter on activation and auto-resumed playback after `seekTo`.

## 3.0.3

### Bug Fixes

* **Android**: Fixed hardware media button interactions by updating `MediaButtonReceiver` to Media3 (`androidx.media3.session.MediaButtonReceiver`), adding `android.intent.action.MEDIA_BUTTON` to the service intent-filter, and overriding `onMediaButtonEvent` in `CustomMediaSessionCallback`.

### Improvements

* Re-exported `flutter_media_session_platform_interface.dart` directly from `flutter_media_session.dart`, allowing custom `MediaSessionAdapter` implementations with a single import.
* Updated `example/README.md` and `doc/usage.md` snippets to align with 3.x adapter patterns and removed deprecated 2.x API references.

## 3.0.2

### Bug Fixes

* **Android**:
  * Fixed missing custom buttons (e.g., Shuffle, Repeat) in release builds by adding resource shrinking keep rules (`keep.xml`) and enhancing drawable resource resolution.
  * Synchronized updated player commands dynamically to active system controllers in `updateAvailableActions`, enabling immediate seek bar updates when toggling `seekTo`.
  * Ignored system seek gestures in `handleSeek` when `MediaAction.seekTo` is disabled.
  * Fixed an issue where background keep-alive (`setBackgroundKeepAlive`) could disconnect when playback was paused on Android 12+ (e.g., while casting to a TV).

## 3.0.1

### Bug Fixes

* **Example**:
  * Added `<uses-permission android:name="android.permission.INTERNET" />` and `android:usesCleartextTraffic="true"` to `example/android/app/src/main/AndroidManifest.xml`.
  * Restored reliable public sample audio URLs (`soundhelix.com`) and cover images in `example/lib/main.dart`.

## 3.0.0

### Features

* **Background Keep-Alive (`setBackgroundKeepAlive`)**: Added an opt-in API that keeps backgrounded sessions alive when audio is rendered off-device (e.g., Chromecast/DLNA). Off by default; uses the best available primitive per platform:
  * **Android**: Partial wake lock (CPU) + high-performance Wi-Fi lock (radio), under `mediaPlayback|connectedDevice` foreground service type.
  * **macOS**: `IOPMAssertion` to prevent idle system sleep.
  * **Windows**: `SetThreadExecutionState` to prevent system sleep.
  * **Web**: Best-effort Screen Wake Lock.
  * **iOS**: No-op (depends on native audio playback).
* **Android**: Added dynamic Android Gradle Plugin (AGP) version detection to support both older KGP versions and the new built-in Kotlin mechanism in AGP 9.0+, preventing compile errors and JVM target mismatches.
* **Darwin**: Improved thread safety, resource management, and error handling in `MediaSessionManager`.
* **iOS / macOS**: Added repeat/shuffle synchronization via `changeShuffleModeCommand` / `changeRepeatModeCommand`.
* Added customizable skip intervals (`setSkipIntervals`).
* **Android**: Synchronized `shuffleModeEnabled` with Media3's `SimpleBasePlayer` state.

### Breaking Changes

* Removed deprecated legacy direct-sync APIs from the public `FlutterMediaSession` class: `updateMetadata`, `updatePlaybackState`, `updateAvailableActions`, `onMediaAction`, and `requestNotificationPermission`. Use `FlutterMediaSessionPlatform.instance` for direct manual updates.
* Removed deprecated `setHandlesInterruptions` in favor of `setAutoHandleInterruptions`.
* Refactored `JustAudioMediaSessionAdapter` and `MediaKitMediaSessionAdapter` to update state directly via `FlutterMediaSessionPlatform.instance`.

### Bug Fixes

* **Example**: Fixed a reload bug by resetting the loaded URL when deactivating the media session.

## 2.3.0

### Features

* **iOS / macOS**: Registered native `changeShuffleModeCommand` and `changeRepeatModeCommand` to sync repeat and shuffle modes.
* **iOS / macOS**: Added customizable skip intervals for rewind and fast-forward commands (`setSkipIntervals`).
* **Android**: Synchronized `shuffleModeEnabled` with Media3's `SimpleBasePlayer` state.

### Bug Fixes

* **Example**: Fixed a reload bug by resetting the loaded URL when deactivating the media session.

## 2.2.0

### Features

* Introduced `MediaSessionAdapter` interface to decouple player implementations from media session controls.
* Provided copy-ready adapter classes for `just_audio` and `media_kit` in `doc/adapters/` and the wiki, keeping the core package free of third-party player dependencies.
* Added lifecycle state management: `Idle` → `Active` → `Bound` → `Unbound` → `Deactivated`.

### Improvements

* **API**: Renamed `setHandlesInterruptions` to `setAutoHandleInterruptions` across platform interfaces, Android, Windows, and Dart layers.
* **Windows**:
  * Added metadata deduplication caching in C++ to prevent cover art flashing on state changes.
  * Fixed shuffle/repeat button states resetting or locking to "Closed" in the OS UI via robust type parsing and synchronous WinRT callback feedback.
* **Darwin**: Updated `Package.swift` to correctly declare the `FlutterFramework` dependency, resolving iOS/macOS compiler warnings.

### Deprecations

* Marked legacy manual sync APIs as deprecated (`updateMetadata`, `updatePlaybackState`, `updateAvailableActions`, `onMediaAction`). Scheduled for removal in `3.0.0`.

## 2.1.3

### Features

* Added `MediaAction.shuffle` and `MediaAction.repeat` for native shuffle and repeat toggles.

### Improvements

* **Windows**:
  * Enhanced artwork handling for local file paths (converting to `file://` URIs).
  * Improved timeline synchronization to prevent progress bar drift in system controls.
  * Added native Shuffle and Repeat button support in SMTC.
  * Added safety checks and error handling for SMTC updates.
* **Android**: Refined custom action rendering and fixed potential slider rendering issues.
* **Example**: Modularized UI components and implemented a "ping-pong" player strategy for smoother track transitions on Windows.

## 2.1.2

### Bug Fixes

* Fixed version number in README.

## 2.1.1

### Bug Fixes

* Fixed version number in README.

## 2.1.0

### Features

* **Android**: Added support for custom notification buttons (e.g., Like, Shuffle) via Media3.
  * Extended `MediaAction` with custom labels and Android drawable resources.
  * `MediaSessionService` now dynamically updates custom layout commands.
  * Added input validation and size-limited caching for custom action parameters.
* **iOS / macOS**: Added support for `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.
* **Android**: Added `setHandlesInterruptions(bool)` for automatic audio focus handling during calls or interruptions.
* **Windows**: Resolved the "Unknown Application" display issue using dynamic AUMID registration and Start Menu shortcut creation.

### Bug Fixes

* **Android**: Exposed playback state via accessor for better integration with custom services (PR #16).
* **Windows**: Improved COM lifecycle management and path traversal handling.
* **Example**: Fixed a `Slider` rendering assertion failure when durations were zero or negative.
* **Web**: Improved `updateAvailableActions` parity.

### Improvements

* Updated documentation and example app to demonstrate new platform features.

## 2.0.0

### Features

* Added `updateAvailableActions` API to dynamically toggle system media controls (Play, Pause, Skip, Seek, etc.).

### Improvements

* Improved Web Media Session playback buffering and synchronized seeking logic.
* Enhanced debounced seeking strategy across all platforms.
* Improved documentation and fixed cross-platform link consistency.

### Bug Fixes

* Fixed Android and Windows media progress bar synchronization with advanced position extrapolation.

## 1.0.0

Initial release.

### Features

* Added support for Android (Media3), Windows (SMTC), and Web (Media Session API).
* Synchronized track metadata (title, artist, album, artwork).
* Synchronized playback states (playing, paused, position, speed).
* Added media action handling (play, pause, next, previous) from system controls.
