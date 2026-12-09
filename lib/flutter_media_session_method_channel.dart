/// The method channel implementation library for Flutter Media Session.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'src/models/media_metadata.dart';
import 'src/models/playback_state.dart';
import 'src/models/media_action.dart';
import 'src/models/action_slot_layout.dart';
import 'src/models/media_library_item.dart';
import 'flutter_media_session_platform_interface.dart';

/// An implementation of [FlutterMediaSessionPlatform] that uses method channels.
class MethodChannelFlutterMediaSession extends FlutterMediaSessionPlatform {
  /// Constructs a [MethodChannelFlutterMediaSession] instance.
  MethodChannelFlutterMediaSession();

  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('flutter_media_session');

  /// The event channel used to receive media actions from the native platform.
  final eventChannel = const EventChannel('flutter_media_session_events');

  @override
  Future<void> activate() async {
    await methodChannel.invokeMethod('activate');
  }

  @override
  Future<void> deactivate() async {
    await methodChannel.invokeMethod('deactivate');
  }

  @override
  Future<void> updateMetadata(MediaMetadata metadata) async {
    await methodChannel.invokeMethod('updateMetadata', metadata.toJson());
  }

  @override
  Future<void> updatePlaybackState(PlaybackState state) async {
    await methodChannel.invokeMethod('updatePlaybackState', state.toJson());
  }

  @override
  Future<void> updateAvailableActions(Set<MediaAction>? actions) async {
    List<dynamic>? mappedActions;
    if (actions != null) {
      mappedActions = actions.map((a) {
        // Only Android currently supports custom visuals (labels/icons) for actions.
        // On other platforms, we just send the action name so the platform can
        // enable the corresponding native button if it exists.
        if (defaultTargetPlatform == TargetPlatform.android &&
            (a.customLabel != null || a.customIconResource != null)) {
          return a.toJson();
        }
        return a.name;
      }).toList();
    }
    await methodChannel.invokeMethod('updateAvailableActions', mappedActions);
  }

  @override
  Future<void> setActionLayout(ActionSlotLayout layout) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await methodChannel.invokeMethod('setActionLayout', layout.toJson());
    }
  }

  @override
  Future<bool> requestNotificationPermission() async {
    final result =
        await methodChannel.invokeMethod<bool>('requestNotificationPermission');
    return result ?? false;
  }

  @override
  Future<void> setAppId(String id,
      {String? displayName, String? iconPath}) async {
    // Only Windows (AUMID) and Linux (MPRIS DesktopEntry/Identity) use it; the
    // other platforms have no handler for it and would throw.
    if (defaultTargetPlatform != TargetPlatform.windows &&
        defaultTargetPlatform != TargetPlatform.linux) {
      return;
    }
    await methodChannel.invokeMethod('setAppId', {
      'id': id,
      if (displayName != null) 'displayName': displayName,
      if (iconPath != null) 'iconPath': iconPath,
    });
  }

  @override
  Future<void> setWindowsAppUserModelId(String id,
      {String? displayName, String? iconPath}) async {
    await setAppId(id, displayName: displayName, iconPath: iconPath);
  }

  @override
  Future<void> setSkipIntervals(
      {int forwardSeconds = 10, int backwardSeconds = 10}) async {
    try {
      await methodChannel.invokeMethod('setSkipIntervals', {
        'forwardSeconds': forwardSeconds,
        'backwardSeconds': backwardSeconds,
      });
    } on PlatformException catch (e) {
      debugPrint('setSkipIntervals is not supported on this platform: $e');
    } on MissingPluginException catch (e) {
      debugPrint('setSkipIntervals is not supported on this platform: $e');
    } catch (e) {
      debugPrint('setSkipIntervals error: $e');
    }
  }

  @override
  Future<void> setAutoHandleInterruptions(bool enabled) async {
    await methodChannel.invokeMethod('setAutoHandleInterruptions', enabled);
  }

  @override
  Future<void> setBackgroundKeepAlive(bool enabled) async {
    await methodChannel.invokeMethod('setBackgroundKeepAlive', enabled);
  }

  @override
  Future<void> setResumptionItem(
      MediaLibraryItem? item, Duration position) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    await methodChannel.invokeMethod('setResumptionItem', {
      'item': item?.toJson(),
      'positionMs': position.inMilliseconds,
    });
  }

  @override
  Future<bool> wasStartedInBackground() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    return await methodChannel.invokeMethod<bool>('wasStartedInBackground') ??
        false;
  }

  @override
  Future<void> setPauseWhenDucked(bool enabled) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    await methodChannel.invokeMethod('setPauseWhenDucked', enabled);
  }

  MediaLibraryChildrenProvider? _libraryChildren;

  @override
  Future<void> setMediaLibrary(
      MediaLibraryChildrenProvider? getChildren) async {
    // Media browsers (Android Auto) exist on Android only.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    _libraryChildren = getChildren;
    methodChannel
        .setMethodCallHandler(getChildren == null ? null : _onNativeCall);
    await methodChannel.invokeMethod(
        'setMediaLibraryEnabled', getChildren != null);
  }

  /// Calls from the platform side: a media browser asking for a library node's children.
  Future<dynamic> _onNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'getMediaLibraryChildren':
        final provider = _libraryChildren;
        if (provider == null) return const <dynamic>[];
        final args = call.arguments;
        final parentId = (args is Map ? args['parentId'] as String? : null) ??
            MediaLibraryItem.rootId;
        final items = await provider(parentId);
        return items.map((i) => i.toJson()).toList();
      default:
        throw MissingPluginException('${call.method} is not handled');
    }
  }

  Stream<MediaAction>? _mediaActions;

  /// A broadcast stream of media actions received from the native platform event channel.
  ///
  /// Cached so every listener shares one native subscription: platform-side
  /// stream handlers hold a single event sink, so a second subscription would
  /// replace the first one and leave it without events.
  @override
  Stream<MediaAction> get onMediaAction {
    return _mediaActions ??=
        eventChannel.receiveBroadcastStream().map(_parseEvent);
  }

  static MediaAction _parseEvent(Object? event) {
    if (event is Map) {
      final action = event['action'] as String;
      final args = event['args'];
      final positionMs = event['positionMs'];
      if (action == 'seekTo') {
        final seekNum =
            (args is num) ? args : (positionMs is num ? positionMs : null);
        if (seekNum != null) {
          return MediaAction(
            action,
            seekPosition: Duration(milliseconds: seekNum.toInt()),
          );
        }
      }
      return MediaAction(
        action,
        customExtras: args is Map ? Map<String, dynamic>.from(args) : null,
      );
    }
    return MediaAction(event as String);
  }
}
