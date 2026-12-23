# AGENTS.md

Project-specific rules for modifying `flutter_media_session`.
Read the relevant sections before changing code. These rules define architectural contracts and platform constraints; do not infer that an undocumented behavior is safe to change.

## 1. Task Routing

Use this section to locate the constraints relevant to a change.

| Change area | Read |
|---|---|
| Public API, adapters, lifecycle, action routing | [Core API & Lifecycle](#2-core-api--lifecycle) |
| MethodChannel, cross-platform payloads, interruptions | [Cross-Platform Contracts](#3-cross-platform-contracts) |
| Android service, engine, media library, audio focus, media buttons | [Android](#4-android) |
| iOS / macOS shared implementation, audio session, artwork | [Darwin](#5-darwin-ios--macos) |
| Windows SMTC, threading, window lifecycle | [Windows](#6-windows) |
| Linux MPRIS, D-Bus, keep-alive | [Linux](#7-linux) |
| Browser Media Session API, seek, wake lock | [Web](#8-web) |
| Commit format and changelog structure | [Repository Conventions](#9-repository-conventions) |

When changing shared behavior, check both the core contract and every affected platform implementation.

## 2. Core API & Lifecycle

### Public API boundary

- `FlutterMediaSession` is a singleton facade. Keep its API limited to:
  - Lifecycle: `activate()` / `deactivate()`
  - Adapter binding: `bind()` / `unbind()`
  - Action routing: `setActionHandler()` / `clearActionHandler()`
  - Platform opt-ins & queries: `setActionLayout()`, `setAutoHandleInterruptions()`, `setBackgroundKeepAlive()`, `setMediaLibrary()`, `setResumptionItem()`, `setAppId()`, `setSkipIntervals()`, `wasStartedInBackground()` (plus deprecated `setWindowsAppUserModelId()`)
- State-pushing APIs belong **only** to `FlutterMediaSessionPlatform.instance`:
  - `updateMetadata()`
  - `updatePlaybackState()`
  - `updateAvailableActions()`
- Do not re-add state-pushing methods to `FlutterMediaSession`; they were removed from that facade in 3.0.0.

### Adapter binding

- **MUST** bind adapters through `session.bind(adapter)`. Never call `adapter.bind()` directly.
- `session.bind()` unbinds the previously bound adapter before binding the new one.
- `session.unbind()` cancels adapter subscriptions. It does **not** call `deactivate()` unless the adapter was constructed with `manageLifecycle: true`.

### Interruption configuration order

- **MUST** call `setPauseWhenDucked(enabled && pauseWhenDucked)` before `setAutoHandleInterruptions(enabled)` inside `FlutterMediaSession.setAutoHandleInterruptions(...)`.
- Reason: enabling interruption handling while playback is already active immediately requests Android audio focus. Android reads `pauseWhenDucked` to select `CONTENT_TYPE_SPEECH` vs `CONTENT_TYPE_MUSIC` and configure `willPauseWhenDucked`.

## 3. Cross-Platform Contracts

### Reverse MethodChannel: media library browsing

- `MethodChannelFlutterMediaSession.setMediaLibrary()` installs a `MethodCallHandler` on `methodChannel` to answer native-initiated `getMediaLibraryChildren` requests (Android Auto / Media3).
- **MUST NOT** replace or clear that handler elsewhere; doing so breaks Android Auto browsing.
- Passing `null` to `setMediaLibrary()` intentionally tears down the handler.

### Event channel subscription sharing

- `MethodChannelFlutterMediaSession.onMediaAction` caches one `EventChannel` subscription and exposes it as a broadcast stream. Flutter's `EventChannel.receiveBroadcastStream()` overwrites a single `BinaryMessenger` message-handler slot per channel name, and platform handlers hold a single event sink, so a second native subscription would starve the first listener across Android, Darwin, Windows and Linux.
- Do not create a new `receiveBroadcastStream()` subscription per getter call, and keep platform stream handlers tolerant of a single sink.

### App identity opt-in

- `setAppId` is implemented on Windows (AUMID) and Linux (MPRIS `DesktopEntry`/`Identity`) only. On Android, iOS, macOS and Web it must stay a no-op: `MethodChannelFlutterMediaSession` filters by target platform and `FlutterMediaSessionWeb` overrides it.

### Available-action payload filtering

- `MethodChannelFlutterMediaSession.updateAvailableActions()` sends `customLabel` and `customIconResource` only on Android.
- Non-Android platforms receive only the custom action `name`, because only Android renders custom action buttons.
- Preserve this platform-specific filtering when changing action serialization.

### Android notification permission failure

- On Android, `activate()` catches `PlatformException` from `requestNotificationPermission()` and continues activation.
- This is required for `FlutterMediaSessionEngine` background cold starts: there may be no `Activity` available to display a permission dialog.
- Do not make notification permission failure fatal to activation in this path.

## 4. Android

### Plugin-owned state and service startup

- The following state belongs to `FlutterMediaSessionPlugin`, **not** `FlutterMediaSessionService`, so it survives `deactivate()` and service restarts:
  - `handlesInterruptions`
  - `backgroundKeepAlive`
  - `pauseWhenDucked`
  - `mediaLibraryEnabled`
- Calls received before `Service.onCreate()` completes are buffered on the plugin:
  - `pendingMetadata`
  - `pendingPlaybackState`
  - `pendingAvailableActions`
  - `pendingActionLayout`
- `onServiceCreated()` flushes buffered state through `syncPendingData()`.
- Preserve this ownership and buffering behavior when changing service initialization.

### Empty playlist vs placeholder item

- If a media library or resumption item is configured, `ForwardingPlayer` exposes an **empty playlist** until metadata or playback state arrives. This allows Media3 to invoke `onPlaybackResumption`.
- For transport-controls-only apps, start with a **paused placeholder item** instead.
- Do not unify these paths: they serve different Media3 startup behavior.

### ResumptionReceiver / MediaButtonReceiver

- `MediaButtonReceiver` is disabled by default in `AndroidManifest.xml`.
- `setResumptionItem()` toggles it through `PackageManager.setComponentEnabledSetting` only while a resumption item is saved.
- Media3 treats an enabled `MediaButtonReceiver` as an unconditional promise that playback can resume. Leaving it enabled can make System UI retain a persistent resume card after the app closes.
- Component-enabled changes take effect from the **next session build**.

### Background FlutterEngine cold start

- Background engine startup requires:
  - `dev.wyrin.flutter_media_session.background_engine` enabled in the manifest.
  - `MainActivity` extending `FlutterMediaSessionActivity` or `FlutterMediaSessionFragmentActivity`.
- Android Auto can then cold-start `main()` without an `Activity`; `startedInBackground = true`.
- **MUST NOT** call `activate()` or start playback while `wasStartedInBackground() == true`, until a `playFromMediaId` or `playFromSearch` action arrives.
- Reason: early activation steals active-session focus from the app that is currently playing.
- `FlutterMediaSessionActivity` clears `startedInBackground` on attach and returns `shouldDestroyEngineWithHost() == false`; this keeps the service-owned engine alive when the UI closes.

### Foreground service type override

- The plugin manifest declares `mediaPlayback|connectedDevice`.
- If a consuming app removes `FOREGROUND_SERVICE_CONNECTED_DEVICE`, it must also override the `<service>` declaration with:
  - `tools:replace="android:foregroundServiceType"`
  - `android:foregroundServiceType="mediaPlayback"`
- Otherwise Android 14+ can throw `SecurityException`.

### Hardware media buttons and UID registration

- `MediaButtonRoutingCompat.ensureAudioPlaybackRegistration()` plays and pauses a silent `AudioTrack` once across **all** Android versions (including API 31+ / One UI) so Android audio policy registers the UID as an active media player for Bluetooth and hardware media button routing. Do not gate it to API <= 30.
- Additionally, for API <= 30 (`setupLegacyRouting` / `teardownLegacyRouting`), `MediaButtonRoutingCompat` requires:
  1. Reflection through `mImpl` -> `mSessionFwk` -> `mCallback` `Handler` to intercept `Intent.EXTRA_KEY_EVENT`.
  2. Keeping the required Media3 / support classes in `android/consumer-rules.pro`:
     - `androidx.media3.session.**`
     - `android.support.v4.media.session.**`
  3. During teardown, explicitly clearing `mSessionFwk.isActive = false` and calling `setMediaButtonReceiver(null)` so other apps can reclaim media buttons.

Do not remove any of these steps independently without validating both API 31+ Bluetooth routing and the legacy hardware-button path.

### Foreground key interception

- `FlutterMediaSessionPlugin` wraps the `Activity` `Window.Callback` while foregrounded.
- It intercepts `KEYCODE_MEDIA_*` and `KEYCODE_HEADSETHOOK`.
- It also forces `volumeControlStream = STREAM_MUSIC`.

### Background keep-alive

- `setBackgroundKeepAlive(true)` acquires:
  - `PARTIAL_WAKE_LOCK`
  - `WIFI_MODE_FULL_LOW_LATENCY` on API 29+
  - `WIFI_MODE_FULL_HIGH_PERF` below API 29
- This supports off-device playback control connections (for example, Chromecast / DLNA sockets) that Doze may otherwise reap.
- These locks are no-ops unless the corresponding manifest permissions are declared.

## 5. Darwin (iOS & macOS)

### Shared implementation

- iOS and macOS share `darwin/flutter_media_session/Sources/flutter_media_session/`.
- `sharedDarwinSource: true` is intentional. Keep shared behavior in this source tree unless a platform-specific difference requires separation.

### iOS audio session and route changes

- `activate()` configures `AVAudioSession` as `.playback` with `.default`.
- `AVAudioSession.routeChangeNotification` observes `.oldDeviceUnavailable` and emits `pause`.
- Do not reconfigure `AVAudioSession` externally; background command routing depends on `UIBackgroundModes: audio` in `Info.plist`.

### Artwork asynchronous-load race

- `MediaSessionManager.loadArtwork` checks `currentArtworkUri == uri` after asynchronous HTTP / file loads.
- It cancels superseded `URLSessionDataTask`s before updating `MPNowPlayingInfoCenter`.
- Preserve the URI check and cancellation behavior to prevent stale artwork from overwriting newer metadata.

### Keep-alive

- macOS uses `IOPMAssertionCreateWithName` with `kIOPMAssertionTypePreventUserIdleSystemSleep`; preserve `backgroundKeepAlive` across `setBackgroundKeepAlive` calls made before `activate()`, and release it on `deactivate()`.
- iOS keep-alive is intentionally a no-op.

## 6. Windows

### SMTC callback thread affinity

- WinRT SMTC callbacks can run on background thread-pool threads:
  - `ButtonPressed`
  - `PlaybackPositionChangeRequested`
  - `ShuffleEnabledChangeRequested`
  - `AutoRepeatModeChangeRequested`
- **MUST NOT** call Flutter or `EventSink` directly from these callbacks.
- Marshal to the Flutter window thread:
  1. `PostMessage` `WM_MEDIA_ACTION` to `root_hwnd`.
  2. Handle it in `HandleWindowProc`, registered through `RegisterTopLevelWindowProcDelegate`.

### Root HWND and activation timing

- Obtain SMTC through `ISystemMediaTransportControlsInterop::GetForWindow(root_hwnd)`.
- Resolve `root_hwnd` using `GetAncestor(hwnd, GA_ROOT)`.
- `activate()` before the Flutter window exists is a no-op; preserve this timing constraint.

### Initial shuffle / repeat state

- `InitSmtc()` explicitly initializes:
  - `ShuffleEnabled(false)`
  - `AutoRepeatMode(None)`
- Without this priming, Windows may never emit `ShuffleEnabledChangeRequested` or `AutoRepeatModeChangeRequested`.

### Metadata deduplication & timeline interpolation

- Cache `last_title_`, `last_artist_`, `last_album_`, and `last_artwork_str_` separately from timeline duration (`last_duration_ms_`).
- Skip identical `DisplayUpdater` updates (even when `durationMs` changes); redundant `DisplayUpdater` updates can make the Windows volume flyout flicker.
- Interpolate `CurrentPositionMs()` via `GetTickCount64()` while playing so non-position timeline updates do not snap SMTC backward. When `seekTo` is disabled (`!has_seek_to_`), pin `MinSeekTime`/`MaxSeekTime` to the current position and drop incoming `SeekTo` requests in `HandleWindowProc` while calling `PublishTimeline()` to snap the Windows 11 flyout thumb back.

### App identity

- For unpackaged `.exe` builds, call `setAppId` before `activate()` to set the process AUMID and create a Start Menu shortcut.
- `setAppId` replaces deprecated `setWindowsAppUserModelId`.
- For MSIX / installer builds, omit `displayName` to avoid duplicate shortcuts.

## 7. Linux

### MPRIS ownership

- `MprisPlayer` uses `gio` / GLib directly; no external daemon is required.
- On `activate()`, it owns `org.mpris.MediaPlayer2.<app>.instance<PID>` on the session bus.
- On `deactivate()`, it releases that name.

### App identity

- `setAppId` sets:
  - MPRIS `DesktopEntry` to the `.desktop` filename basename without `.desktop`.
  - MPRIS `Identity` to `displayName`.

### Playback state & capabilities

- Pair `play` and `pause` for `CanPlay` / `CanPause`, and map `buffering` to `"Paused"` so transient buffering does not drop desktop controls to `"Stopped"`.
- Interpolate `Position` monotonically while `"Playing"`, emit `Seeked` on position jumps, and emit `Seeked(CurrentPositionUs())` when `Seek` or `SetPosition` arrives while `!can_seek_` so optimistic desktop sliders snap back.

### Keep-alive

- Uses `org.freedesktop.ScreenSaver` `Inhibit` / `UnInhibit`.
- The inhibition cookie must be released on `deactivate()` and during plugin `dispose`.

## 8. Web

### Play / pause action pairing & buffering status

- `updateAvailableActions()` automatically pairs `play` and `pause`: enabling either enables both.
- Unregistered actions have their handlers set to `null`.
- Preserve the pairing so browsers retain the play/pause toggle counterpart.
- Map `PlaybackStatus.buffering` to `'paused'` (not `'none'`) so transient buffering during resume or seek does not drop or flash the browser media card.

### Seek-bar position state

- `setPositionState()` uses the duration cached by the most recent `updateMetadata()`, clamping `position` into `[0, duration]` and ensuring a positive `playbackRate`.
- When no positive duration is cached (or on `deactivate()`), clear position state via `setPositionState()` without arguments so stale seek bars do not persist.
- Browsers require a positive duration to render a seek bar.

### Wake Lock limitation

- `navigator.wakeLock.request('screen')` is best-effort.
- The browser revokes it when the tab loses visibility; it cannot keep a backgrounded tab's CPU or network alive.
- Do not treat Web keep-alive as equivalent to native-platform keep-alive.

## 9. Repository Conventions

### Commit / PR format

Use one of these formats:

- With a platform: `<type>(<platform>): <description>`
- Without a platform: `<type>: <description>`

Allowed types:
- `feat`
- `fix`
- `docs`
- `refactor`
- `style`
- `test`
- `chore`

Allowed platform values (when a platform is included):
- `android`
- `ios`
- `macos`
- `windows`
- `linux`
- `web`
- `all`
- `core`

### Changelog

Use these headings as applicable:
- `### Features`
- `### Bug Fixes`
- `### Improvements`
- `### Breaking Changes`
- `### Deprecations`

Additional rules:
- Do not indent top-level bullets (indent nested bullets by two spaces).