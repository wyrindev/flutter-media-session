import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_media_session/flutter_media_session.dart';
import 'package:flutter_media_session/flutter_media_session_method_channel.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockFlutterMediaSessionPlatform
    with MockPlatformInterfaceMixin
    implements FlutterMediaSessionPlatform {
  @override
  Future<void> setResumptionItem(MediaLibraryItem? item, Duration position) =>
      Future.value();

  @override
  Future<bool> wasStartedInBackground() => Future.value(false);

  @override
  Future<void> setPauseWhenDucked(bool enabled) => Future.value();

  @override
  Future<void> setMediaLibrary(MediaLibraryChildrenProvider? getChildren) =>
      Future.value();

  @override
  Future<void> activate() => Future.value();

  @override
  Future<void> deactivate() => Future.value();

  @override
  Future<void> updateMetadata(MediaMetadata metadata) => Future.value();

  @override
  Future<void> updatePlaybackState(PlaybackState state) => Future.value();

  @override
  Future<void> updateAvailableActions(Set<MediaAction>? actions) =>
      Future.value();

  @override
  Future<void> setActionLayout(ActionSlotLayout layout) => Future.value();

  @override
  Future<bool> requestNotificationPermission() => Future.value(true);

  @override
  Future<void> setBackgroundKeepAlive(bool enabled) => Future.value();

  @override
  Future<void> setHandlesInterruptions(bool enabled) =>
      setAutoHandleInterruptions(enabled);

  @override
  Future<void> setAutoHandleInterruptions(bool enabled) => Future.value();

  @override
  Future<void> setSkipIntervals(
          {int forwardSeconds = 10, int backwardSeconds = 10}) =>
      Future.value();

  @override
  Stream<MediaAction> get onMediaAction => const Stream.empty();

  @override
  Future<void> setAppId(String id, {String? displayName, String? iconPath}) =>
      Future.value();

  @override
  Future<void> setWindowsAppUserModelId(String id,
          {String? displayName, String? iconPath}) =>
      Future.value();
}

void main() {
  final FlutterMediaSessionPlatform initialPlatform =
      FlutterMediaSessionPlatform.instance;

  test('$MethodChannelFlutterMediaSession is the default instance', () {
    expect(initialPlatform, isInstanceOf<MethodChannelFlutterMediaSession>());
  });

  test('updateAvailableActions handles shuffle and repeat', () async {
    MockFlutterMediaSessionPlatform fakePlatform =
        MockFlutterMediaSessionPlatform();
    FlutterMediaSessionPlatform.instance = fakePlatform;

    final shuffle = MediaAction.custom(
        name: 'shuffle',
        customLabel: 'Shuffle',
        customIconResource: 'ic_shuffle');
    final repeat = MediaAction.custom(
        name: 'repeat', customLabel: 'Repeat', customIconResource: 'ic_repeat');

    await FlutterMediaSessionPlatform.instance
        .updateAvailableActions({shuffle, repeat});
    // This just verifies it doesn't throw, as the mock is empty.
  });
}
