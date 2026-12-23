import 'package:flutter_media_session/flutter_media_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PlaybackState.fromJson', () {
    test('tolerates missing fields', () {
      final state = PlaybackState.fromJson({'status': 'playing'});
      expect(state.status, PlaybackStatus.playing);
      expect(state.position, Duration.zero);
      expect(state.speed, 1.0);
      expect(state.bufferedPosition, Duration.zero);
      expect(state.repeatMode, MediaRepeatMode.none);
      expect(state.shuffleModeEnabled, isFalse);
    });

    test('falls back on an unknown status and out-of-range repeat mode', () {
      final state = PlaybackState.fromJson({
        'status': 'something-new',
        'positionMs': 1500,
        'speed': 2,
        'repeatMode': 99,
      });
      expect(state.status, PlaybackStatus.idle);
      expect(state.position, const Duration(milliseconds: 1500));
      expect(state.speed, 2.0);
      expect(state.repeatMode, MediaRepeatMode.none);
    });

    test('falls back on malformed field types without throwing', () {
      final state = PlaybackState.fromJson({
        'status': 123,
        'positionMs': '1500',
        'speed': 'fast',
        'bufferedPositionMs': true,
        'repeatMode': 'all',
        'shuffleModeEnabled': 1,
      });
      expect(state.status, PlaybackStatus.idle);
      expect(state.position, Duration.zero);
      expect(state.speed, 1.0);
      expect(state.bufferedPosition, Duration.zero);
      expect(state.repeatMode, MediaRepeatMode.none);
      expect(state.shuffleModeEnabled, isFalse);
    });

    test('round-trips toJson', () {
      const original = PlaybackState(
        status: PlaybackStatus.paused,
        position: Duration(seconds: 12),
        speed: 1.5,
        bufferedPosition: Duration(seconds: 30),
        repeatMode: MediaRepeatMode.all,
        shuffleModeEnabled: true,
      );
      final copy = PlaybackState.fromJson(original.toJson());
      expect(copy.status, original.status);
      expect(copy.position, original.position);
      expect(copy.speed, original.speed);
      expect(copy.bufferedPosition, original.bufferedPosition);
      expect(copy.repeatMode, original.repeatMode);
      expect(copy.shuffleModeEnabled, original.shuffleModeEnabled);
    });
  });

  group('MediaMetadata.fromJson', () {
    test('tolerates missing fields', () {
      final metadata = MediaMetadata.fromJson({});
      expect(metadata.title, isNull);
      expect(metadata.duration, isNull);
    });

    test('reads numeric durations', () {
      final metadata = MediaMetadata.fromJson({'durationMs': 42000.0});
      expect(metadata.duration, const Duration(seconds: 42));
    });

    test('tolerates malformed field types without throwing', () {
      final metadata = MediaMetadata.fromJson({
        'title': 123,
        'artist': false,
        'album': ['bad'],
        'artworkUri': 99,
        'durationMs': '42000',
      });
      expect(metadata.title, isNull);
      expect(metadata.artist, isNull);
      expect(metadata.album, isNull);
      expect(metadata.artworkUri, isNull);
      expect(metadata.duration, isNull);
    });
  });
}
