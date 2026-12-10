/// Represents the various repeat modes of media playback.
enum MediaRepeatMode {
  /// Repeat is disabled.
  none,

  /// Repeat the entire playlist/list.
  all,

  /// Repeat the current single track/item.
  one,
}

/// Represents the various statuses of media playback.
enum PlaybackStatus {
  /// The player is idle and not ready to play.
  idle,

  /// The player is currently buffering data.
  buffering,

  /// The player is currently playing media.
  playing,

  /// The player is paused.
  paused,

  /// The player has reached the end of the media.
  ended,

  /// The player encountered an error.
  error,
}

/// Represents the current state of media playback.
///
/// This information is synchronized with the system media session to show
/// progress, speed, status, and repeat mode in the system controls.
class PlaybackState {
  /// The current [PlaybackStatus] of the player.
  final PlaybackStatus status;

  /// The current playback position.
  final Duration position;

  /// The current playback speed/rate (e.g., 1.0 for normal speed).
  final double speed;

  /// The currently buffered position in the media.
  final Duration bufferedPosition;

  /// The active [MediaRepeatMode].
  final MediaRepeatMode repeatMode;

  /// Whether shuffle mode is enabled on the player.
  final bool shuffleModeEnabled;

  /// Creates a new [PlaybackState] instance.
  const PlaybackState({
    required this.status,
    this.position = Duration.zero,
    this.speed = 1.0,
    this.bufferedPosition = Duration.zero,
    this.repeatMode = MediaRepeatMode.none,
    this.shuffleModeEnabled = false,
  });

  /// Converts the playback state to a JSON map for platform channel communication.
  Map<String, dynamic> toJson() => {
        'status': status.name,
        'positionMs': position.inMilliseconds,
        'speed': speed,
        'bufferedPositionMs': bufferedPosition.inMilliseconds,
        'repeatMode': repeatMode.index,
        'shuffleModeEnabled': shuffleModeEnabled,
      };

  /// Creates a [PlaybackState] instance from a JSON map.
  ///
  /// Missing or malformed fields fall back to the constructor defaults, so a
  /// map from an older or partial platform implementation still parses.
  factory PlaybackState.fromJson(Map<String, dynamic> json) {
    final statusName = json['status'];
    final positionMs = json['positionMs'];
    final speed = json['speed'];
    final bufferedPositionMs = json['bufferedPositionMs'];
    final repeatIndex = json['repeatMode'];
    final shuffle = json['shuffleModeEnabled'];
    return PlaybackState(
      status: PlaybackStatus.values.firstWhere(
        (status) => status.name == statusName,
        orElse: () => PlaybackStatus.idle,
      ),
      position:
          Duration(milliseconds: positionMs is num ? positionMs.toInt() : 0),
      speed: speed is num ? speed.toDouble() : 1.0,
      bufferedPosition: Duration(
          milliseconds:
              bufferedPositionMs is num ? bufferedPositionMs.toInt() : 0),
      repeatMode: repeatIndex is int &&
              repeatIndex >= 0 &&
              repeatIndex < MediaRepeatMode.values.length
          ? MediaRepeatMode.values[repeatIndex]
          : MediaRepeatMode.none,
      shuffleModeEnabled: shuffle is bool ? shuffle : false,
    );
  }
}
