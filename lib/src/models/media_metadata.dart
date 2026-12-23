/// Represents the metadata of the media being played.
///
/// This information is displayed in the system media controls.
class MediaMetadata {
  /// The title of the media.
  final String? title;

  /// The artist or creator of the media.
  final String? artist;

  /// The album title of the media.
  final String? album;

  /// A URI pointing to the artwork/cover image of the media.
  ///
  /// Supported formats depend on the platform (typically web URLs or file paths).
  final String? artworkUri;

  /// The total duration of the media.
  final Duration? duration;

  /// Creates a new [MediaMetadata] instance.
  const MediaMetadata({
    this.title,
    this.artist,
    this.album,
    this.artworkUri,
    this.duration,
  });

  /// Converts the metadata to a JSON map for platform channel communication.
  Map<String, dynamic> toJson() => {
        'title': title,
        'artist': artist,
        'album': album,
        'artworkUri': artworkUri,
        'durationMs': duration?.inMilliseconds,
      };

  /// Creates a [MediaMetadata] instance from a JSON map.
  ///
  /// Missing or malformed fields are left null instead of throwing.
  factory MediaMetadata.fromJson(Map<String, dynamic> json) {
    final title = json['title'];
    final artist = json['artist'];
    final album = json['album'];
    final artworkUri = json['artworkUri'];
    final durationMs = json['durationMs'];
    return MediaMetadata(
      title: title is String ? title : null,
      artist: artist is String ? artist : null,
      album: album is String ? album : null,
      artworkUri: artworkUri is String ? artworkUri : null,
      duration:
          durationMs is num ? Duration(milliseconds: durationMs.toInt()) : null,
    );
  }
}
