## 2.7.0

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

  * **Android**: Fixed Bluetooth media button routing on Android 12+ and One UI devices where hardware play/pause events could be misrouted to another app or ignored while the service was running.
  * **Android**: A session that ends no longer leaves a "resume" card in the notification shade when the app has no resumption item saved. Media3 offers System UI playback resumption whenever a `MediaButtonReceiver` is declared, so the plugin now keeps its receiver disabled until `setResumptionItem` saves an item.
  * **Android**: Restored the paused initial session state for apps without a media library or a saved resumption item. Calling `activate()` still exposes a paused session and a placeholder item before the first metadata or playback state update. Existing apps can keep their current activation flow.
  * **Linux**: Fixed MPRIS `Seek` and `SetPosition` commands delivering a `seekTo` action with a null `seekPosition` on the Dart side. The plugin now emits the seek target under the `args` key, matching the channel contract used by all other platforms.
  * **Core**: `onMediaAction` now reads `positionMs` as a fallback when `args` is absent in a `seekTo` event, ensuring forward compatibility with any plugin that emits the legacy key.

### Deprecations

  * **Core**: Legacy v2 methods provide analyzer migration hints. Use `bind` or `setActionHandler` for player integration, or `FlutterMediaSessionPlatform.instance` for direct updates and action streams.
  * **Core**: Use `activate()` for notification permission and `setAutoHandleInterruptions()` for interruption handling.

---

## 2.6.0

### Features

* **Linux**: Added native MPRIS 2 support via D-Bus (`org.mpris.MediaPlayer2`), enabling media controls in GNOME, KDE Plasma, Cinnamon, XFCE, and other desktop environments, as well as CLI tools such as `playerctl`.
* **Core**: Added `setAppId(String id, {String? displayName, String? iconPath})` as a unified cross-platform replacement for `setWindowsAppUserModelId`. On Windows it sets the AUMID; on Linux it sets the MPRIS `DesktopEntry` and `Identity`.

### Deprecations

* **Core**: `setWindowsAppUserModelId` is deprecated in favour of `setAppId`. It will be removed in `v4.0.0`. Migrate by renaming the call and removing the `Platform.isWindows` guard where appropriate.

---

## 2.5.1

### Bug Fixes
* **Android**:
  * Removed redundant `onStartCommand` media button handling in `FlutterMediaSessionService` to eliminate duplicate event dispatch and prevent state decoupling between the service notification and player callback.

## 2.5.0

### Improvements & Backports
* **v3 Improvements Backport**: Synchronized platform-level fixes and enhancements from v3 into the v2 support line, including Android Media3 button routing fixes for Android 12+, Windows SMTC async memory management refinements, and CI pipeline updates.
* **API Compatibility**: Retained all legacy v2 APIs in a deprecated state to maintain complete backward compatibility for existing v2 users.

## 2.4.2

### Bug Fixes
* **Example Application**: Added `<uses-permission android:name="android.permission.INTERNET" />` and `android:usesCleartextTraffic="true"` to `example/android/app/src/main/AndroidManifest.xml`.
* **Example Audio Sources**: Restored reliable public sample audio URLs (`soundhelix.com`) and cover images in `example/lib/main.dart`.
* **Changelog Cleanup**: Removed leftover merge conflict marker from documentation.

## 2.4.1

### Bug Fixes
* **Example Application**: Added `<uses-permission android:name="android.permission.INTERNET" />` and `android:usesCleartextTraffic="true"` to `example/android/app/src/main/AndroidManifest.xml`.
* **Example Audio Sources**: Restored reliable public sample audio URLs (`soundhelix.com`) and cover images in `example/lib/main.dart`.

## 2.4.0

This major release consolidates the modern **Adapter Pattern** API architecture, introduces off-device casting background keep-alive capabilities, resolves platform compiler warnings, and fully removes deprecated legacy direct-sync APIs from the main class interface.

### New Features & Improvements
* **Background Keep-Alive (`setBackgroundKeepAlive`)**: A new opt-in API that keeps backgrounded sessions alive whose audio is rendered **off-device** (e.g., Chromecast/DLNA control socket on the local network) to prevent the OS from tearing down connections. Off by default; uses the best primitive each platform offers:
  * **Android**: Partial wake lock (CPU) + high-performance Wi-Fi lock (radio), declaring `mediaPlayback|connectedDevice` with corresponding permissions.
  * **macOS**: `IOPMAssertion` to prevent idle system sleep.
  * **Windows**: `SetThreadExecutionState` to request system active state.
  * **Web**: Best-effort Screen Wake Lock.
  * **iOS**: No-op (depends on native audio playback).
  * Example app includes a toggle to demonstrate this feature.
* **Android Build Modernization**: Dynamically detects the Android Gradle Plugin (AGP) version to support both older KGP versions and the new Built-in Kotlin mechanism in AGP 9.0+, preventing compile errors and safeguarding JVM target configurations.
* **Darwin Enhancements**: Improved thread safety, resource management, and error handling in Apple's `MediaSessionManager`.

## 2.3.0
* **Perfect iOS Media Controls**:
  * Registered native `changeShuffleModeCommand` and `changeRepeatModeCommand` targets on iOS/macOS to seamlessly sync repeat and shuffle modes.
  * Added customizable skip intervals for rewind (backward) and fast-forward (forward) commands (`setSkipIntervals`).
* **Android Shuffle State Sync**:
  * Synchronized `shuffleModeEnabled` with Media3's `SimpleBasePlayer` state.
* **Example App Fixes**:
  * Fixed reload bug by resetting loaded URL when deactivating the media session.

## 2.2.0
* **Professional Adapter Architecture**: Introduced `MediaSessionAdapter` interface to completely decouple player implementations from system-level media session controls.
* **Copy-Ready Player Adapters**: Provided standalone, copy-ready adapter classes for `just_audio` and `media_kit` in `doc/adapters/` and the official wiki documentation, keeping the core package completely free of third-party player dependencies.
* **Lifecycle Modernization**: Clear lifecycle state management (`Idle` -> `Active` -> `Bound` -> `Unbound` -> `Deactivated`).
* **Naming Standardization**: Renamed `setHandlesInterruptions` to `setAutoHandleInterruptions` full-stack across platform interfaces, Android, Windows, and Dart layers for improved API clarity.
* **Windows SMTC Refinements**:
  * **Visual Flashing Fix**: Added metadata deduplication caching in C++ to prevent cover art/thumbnail flashing on progress/playback state changes.
  * **Shuffle/Repeat Sync Fix**: Implemented robust type parsing (`bool`, `int32_t`, `int64_t`) and synchronous feedback in WinRT callbacks to prevent button states from resetting or locking to "Closed" in the OS UI.
* **Darwin Package Manager Fix**: Updated Swift package configuration (`Package.swift`) to correctly declare the `FlutterFramework` dependency, resolving iOS/macOS compiler warnings.
* **Deprecations**: Marked legacy manual sync APIs (`updateMetadata`, `updatePlaybackState`, `updateAvailableActions`, `onMediaAction`) as deprecated. Scheduled for removal in `3.0.0`.



## 2.1.3
* **New Actions**: Added `MediaAction.shuffle` and `MediaAction.repeat` for native shuffle and repeat toggles.
* **Windows Improvements**: 
    * Enhanced artwork handling for local file paths (converting to `file://` URIs).
    * Improved timeline synchronization to prevent progress bar drift in system controls.
    * Added support for native Shuffle and Repeat buttons in the System Media Transport Controls (SMTC).
    * Added robust safety checks and error handling for SMTC updates.
* **Android Improvements**: Refined custom action rendering and fixed potential slider rendering issues.
* **Example App**: Modularized UI components and implemented a "ping-pong" player strategy for smoother track transitions on Windows.

## 2.1.2
* Fixed version number in README to match the actual release version

## 2.1.1
* Fixed version number in README to match the actual release version

## 2.1.0

* **Android Custom Media Actions**: Added support for adding custom buttons (like "Like", "Shuffle") to the system notification and lock screen controls via Media3.
    * Extended `MediaAction` to support custom labels and Android drawable resources.
    * Improved Android `MediaSessionService` to dynamically update custom layout commands.
    * **Security**: Implemented robust input validation and size-limited caching for custom action parameters and controller commands.
* **Audio Focus Management**: Added `setHandlesInterruptions(bool)` to opt-in to automatic audio focus handling on Android. This allows the plugin to automatically pause/resume playback during calls or other audio interruptions.
* **iOS & macOS Support**: Added full support for Darwin platforms using `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.
* **Windows Improvements**: 
    * Resolved the "Unknown Application" issue in system media controls using dynamic AppUserModelID (AUMID) registration and Start Menu shortcut creation.
    * Improved COM lifecycle management and path traversal security in Windows implementation.
* **Fixes & Improvements**:
    * **Android**: Exposed playback state via accessor for better integration with custom services (PR #16).
    * **Example**: Fixed a `Slider` rendering assertion failure when durations were zero or negative.
    * **Web**: Improved `updateAvailableActions` parity.
* Updated documentation and example app to demonstrate new platform features.

## 2.0.0

* Added `updateAvailableActions` API to dynamically toggle system media controls (Play, Pause, Skip, Seek, etc.).
* Improved Web Media Session playback buffering and synchronized seeking logic.
* Fixed Android and Windows media progress bar synchronization, with advanced position extrapolation.
* Enhanced debounced seeking strategy across all platforms.
* Improved documentation and fixed cross-platform link consistency.

## 1.0.0

* Initial release of `flutter_media_session`.
* Support for Android (Media3), Windows (SMTC), and Web (Media Session API).
* Synchronize track metadata (title, artist, album, artwork).
* Synchronize playback states (playing, paused, position, speed).
* Receive media actions (play, pause, next, previous) from system controls.