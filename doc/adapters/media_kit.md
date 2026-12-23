# `media_kit` Adapter

Integrate [`media_kit`](https://pub.dev/packages/media_kit) `Player` with `flutter_media_session`.

> Tested with `media_kit: ^1.1.10` (`>=1.1.0 <2.0.0`).

---

## 1. Adapter Implementation

Save this file as `media_kit_media_session_adapter.dart` in your project (e.g. `lib/services/media_kit_media_session_adapter.dart`):

```dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:flutter_media_session/flutter_media_session.dart';

/// An adapter bridging `media_kit` [Player] with [FlutterMediaSession].
class MediaKitMediaSessionAdapter implements MediaSessionAdapter {
  final Player player;
  final MediaMetadata Function(Player player)? metadataMapper;
  final bool manageLifecycle;

  final List<StreamSubscription> _subscriptions = [];
  FlutterMediaSession? _session;
  bool _isUpdating = false;
  bool _metadataSyncPending = false;

  MediaKitMediaSessionAdapter(
    this.player, {
    this.metadataMapper,
    this.manageLifecycle = false,
  });

  @override
  void bind(FlutterMediaSession session) {
    unbind();
    _session = session;

    if (manageLifecycle) {
      _session?.activate().catchError((e) {
        debugPrint('MediaKitAdapter: Failed to activate media session: $e');
      });
    }

    _subscriptions.add(player.stream.playing.listen((_) => _syncPlaybackState()));
    _subscriptions.add(player.stream.position.listen((_) => _syncPlaybackState(syncActions: false)));
    _subscriptions.add(player.stream.duration.listen((_) {
      _syncMetadata();
      _syncPlaybackState();
    }));
    _subscriptions.add(player.stream.rate.listen((_) => _syncPlaybackState()));
    _subscriptions.add(player.stream.playlistMode.listen((_) => _syncPlaybackState()));
    _subscriptions.add(player.stream.buffer.listen((_) => _syncPlaybackState(syncActions: false)));
    _subscriptions.add(player.stream.playlist.listen((_) {
      _syncMetadata();
      _syncAvailableActions();
    }));
    _subscriptions.add(FlutterMediaSessionPlatform.instance.onMediaAction.listen(_handleMediaAction));

    _syncMetadata();
    _syncPlaybackState();
  }

  @override
  void unbind() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();

    if (manageLifecycle) {
      _session?.deactivate().catchError((e) {
        debugPrint('MediaKitAdapter: Failed to deactivate media session: $e');
      });
    }
    _metadataSyncPending = false;
    _session = null;
  }

  void _syncMetadata() {
    if (_session == null) return;
    if (_isUpdating) {
      // Coalesce changes that arrive while an update is in flight; dropping
      // them would leave the system controls showing stale metadata.
      _metadataSyncPending = true;
      return;
    }

    MediaMetadata metadata;
    if (metadataMapper != null) {
      metadata = metadataMapper!(player);
    } else {
      final playlist = player.state.playlist;
      final index = playlist.index;
      final currentMedia = (index >= 0 && index < playlist.medias.length)
          ? playlist.medias[index]
          : null;

      String? title;
      String? artist;
      String? album;
      String? artworkUri;

      if (currentMedia != null) {
        try {
          title = (currentMedia as dynamic).title?.toString();
        } catch (_) {}
        try {
          artist = (currentMedia as dynamic).artist?.toString();
        } catch (_) {}
        try {
          album = (currentMedia as dynamic).album?.toString();
        } catch (_) {}

        title ??= currentMedia.extras?['title']?.toString();
        artist ??= currentMedia.extras?['artist']?.toString();
        album ??= currentMedia.extras?['album']?.toString();
        artworkUri = currentMedia.extras?['artworkUri']?.toString() ??
            currentMedia.extras?['cover']?.toString() ??
            currentMedia.extras?['picture']?.toString();

        if (title == null || title.isEmpty) {
          try {
            final uriStr = currentMedia.uri;
            title = Uri.decodeFull(uriStr.split('/').last.split('?').first);
          } catch (_) {}
        }
      }

      metadata = MediaMetadata(
        title: title ?? 'Unknown Title',
        artist: artist ?? 'Unknown Artist',
        album: album,
        artworkUri: artworkUri,
        duration: player.state.duration,
      );
    }

    _isUpdating = true;
    FlutterMediaSessionPlatform.instance.updateMetadata(metadata).catchError((e) {
      debugPrint('MediaKitAdapter: Failed to update metadata: $e');
    }).whenComplete(() {
      _isUpdating = false;
      if (_metadataSyncPending) {
        _metadataSyncPending = false;
        _syncMetadata();
      }
    });
  }

  void _syncPlaybackState({bool syncActions = true}) {
    if (_session == null) return;

    final state = player.state;
    PlaybackStatus status = PlaybackStatus.idle;

    if (state.buffering) {
      status = PlaybackStatus.buffering;
    } else if (state.playing) {
      status = PlaybackStatus.playing;
    } else if (state.completed) {
      status = PlaybackStatus.ended;
    } else {
      status = PlaybackStatus.paused;
    }

    MediaRepeatMode repeatMode = MediaRepeatMode.none;
    if (state.playlistMode == PlaylistMode.single) {
      repeatMode = MediaRepeatMode.one;
    } else if (state.playlistMode == PlaylistMode.loop) {
      repeatMode = MediaRepeatMode.all;
    }

    final playbackState = PlaybackState(
      status: status,
      position: state.position,
      speed: state.rate,
      bufferedPosition: state.buffer,
      repeatMode: repeatMode,
      shuffleModeEnabled: false, // media_kit has no native shuffle state
    );

    FlutterMediaSessionPlatform.instance.updatePlaybackState(playbackState).catchError((e) {
      debugPrint('MediaKitAdapter: Failed to update playback state: $e');
    });

    // Position ticks are frequent; only re-declare the actions when
    // something other than the position changed.
    if (syncActions) _syncAvailableActions();
  }

  void _handleMediaAction(MediaAction action) async {
    try {
      switch (action.name) {
        case 'play':
          await player.play();
          break;
        case 'pause':
          await player.pause();
          break;
        case 'stop':
          await player.stop();
          break;
        case 'seekTo':
          if (action.seekPosition != null) {
            await player.seek(action.seekPosition!);
          }
          break;
        case 'skipToNext':
          await player.next();
          break;
        case 'skipToPrevious':
          await player.previous();
          break;
        case 'repeat':
          PlaylistMode nextMode = player.state.playlistMode == PlaylistMode.none
              ? PlaylistMode.loop
              : (player.state.playlistMode == PlaylistMode.loop ? PlaylistMode.single : PlaylistMode.none);
          await player.setPlaylistMode(nextMode);
          _syncPlaybackState();
          break;
      }
    } catch (e) {
      debugPrint('MediaKitAdapter: Error handling action ${action.name}: $e');
    }
  }

  void _syncAvailableActions() {
    if (_session == null) return;

    final playlist = player.state.playlist;
    final hasNext = playlist.index < playlist.medias.length - 1;
    final hasPrev = playlist.index > 0;

    final actions = {
      MediaAction.play,
      MediaAction.pause,
      MediaAction.seekTo,
      MediaAction.stop,
      if (hasNext) MediaAction.skipToNext,
      if (hasPrev) MediaAction.skipToPrevious,
      MediaAction.custom(
        name: 'repeat',
        customLabel: 'Repeat',
        customIconResource: player.state.playlistMode == PlaylistMode.single
            ? 'ic_repeat_one'
            : (player.state.playlistMode == PlaylistMode.loop ? 'ic_repeat_on' : 'ic_repeat_off'),
      ),
    };

    FlutterMediaSessionPlatform.instance.updateAvailableActions(actions).catchError((e) {
      debugPrint('MediaKitAdapter: Failed to update available actions: $e');
    });
  }
}
```

## 2. Usage

> **Shuffle:** `media_kit` has no built-in shuffle state, so `shuffleModeEnabled` is fixed to `false` and `MediaAction.shuffle` is excluded from available actions. To add shuffle, expose a `MediaAction.custom(name: 'shuffle', ...)` and manage playlist order in your app.

```dart
import 'package:flutter_media_session/flutter_media_session.dart';
import 'package:media_kit/media_kit.dart';
import 'media_kit_media_session_adapter.dart';

void main() async {
  MediaKit.ensureInitialized();

  final player = Player();
  final session = FlutterMediaSession();

  // Activate session, then bind adapter
  await session.activate();
  session.bind(MediaKitMediaSessionAdapter(player));

  // Or let the adapter manage the session lifecycle automatically:
  // session.bind(MediaKitMediaSessionAdapter(player, manageLifecycle: true));

  await player.open(
    Media(
      'https://example.com/audio.mp3',
      extras: {
        'title': 'Track Title',
        'artist': 'Artist Name',
        'album': 'Album Title',
        'artworkUri': 'https://example.com/cover.jpg',
      },
    ),
  );
}
```

---

## 3. Extending the Adapter

### Custom Metadata Mapping

If your app uses custom model structures for playlist entries, supply `metadataMapper`:

```dart
final adapter = MediaKitMediaSessionAdapter(
  player,
  manageLifecycle: true,
  metadataMapper: (Player player) {
    final playlist = player.state.playlist;
    if (playlist.medias.isEmpty || playlist.index < 0 || playlist.index >= playlist.medias.length) {
      return MediaMetadata(
        title: 'Unknown Title',
        artist: 'Unknown Artist',
        duration: player.state.duration,
      );
    }

    final media = playlist.medias[playlist.index];
    final extras = media.extras;

    return MediaMetadata(
      title: extras?['title']?.toString() ?? 'Unknown Title',
      artist: extras?['artist']?.toString() ?? 'Unknown Artist',
      album: extras?['album']?.toString(),
      artworkUri: extras?['artworkUri']?.toString(),
      duration: player.state.duration,
    );
  },
);
```

### Custom Actions

To intercept additional commands or custom buttons defined in `setActionLayout`, listen to `onMediaAction`:

```dart
StreamSubscription<MediaAction>? _actionSubscription;

void setupCustomActions() {
  _actionSubscription = FlutterMediaSessionPlatform.instance.onMediaAction.listen((action) {
    switch (action.name) {
      case 'favorite':
        myFavoritesService.toggleLike();
        break;
      case 'quality':
        myVideoService.toggleQuality();
        break;
    }
  });
}

void dispose() {
  _actionSubscription?.cancel();
}
```

### Subclassing

To add custom logging, analytics, or specialized behavior:

```dart
class MyCustomMediaKitAdapter extends MediaKitMediaSessionAdapter {
  MyCustomMediaKitAdapter(super.player, {super.manageLifecycle, super.metadataMapper});

  @override
  void bind(FlutterMediaSession session) {
    super.bind(session);
    // Add custom stream subscriptions or native events here
  }
}
```
