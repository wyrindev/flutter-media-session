/// The platform interface library for Flutter Media Session.
library;

import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'src/models/media_metadata.dart';
import 'src/models/playback_state.dart';
import 'src/models/media_action.dart';
import 'src/models/action_slot_layout.dart';
import 'src/models/media_library_item.dart';
import 'flutter_media_session_method_channel.dart';

/// The platform-specific interface for [FlutterMediaSession].
///
/// Platform implementations should extend this class and register themselves
/// with [FlutterMediaSessionPlatform.instance].
abstract class FlutterMediaSessionPlatform extends PlatformInterface {
  /// Constructs a [FlutterMediaSessionPlatform].
  FlutterMediaSessionPlatform() : super(token: _token);

  static final Object _token = Object();

  static FlutterMediaSessionPlatform _instance =
      MethodChannelFlutterMediaSession();

  /// The default instance of [FlutterMediaSessionPlatform] to use.
  ///
  /// Defaults to [MethodChannelFlutterMediaSession].
  static FlutterMediaSessionPlatform get instance => _instance;

  /// Sets the platform-specific instance.
  static set instance(FlutterMediaSessionPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// Activates the media session on the current platform.
  Future<void> activate() {
    throw UnimplementedError('activate() has not been implemented.');
  }

  /// Deactivates the media session on the current platform.
  Future<void> deactivate() {
    throw UnimplementedError('deactivate() has not been implemented.');
  }

  /// Updates the media metadata on the current platform.
  Future<void> updateMetadata(MediaMetadata metadata) {
    throw UnimplementedError('updateMetadata() has not been implemented.');
  }

  /// Updates the playback state on the current platform.
  Future<void> updatePlaybackState(PlaybackState state) {
    throw UnimplementedError('updatePlaybackState() has not been implemented.');
  }

  /// Updates the set of media actions available in system controls.
  ///
  /// Actions not in [actions] will be disabled (hidden or greyed out)
  /// in the notification and lock screen. Pass null to enable all actions.
  Future<void> updateAvailableActions(Set<MediaAction>? actions) {
    throw UnimplementedError(
        'updateAvailableActions() has not been implemented.');
  }

  /// Sets the customizable action slot layout for system media controls.
  Future<void> setActionLayout(ActionSlotLayout layout) {
    throw UnimplementedError('setActionLayout() has not been implemented.');
  }

  /// Requests the POST_NOTIFICATIONS permission on Android (33+).
  ///
  /// Returns true if granted or if not needed (e.g., older Android version).
  Future<bool> requestNotificationPermission() {
    throw UnimplementedError(
        'requestNotificationPermission() has not been implemented.');
  }

  /// Sets the application identity (App ID / AUMID / DesktopEntry) for the current process.
  ///
  /// On Windows, this sets the AppUserModelID (AUMID) and can create a Start Menu shortcut
  /// with [displayName] and [iconPath] for unpackaged/portable apps.
  /// On Linux, this sets the MPRIS `DesktopEntry` (to associate with `.desktop` files)
  /// and `Identity` (with [displayName]).
  Future<void> setAppId(String id, {String? displayName, String? iconPath}) {
    throw UnimplementedError('setAppId() has not been implemented.');
  }

  /// Sets the AppUserModelID for the current process on Windows.
  ///
  /// This is used by Windows to identify the application in the system media center.
  /// If not set, the application might show up as "Unknown Application".
  ///
  /// Provide [displayName] (and optionally [iconPath]) to dynamically create a
  /// Start Menu shortcut. This is highly recommended for unpackaged/portable apps.
  /// If your app is packaged via MSIX or uses an installer to create shortcuts,
  /// you should **omit** [displayName] to avoid creating duplicate shortcuts.
  ///
  /// This method is only effective on Windows.
  @Deprecated('Use setAppId instead. Deprecated starting in v4.0.0-pre.1.')
  Future<void> setWindowsAppUserModelId(String id,
      {String? displayName, String? iconPath}) {
    return setAppId(id, displayName: displayName, iconPath: iconPath);
  }

  /// Sets the preferred skip intervals for rewind (backward) and fast-forward (forward) commands.
  ///
  /// This is currently supported on iOS and macOS.
  Future<void> setSkipIntervals(
      {int forwardSeconds = 10, int backwardSeconds = 10}) {
    throw UnimplementedError('setSkipIntervals() has not been implemented.');
  }

  /// Opts the plugin into handling system audio interruptions
  /// (calls, navigation prompts, other apps grabbing audio).
  ///
  /// When enabled, the plugin requests audio focus on Android while
  /// playback is `playing`, and forwards focus events to your app via
  /// the existing [onMediaAction] stream (`pause` on focus loss, `play`
  /// when transient focus returns). Defaults to `false`.
  ///
  /// Leave this off if your audio player already manages focus
  /// (such as `audioplayers` or `just_audio`). Turn it on for players
  /// that do not manage focus themselves (such as `fvp` or `video_player`).
  Future<void> setAutoHandleInterruptions(bool enabled) {
    throw UnimplementedError(
        'setAutoHandleInterruptions() has not been implemented.');
  }

  /// Opts into system audio interruption handling.
  @Deprecated('Use setAutoHandleInterruptions instead.')
  Future<void> setHandlesInterruptions(bool enabled) {
    return setAutoHandleInterruptions(enabled);
  }

  /// Opts the session into a background keep-alive for off-device playback
  /// such as casting. Defaults to a no-op on platforms where not implemented.
  Future<void> setBackgroundKeepAlive(bool enabled) {
    return Future.value();
  }

  /// A stream of media actions emitted by the current platform.
  /// Saves the library item to resume (or clears it with null), kept while the app is closed.
  Future<void> setResumptionItem(MediaLibraryItem? item, Duration position) {
    return Future.value();
  }

  /// Whether the app was started in the background by a media browser (Android Auto) through the
  /// shared engine, rather than by the user opening it. False where that can't happen.
  Future<bool> wasStartedInBackground() {
    return Future.value(false);
  }

  /// Pause instead of being ducked when another app speaks briefly (a navigation prompt), for
  /// spoken-word content. Has no effect where the platform doesn't duck.
  Future<void> setPauseWhenDucked(bool enabled) {
    return Future.value();
  }

  /// Opts into a browsable media library (Android Auto and other Media3 browsers), whose items
  /// [getChildren] provides; null opts out. Has no effect on platforms without media browsers.
  Future<void> setMediaLibrary(MediaLibraryChildrenProvider? getChildren) {
    return Future.value();
  }

  Stream<MediaAction> get onMediaAction {
    throw UnimplementedError('onMediaAction has not been implemented.');
  }
}
