/// The web implementation library for Flutter Media Session.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:web/web.dart' as web;

import 'flutter_media_session_platform_interface.dart';
import 'src/models/media_metadata.dart';
import 'src/models/playback_state.dart';
import 'src/models/media_action.dart';
import 'src/models/action_slot_layout.dart';

/// Web implementation of the Flutter Media Session plugin.
///
/// This class uses the browser's `navigator.mediaSession` API to integrate with
/// system-level media controls and metadata displays.
class FlutterMediaSessionWeb extends FlutterMediaSessionPlatform {
  /// Constructs a [FlutterMediaSessionWeb] instance.
  FlutterMediaSessionWeb();

  final _actionController = StreamController<MediaAction>.broadcast();
  Duration? _currentDuration;

  /// Registers the web implementation with the Flutter engine.
  static void registerWith(Registrar registrar) {
    FlutterMediaSessionPlatform.instance = FlutterMediaSessionWeb();
  }

  /// Activates the media session by registering action handlers with the browser.
  @override
  Future<void> activate() async {
    try {
      final session = web.window.navigator.mediaSession;

      _registerAction(session, 'play', MediaAction.play);
      _registerAction(session, 'pause', MediaAction.pause);
      _registerAction(session, 'previoustrack', MediaAction.skipToPrevious);
      _registerAction(session, 'nexttrack', MediaAction.skipToNext);
      _registerAction(session, 'stop', MediaAction.stop);
      _registerAction(session, 'seekbackward', MediaAction.rewind);
      _registerAction(session, 'seekforward', MediaAction.fastForward);
      _registerAction(session, 'seekto', MediaAction.seekTo);
    } catch (e) {
      // MediaSession API might not be supported in some browsers (e.g., older or specialized browsers).
    }
  }

  /// Deactivates the media session and resets its state.
  @override
  Future<void> deactivate() async {
    try {
      final session = web.window.navigator.mediaSession;
      session.playbackState = 'none';
      session.metadata = null;
      _currentDuration = null;
      try {
        session.setPositionState();
      } catch (_) {}
      // Drop the handlers registered by [activate]/[updateAvailableActions], so
      // system controls stop dispatching actions to a deactivated session.
      for (final actionName in _webActionMap.keys) {
        try {
          session.setActionHandler(actionName, null);
        } catch (_) {}
      }
    } catch (e) {
      // Silently fail if MediaSession is not supported.
    }
    await setBackgroundKeepAlive(false);
  }

  /// Updates the media metadata displayed by the browser.
  @override
  Future<void> updateMetadata(MediaMetadata metadata) async {
    try {
      final session = web.window.navigator.mediaSession;

      _currentDuration = metadata.duration;
      if (_currentDuration == null || _currentDuration! <= Duration.zero) {
        try {
          session.setPositionState();
        } catch (_) {}
      }

      final artworkUri = metadata.artworkUri;
      final artwork =
          artworkUri == null ? <web.MediaImage>[] : [_image(artworkUri)];

      final webMetadata = web.MediaMetadata(web.MediaMetadataInit(
        title: metadata.title ?? '',
        artist: metadata.artist ?? '',
        album: metadata.album ?? '',
        artwork: artwork.toJS,
      ));

      session.metadata = webMetadata;
    } catch (e) {
      // Metadata updates are best-effort.
    }
  }

  /// An artwork image for [uri], with its MIME type when the file extension
  /// tells it (the browser sniffs it otherwise). Sizes are left out: the
  /// actual dimensions are unknown here, and a wrong value makes browsers skip
  /// the image.
  static web.MediaImage _image(String uri) {
    final type = _imageType(uri);
    return type == null
        ? web.MediaImage(src: uri)
        : web.MediaImage(src: uri, type: type);
  }

  /// The MIME type of an artwork URI, from its file extension when it has one.
  static String? _imageType(String uri) {
    final path = (Uri.tryParse(uri)?.path ?? uri).toLowerCase();
    if (path.endsWith('.jpg') || path.endsWith('.jpeg')) return 'image/jpeg';
    if (path.endsWith('.png')) return 'image/png';
    if (path.endsWith('.webp')) return 'image/webp';
    if (path.endsWith('.gif')) return 'image/gif';
    if (path.endsWith('.svg')) return 'image/svg+xml';
    return null;
  }

  /// Updates the playback state and media position in the browser's media session.
  @override
  Future<void> updatePlaybackState(PlaybackState state) async {
    try {
      final session = web.window.navigator.mediaSession;

      switch (state.status) {
        case PlaybackStatus.playing:
          session.playbackState = 'playing';
          break;
        case PlaybackStatus.paused:
        case PlaybackStatus.buffering:
          // Keep the session active as 'paused' while buffering so transient
          // buffering transitions (e.g. resuming or seeking) do not drop the
          // browser media card to 'none' and flash the seek bar.
          session.playbackState = 'paused';
          break;
        case PlaybackStatus.idle:
        case PlaybackStatus.ended:
        case PlaybackStatus.error:
          session.playbackState = 'none';
          break;
      }

      // browsers usually require a valid duration to display the progress bar correctly.
      final double durationSec = _currentDuration != null
          ? _currentDuration!.inMilliseconds / 1000.0
          : 0.0;
      if (durationSec <= 0) {
        session.setPositionState();
        return;
      }
      // setPositionState throws when position > duration or playbackRate == 0.
      final double positionSec = (state.position.inMilliseconds / 1000.0)
          .clamp(0.0, durationSec)
          .toDouble();
      final double playbackRate =
          state.speed.isFinite && state.speed > 0 ? state.speed : 1.0;

      session.setPositionState(web.MediaPositionState(
        duration: durationSec,
        playbackRate: playbackRate,
        position: positionSec,
      ));
    } catch (e) {
      // setPositionState is not supported in all browsers yet.
    }
  }

  /// Map from browser action names to MediaAction constants.
  static const _webActionMap = {
    'play': MediaAction.play,
    'pause': MediaAction.pause,
    'previoustrack': MediaAction.skipToPrevious,
    'nexttrack': MediaAction.skipToNext,
    'stop': MediaAction.stop,
    'seekbackward': MediaAction.rewind,
    'seekforward': MediaAction.fastForward,
    'seekto': MediaAction.seekTo,
  };

  @override
  Future<void> updateAvailableActions(Set<MediaAction>? actions) async {
    try {
      final session = web.window.navigator.mediaSession;
      final effectiveActions =
          actions != null ? Set<MediaAction>.from(actions) : null;
      if (effectiveActions != null) {
        if (effectiveActions.contains(MediaAction.play)) {
          effectiveActions.add(MediaAction.pause);
        } else if (effectiveActions.contains(MediaAction.pause)) {
          effectiveActions.add(MediaAction.play);
        }
      }
      for (final entry in _webActionMap.entries) {
        if (effectiveActions == null ||
            effectiveActions.contains(entry.value)) {
          _registerAction(session, entry.key, entry.value);
        } else {
          // Unregister by setting handler to null
          try {
            session.setActionHandler(entry.key, null);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  @override
  Future<void> setActionLayout(ActionSlotLayout layout) async {
    // No-op on web: browser media session controls do not support slot reordering.
  }

  @override
  Future<bool> requestNotificationPermission() async {
    return true;
  }

  @override
  Future<void> setSkipIntervals(
      {int forwardSeconds = 10, int backwardSeconds = 10}) async {
    // No-op on web
  }

  @override
  Future<void> setAutoHandleInterruptions(bool enabled) async {
    // No-op on web: browsers don't expose audio-focus-style interruption
    // events, and the page is typically the only audio source.
  }

  @override
  Future<void> setAppId(String id,
      {String? displayName, String? iconPath}) async {
    // No app identity concept in the browser media session.
  }

  JSObject? _wakeLockSentinel;
  bool _keepAliveEnabled = false;

  @override
  Future<void> setBackgroundKeepAlive(bool enabled) async {
    // Best-effort only: the Screen Wake Lock API keeps the screen awake while
    // the page is visible. It does NOT keep a backgrounded tab's CPU/network
    // alive. There is no real background keep-alive primitive on the web platform.
    _keepAliveEnabled = enabled;
    try {
      final navigator = web.window.navigator as JSObject;
      final wakeLock = navigator.getProperty<JSObject?>('wakeLock'.toJS);
      if (wakeLock == null) return; // Unsupported browser.
      if (enabled) {
        final existing = _wakeLockSentinel;
        if (existing != null) {
          final released =
              existing.getProperty<JSBoolean?>('released'.toJS)?.toDart ??
                  false;
          if (!released) return;
          _wakeLockSentinel = null;
        }
        final promise =
            wakeLock.callMethod<JSPromise>('request'.toJS, 'screen'.toJS);
        final sentinel = (await promise.toDart) as JSObject?;
        if (!_keepAliveEnabled) {
          if (sentinel != null) {
            await sentinel.callMethod<JSPromise>('release'.toJS).toDart;
          }
          return;
        }
        _wakeLockSentinel = sentinel;
      } else {
        final sentinel = _wakeLockSentinel;
        _wakeLockSentinel = null;
        if (sentinel != null) {
          await sentinel.callMethod<JSPromise>('release'.toJS).toDart;
        }
      }
    } catch (e) {
      // Wake Lock unavailable or rejected (e.g. requires user activation). Ignore.
    }
  }

  /// Internal helper to register a media action handler with the browser's media session.
  void _registerAction(
      web.MediaSession session, String actionName, MediaAction actionToEmit) {
    try {
      session.setActionHandler(
          actionName,
          ((JSAny? details) {
            if (actionName == 'seekto' && details != null) {
              final seekTime = (details as JSObject)
                  .getProperty<JSNumber?>('seekTime'.toJS)
                  ?.toDartDouble;
              if (seekTime != null) {
                _actionController.add(MediaAction(
                  'seekTo',
                  seekPosition:
                      Duration(milliseconds: (seekTime * 1000).round()),
                ));
                return;
              }
            }
            _actionController.add(actionToEmit);
          }).toJS);
    } catch (e) {
      // The specific action name might not be supported in this browser environment.
    }
  }

  /// A broadcast stream of media actions received from the browser's Media Session API.
  @override
  Stream<MediaAction> get onMediaAction => _actionController.stream;
}
