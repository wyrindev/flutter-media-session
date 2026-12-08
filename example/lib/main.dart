import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_media_session/flutter_media_session.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:window_manager/window_manager.dart';

import 'models/track.dart';
import 'widgets/player_button.dart';
import 'widgets/artwork_widget.dart';
import 'widgets/settings_panel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    await windowManager.ensureInitialized();
    WindowOptions windowOptions = const WindowOptions(
      minimumSize: Size(400, 600),
    );
    windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
    await FlutterMediaSession().setAppId(
      'dev.wyrin.flutter_media_session_example',
      displayName: 'Flutter Media Session Example',
    );
  }
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.deepPurple,
        brightness: Brightness.dark,
      ),
      home: const PlayerHome(),
    );
  }
}

class PlayerHome extends StatefulWidget {
  const PlayerHome({super.key});

  @override
  State<PlayerHome> createState() => _PlayerHomeState();
}

class _PlayerHomeState extends State<PlayerHome> {
  final _plugin = FlutterMediaSession();
  static AudioPlayer _createPlayer() {
    final player = AudioPlayer();
    // Default FramePositionUpdater relies on UI frame callbacks, which freeze when backgrounded
    // or cold-started headlessly by Android Auto. TimerPositionUpdater keeps position live.
    player.positionUpdater = TimerPositionUpdater(
      getPosition: player.getCurrentPosition,
      interval: const Duration(milliseconds: 200),
    );
    return player;
  }

  final List<AudioPlayer> _players = [_createPlayer(), _createPlayer()];
  int _currentPlayerIndex = 0;
  AudioPlayer get _audioPlayer => _players[_currentPlayerIndex];

  bool _active = false;
  PlaybackStatus _status = PlaybackStatus.idle;
  bool _isBuffering = false;
  bool _handlesInterruptions = false;
  bool _pauseWhenDucked = false;
  bool _backgroundKeepAlive = false;
  bool _hasError = false;
  bool _isSwitchingTrack = false;
  int _currentIndex = 0;

  /// Where a resumed track should continue from, applied once it is playing.
  Duration? _pendingStart;
  int _trackVersion = 0;
  Duration _position = Duration.zero;
  Duration _currentDuration = Duration.zero;
  bool _isShuffle = false;
  int _repeatMode = 0; // 0 = off, 2 = one (Track), 1 = all (List)
  bool _playPressed = false;
  bool _isDragging = false;
  bool _shouldResumeAfterDrag = false;
  final _random = Random();
  final List<int> _history = [];
  ActionSlotLayoutMode _layoutMode = ActionSlotLayoutMode.symmetrical;

  // Note: Custom icons (ic_shuffle_on, etc.) must be added to Android's
  // res/drawable folder to appear in the notification. On other platforms,
  // these will automatically fall back to standard shuffle/repeat buttons.
  MediaAction get _shuffleAction => MediaAction.custom(
        name: 'shuffle',
        customLabel: 'Shuffle',
        customIconResource: _isShuffle ? 'ic_shuffle_on' : 'ic_shuffle_off',
      );

  MediaAction get _repeatAction {
    String icon = 'ic_repeat_off';
    if (_repeatMode == 2) {
      icon = 'ic_repeat_one';
    } else if (_repeatMode == 1) {
      icon = 'ic_repeat_on';
    }
    return MediaAction.custom(
      name: 'repeat',
      customLabel: 'Repeat',
      customIconResource: icon,
    );
  }

  Set<MediaAction>? _availableActions;

  String? _loadedUrl;
  Timer? _seekDebounce;
  DateTime _lastSeekTime = DateTime.fromMillisecondsSinceEpoch(0);
  final List<StreamSubscription> _subscriptions = [];
  final List<StreamSubscription> _audioSubscriptions = [];
  Timer? _positionSyncTimer;

  static const List<Track> _christmasPlaylist = [
    Track(
      title: 'We Wish you a Merry Christmas',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=1',
      url:
          'https://static.wyrin.dev/christmas/01-we-wish-you-a-merry-christmas.mp3',
    ),
    Track(
      title: 'Nouvelle Noel',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=2',
      url: 'https://static.wyrin.dev/christmas/02-nouvelle-noel.mp3',
    ),
    Track(
      title: 'Interior Birdecorator Explore FESTIVE',
      artist: 'Abstraction',
      artwork: 'https://picsum.photos/400/400?seed=3',
      url:
          'https://static.wyrin.dev/christmas/03-interior-birdecorator-explore-festive.mp3',
    ),
    Track(
      title: 'Oh, Christmas Tree',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=4',
      url: 'https://static.wyrin.dev/christmas/04-oh-christmas-tree.mp3',
    ),
    Track(
      title: 'Holiday Weasel',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=5',
      url: 'https://static.wyrin.dev/christmas/05-holiday-weasel.mp3',
    ),
    Track(
      title: 'Sleigh Bell One Shots 12',
      artist: 'Uncommon Ear',
      artwork: 'https://picsum.photos/400/400?seed=6',
      url: 'https://static.wyrin.dev/christmas/06-sleigh-bell-one-shots-12.mp3',
    ),
    Track(
      title: 'Christmas Rap',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=7',
      url: 'https://static.wyrin.dev/christmas/07-christmas-rap.mp3',
    ),
    Track(
      title: 'Happy synths loop with slight christmas feeling',
      artist: 'Uncommon Ear',
      artwork: 'https://picsum.photos/400/400?seed=8',
      url:
          'https://static.wyrin.dev/christmas/08-happy-synths-loop-with-slight-christmas-feeling.mp3',
    ),
    Track(
      title: 'Jingle Bells',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=9',
      url: 'https://static.wyrin.dev/christmas/09-jingle-bells.mp3',
    ),
    Track(
      title: 'Wish Background',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=10',
      url: 'https://static.wyrin.dev/christmas/10-wish-background.mp3',
    ),
    Track(
      title: 'Dance of the Sugar Plum Fairies',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=11',
      url:
          'https://static.wyrin.dev/christmas/11-dance-of-the-sugar-plum-fairies.mp3',
    ),
    Track(
      title: 'Adeste Fideles (Shorter)',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=12',
      url: 'https://static.wyrin.dev/christmas/12-adeste-fideles-shorter.mp3',
    ),
    Track(
      title: 'Deck the Halls B',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=13',
      url: 'https://static.wyrin.dev/christmas/13-deck-the-halls-b.mp3',
    ),
    Track(
      title: 'Adeste Fideles Waltz',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=14',
      url: 'https://static.wyrin.dev/christmas/14-adeste-fideles-waltz.mp3',
    ),
    Track(
      title: 'Jingle Bells',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=15',
      url: 'https://static.wyrin.dev/christmas/15-jingle-bells.mp3',
    ),
    Track(
      title: "Jesu, Joy of Man's Desiring",
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=16',
      url:
          'https://static.wyrin.dev/christmas/16-jesu-joy-of-man-s-desiring.mp3',
    ),
    Track(
      title: 'Up on a Housetop',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=17',
      url: 'https://static.wyrin.dev/christmas/17-up-on-a-housetop.mp3',
    ),
    Track(
      title: 'Farting Around',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=18',
      url: 'https://static.wyrin.dev/christmas/18-farting-around.mp3',
    ),
    Track(
      title: 'Jingle Bells (Calm)',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=19',
      url: 'https://static.wyrin.dev/christmas/19-jingle-bells-calm.mp3',
    ),
    Track(
      title: 'Krampus Workshop',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=20',
      url: 'https://static.wyrin.dev/christmas/20-krampus-workshop.mp3',
    ),
    Track(
      title: 'Wintery loop',
      artist: 'Uncommon Ear',
      artwork: 'https://picsum.photos/400/400?seed=21',
      url: 'https://static.wyrin.dev/christmas/21-wintery-loop.mp3',
    ),
    Track(
      title: 'Silent Night',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=22',
      url: 'https://static.wyrin.dev/christmas/22-silent-night.mp3',
    ),
    Track(
      title: 'Angels We Have Heard on High',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=23',
      url:
          'https://static.wyrin.dev/christmas/23-angels-we-have-heard-on-high.mp3',
    ),
    Track(
      title: 'What Child is This',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=24',
      url: 'https://static.wyrin.dev/christmas/24-what-child-is-this.mp3',
    ),
    Track(
      title: 'Angels We Have Heard on High',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=25',
      url:
          'https://static.wyrin.dev/christmas/25-angels-we-have-heard-on-high.mp3',
    ),
    Track(
      title: 'Oh, Little Town of Bethlehem',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=26',
      url:
          'https://static.wyrin.dev/christmas/26-oh-little-town-of-bethlehem.mp3',
    ),
    Track(
      title: 'It Came Upon a Midnight Clear',
      artist: 'Kevin MacLeod',
      artwork: 'https://picsum.photos/400/400?seed=27',
      url:
          'https://static.wyrin.dev/christmas/27-it-came-upon-a-midnight-clear.mp3',
    ),
  ];

  List<Track> get _playlist => _christmasPlaylist;

  Track get current => _playlist[_currentIndex];

  String _appVersion = '';
  late final _ExamplePlayerAdapter _adapter;

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
    _adapter = _ExamplePlayerAdapter(this);
    _availableActions = {
      MediaAction.play,
      MediaAction.pause,
      MediaAction.skipToNext,
      MediaAction.skipToPrevious,
      MediaAction.seekTo,
      MediaAction.stop,
      MediaAction.rewind,
      MediaAction.fastForward,
      _shuffleAction,
      _repeatAction,
    };
    _listenMediaSessionActions();
    _listenAudioPlayerEvents();
    _applyPlayerAudioContext();
    _start();
  }

  /// The media library and handlers are set up in any case. Started in the background by Android
  /// Auto (the app was closed), the session is only activated once something is asked to play: an
  /// active session would make this the app Android Auto resumes, taking over from what was playing.
  Future<void> _start() async {
    await _plugin.setMediaLibrary(getChildren: _libraryChildren);
    if (await _plugin.wasStartedInBackground()) {
      debugPrint('Started in the background: waiting to be asked to play');
      return;
    }
    await _activate();
  }

  Future<void>? _activating;

  /// Activates the session first if the app was started in the background. Requests arriving
  /// together (a pick and the play that follows it) share one activation, in order.
  Future<void> _ensureActive() {
    if (_active) return Future.value();
    return _activating ??= _activate().whenComplete(() => _activating = null);
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(() {
          _appVersion = 'v${info.version}';
        });
      }
    } catch (_) {
      // Fallback or ignore in test / unsupported environments
    }
  }

  void _listenMediaSessionActions() {
    _plugin.bind(_adapter);
  }

  void _listenAudioPlayerEvents() {
    for (final s in _audioSubscriptions) {
      s.cancel();
    }
    _audioSubscriptions.clear();

    _audioSubscriptions.add(_audioPlayer.onDurationChanged.listen((Duration d) {
      if (mounted) {
        setState(() {
          _currentDuration = d;
          if (d > Duration.zero) _isBuffering = false;
        });
        _updateAll();
      }
    }));

    _audioSubscriptions.add(_audioPlayer.onPositionChanged.listen((p) {
      if (mounted) {
        if (_isDragging) return;
        if (DateTime.now().difference(_lastSeekTime).inMilliseconds < 500) {
          return;
        }

        final wasBuffering = _isBuffering;
        setState(() {
          _position = p;
          if (!_isSwitchingTrack) _isBuffering = false;
        });
        if (wasBuffering && !_isBuffering) _updatePlayback();
      }
    }));

    _audioSubscriptions.add(_audioPlayer.onPlayerComplete.listen((event) {
      if (_repeatMode == 2) {
        _replayTrack();
      } else {
        _next();
      }
    }));

    _audioSubscriptions.add(_audioPlayer.onPlayerStateChanged.listen((state) {
      final start = _pendingStart;
      if (state == PlayerState.playing && start != null) {
        _pendingStart = null;
        // Report the new position right away, so the car and the notification don't show the start.
        _audioPlayer.seek(start).then((_) {
          if (mounted) setState(() => _position = start);
          _updatePlayback();
        });
      }
      if (mounted) {
        setState(() {
          if (state == PlayerState.playing) {
            _status = PlaybackStatus.playing;
            _isBuffering = _currentDuration == Duration.zero;
            _isSwitchingTrack = false;
          } else if (state == PlayerState.paused) {
            _status = PlaybackStatus.paused;
            // Only stop buffering if we actually have metadata/duration
            if (_currentDuration > Duration.zero) _isBuffering = false;
          } else if (state == PlayerState.completed ||
              state == PlayerState.stopped) {
            _status = PlaybackStatus.idle;
            _isBuffering = false;
          }
        });
        _updatePlayback();
      }
    }));
  }

  /// With "Handle Audio Focus" on, the plugin owns audio focus, so the players must not request it
  /// themselves: two focus requests in one app knock each other out, and a navigation prompt would
  /// duck the player's own request instead of pausing.
  Future<void> _applyPlayerAudioContext() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final context = AudioContext(
      android: AudioContextAndroid(
        audioFocus: _handlesInterruptions
            ? AndroidAudioFocus.none
            : AndroidAudioFocus.gain,
        contentType: _pauseWhenDucked
            ? AndroidContentType.speech
            : AndroidContentType.music,
      ),
    );
    for (final player in _players) {
      await player.setAudioContext(context);
    }
  }

  /// The demo media library: a "Demo library" folder holding the playlist.
  Future<List<MediaLibraryItem>> _libraryChildren(String parentId) async {
    debugPrint('Media library: children of $parentId');
    if (parentId == MediaLibraryItem.rootId) {
      return const [
        MediaLibraryItem(
            id: 'demo',
            title: 'Demo library',
            isBrowsable: true,
            isPlayable: false),
      ];
    }
    if (parentId == 'demo') {
      return [
        for (var i = 0; i < _playlist.length; i++)
          MediaLibraryItem(
            id: 'track-$i',
            title: _playlist[i].title,
            subtitle: _playlist[i].artist,
            artworkUri: _playlist[i].artwork,
          ),
      ];
    }
    return const [];
  }

  void _showMessage(String message) {
    debugPrint(message);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// A media browser picked a library item, or Android Auto resumes the saved one at [start].
  Future<void> _playFromMediaId(String mediaId, {Duration? start}) async {
    _showMessage(start == null
        ? 'Media library: play $mediaId'
        : 'Resuming $mediaId at ${start.inSeconds}s');
    await _ensureActive();
    final index = int.tryParse(mediaId.replaceFirst('track-', ''));
    if (index == null || index < 0 || index >= _playlist.length) return;
    if (index == _currentIndex && _loadedUrl == current.url && start == null) {
      // The track that's already loaded (Android Auto re-sends it when it reconnects): continue it.
      if (_status != PlaybackStatus.playing) _play();
      return;
    }
    _playIndex(index, start: start);
  }

  /// Tells the plugin what to resume if Android Auto (or Bluetooth) asks while the app is closed.
  void _saveResumption() {
    _plugin.setResumptionItem(
      MediaLibraryItem(
        id: 'track-$_currentIndex',
        title: current.title,
        subtitle: current.artist,
        artworkUri: current.artwork,
      ),
      position: _pendingStart ?? _position,
    );
  }

  /// A voice request ("play song 3 on ..."): the first title containing the query, else the first track.
  Future<void> _playFromSearch(String query) async {
    _showMessage('Voice request: "$query"');
    await _ensureActive();
    final q = query.toLowerCase().trim();
    final index = q.isEmpty
        ? 0
        : _playlist.indexWhere((t) => t.title.toLowerCase().contains(q));
    _playIndex(index < 0 ? 0 : index);
  }

  Future<void> _activate() async {
    _listenMediaSessionActions();
    await _plugin.activate();
    await _plugin.setSkipIntervals(forwardSeconds: 10, backwardSeconds: 10);
    if (!mounted) return;
    setState(() {
      _active = true;
      _status = PlaybackStatus.paused;
    });
    await Future.wait([
      _updateAvailableActions(),
      _updateAll(),
    ]);

    _positionSyncTimer?.cancel();
    _positionSyncTimer =
        Timer.periodic(const Duration(seconds: 10), (timer) async {
      if (_status == PlaybackStatus.playing && !_isBuffering && !_isDragging) {
        final pos = await _audioPlayer.getCurrentPosition();
        if (pos != null && mounted) {
          _position = pos;
        }
        _updatePlayback();
      }
    });
  }

  Future<void> _updateAvailableActions() async {
    if (!_active) return;

    if (_availableActions == null) {
      _adapter.syncAvailableActions(null);
      return;
    }

    final hasShuffle = _availableActions!.any((a) => a.name == 'shuffle');
    final hasRepeat = _availableActions!.any((a) => a.name == 'repeat');
    final hasPrev = _availableActions!.contains(MediaAction.skipToPrevious);
    final hasNext = _availableActions!.contains(MediaAction.skipToNext);
    final hasRewind = _availableActions!.contains(MediaAction.rewind);
    final hasFastForward = _availableActions!.contains(MediaAction.fastForward);
    final hasStop = _availableActions!.contains(MediaAction.stop);

    if (_layoutMode == ActionSlotLayoutMode.symmetrical) {
      final slots = <MediaAction>[
        if (hasRepeat) _repeatAction,
        if (hasPrev)
          MediaAction.skipToPrevious
        else if (hasRewind)
          MediaAction.rewind,
        MediaAction.play,
        if (hasNext)
          MediaAction.skipToNext
        else if (hasFastForward)
          MediaAction.fastForward,
        if (hasShuffle) _shuffleAction else if (hasStop) MediaAction.stop,
      ];
      _adapter.syncAvailableActions(_availableActions);
      _adapter.syncActionLayout(ActionSlotLayout(slots));
    } else {
      final slots = <MediaAction>[
        if (hasPrev)
          MediaAction.skipToPrevious
        else if (hasRewind)
          MediaAction.rewind,
        MediaAction.play,
        if (hasNext)
          MediaAction.skipToNext
        else if (hasFastForward)
          MediaAction.fastForward,
        if (hasRepeat) _repeatAction,
        if (hasShuffle) _shuffleAction,
      ];
      _adapter.syncAvailableActions(_availableActions);
      _adapter.syncActionLayout(ActionSlotLayout(slots));
    }
  }

  Future<void> _deactivate() async {
    _seekDebounce?.cancel();
    _positionSyncTimer?.cancel();
    await _plugin.setBackgroundKeepAlive(false);
    _plugin.unbind();
    await _plugin.deactivate();
    await _audioPlayer.stop();
    setState(() {
      _active = false;
      _status = PlaybackStatus.idle;
      _isBuffering = false;
      _position = Duration.zero;
      _isSwitchingTrack = false;
      _handlesInterruptions = false;
      _backgroundKeepAlive = false;
      _loadedUrl = null;
    });
  }

  void handleSeekAction(Duration newPosition) {
    final bool wasPlaying = _status == PlaybackStatus.playing;
    if (mounted) {
      setState(() {
        _position = newPosition;
        _lastSeekTime = DateTime.now();
      });
    }
    _updatePlayback();
    _seekDebounce?.cancel();
    _seekDebounce = Timer(const Duration(milliseconds: 200), () async {
      if (mounted) {
        try {
          await _audioPlayer.seek(newPosition);
          if (wasPlaying && _audioPlayer.state != PlayerState.playing) {
            await _audioPlayer.resume();
          }
        } catch (_) {}
      }
    });
  }

  Future<void> _attemptPlay() async {
    for (int i = 0; i < 2; i++) {
      try {
        await _audioPlayer.play(UrlSource(current.url));
        return;
      } catch (e) {
        debugPrint("Play attempt ${i + 1} failed: $e");
        if (e.toString().contains('AbortError') ||
            e.toString().contains('interrupted')) {
          rethrow;
        }
        if (i == 1) rethrow;

        // On Windows, if attempt 1 fails (e.g., Failed to set source), the native
        // player instance is often hopelessly corrupted and won't emit further events.
        // We must switch to our alternate clean player before attempt 2.
        _currentPlayerIndex = (_currentPlayerIndex + 1) % 2;
        await _audioPlayer.stop().catchError((_) {});
        _listenAudioPlayerEvents();

        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  Future<void> _play() async {
    final bool wasError = _hasError;
    setState(() {
      _hasError = false;
      if (_status != PlaybackStatus.playing) _isBuffering = true;
    });
    _updatePlayback(); // Ensure buffering state is sent immediately
    try {
      if (wasError ||
          _loadedUrl != current.url ||
          _audioPlayer.source == null) {
        _loadedUrl = current.url;
        await _attemptPlay();
      } else {
        await _audioPlayer.resume();
      }
    } catch (e) {
      debugPrint("Play error: $e");
      if (e.toString().contains('AbortError') ||
          e.toString().contains('interrupted')) {
        if (mounted) {
          setState(() {
            _isBuffering = false;
            if (_status == PlaybackStatus.playing) {
              _status = PlaybackStatus.paused;
            }
          });
          _updatePlayback();
        }
        return;
      }
      _handleError();
    }
  }

  Future<void> _pause() async {
    try {
      await _audioPlayer.pause();
      final pos = await _audioPlayer.getCurrentPosition();
      if (pos != null && mounted && _pendingStart == null) {
        _position = pos;
      }
    } catch (_) {}
    _saveResumption();
  }

  Future<void> _stop() async {
    _seekDebounce?.cancel();
    await _pause();
    await _audioPlayer.stop();
    if (mounted) {
      setState(() {
        _position = Duration.zero;
        _status = PlaybackStatus.idle;
        _isBuffering = false;
        _loadedUrl = null;
      });
    }
  }

  Future<void> _next() async {
    int nextIndex;
    if (_isShuffle && _playlist.length > 1) {
      do {
        nextIndex = _random.nextInt(_playlist.length);
      } while (nextIndex == _currentIndex);
    } else {
      nextIndex = (_currentIndex + 1) % _playlist.length;
    }
    _playIndex(nextIndex, pushHistory: true);
  }

  Future<void> _prev() async {
    if (_position.inSeconds >= 5 || (_history.isEmpty && _isShuffle)) {
      await _audioPlayer.seek(Duration.zero);
      return;
    }

    int prevIndex;
    if (_history.isNotEmpty) {
      prevIndex = _history.removeLast();
    } else {
      prevIndex = (_currentIndex - 1 + _playlist.length) % _playlist.length;
    }
    _playIndex(prevIndex, pushHistory: false);
  }

  void _toggleShuffle() {
    setState(() {
      _isShuffle = !_isShuffle;
    });
    _updateAvailableActions();
  }

  void _toggleRepeat() {
    setState(() {
      if (_repeatMode == 0) {
        _repeatMode = 2; // Repeat One
      } else if (_repeatMode == 2) {
        _repeatMode = 1; // Repeat All
      } else {
        _repeatMode = 0; // Off
      }
    });
    _updateAvailableActions();
    _updatePlayback();
  }

  /// Switches to track [newIndex]; a resumed track continues from [start] once it is playing.
  void _playIndex(int newIndex,
      {bool pushHistory = true, Duration? start}) async {
    _pendingStart = start != null && start > Duration.zero ? start : null;
    if (pushHistory) {
      _history.add(_currentIndex);
      if (_history.length > 10) {
        _history.removeAt(0);
      }
    }

    _seekDebounce?.cancel();
    // Use ping-pong players to avoid Windows Media Foundation bugs where the old source
    // gets accidentally resumed for a split second during rapid track switches.
    final oldPlayer = _audioPlayer;
    oldPlayer.pause().catchError((_) {});

    _currentPlayerIndex = (_currentPlayerIndex + 1) % 2;
    _listenAudioPlayerEvents();

    final versionAtStart = ++_trackVersion;

    setState(() {
      _isSwitchingTrack = true;
      _currentIndex = newIndex;
      _position = start ?? Duration.zero;
      _currentDuration = Duration.zero;
      _isBuffering = true;
      _hasError = false;
      _status = PlaybackStatus.buffering;
      _loadedUrl = current.url;
    });
    _updateAll();
    _saveResumption();

    Future.delayed(const Duration(milliseconds: 300), () async {
      if (_trackVersion != versionAtStart) return;

      try {
        await _attemptPlay();
      } catch (e) {
        debugPrint("Change track error: $e");
        if (e.toString().contains('AbortError') ||
            e.toString().contains('interrupted')) {
          if (mounted && _trackVersion == versionAtStart) {
            setState(() {
              _isBuffering = false;
            });
            _updatePlayback();
          }
          return;
        }
        _handleError();
      }
    });
  }

  Future<void> _replayTrack() async {
    setState(() {
      _position = Duration.zero;
      _isBuffering = true;
      _hasError = false;
      _status = PlaybackStatus.buffering;
    });
    _updatePlayback();
    try {
      await _attemptPlay();
    } catch (_) {
      _handleError();
    }
  }

  void _handleError() {
    if (!mounted) return;
    setState(() {
      _hasError = true;
      _isBuffering = false;
      _isSwitchingTrack = false;
      _status = PlaybackStatus.error;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Failed to load ${current.title}')));
  }

  Future<void> _updateAll() async {
    if (!_active) return;
    _adapter.sync();
  }

  Future<void> _updatePlayback() async {
    if (!_active) return;
    _adapter.sync();
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    for (final s in _audioSubscriptions) {
      s.cancel();
    }
    _audioSubscriptions.clear();
    _seekDebounce?.cancel();
    _positionSyncTimer?.cancel();
    for (final p in _players) {
      p.dispose();
    }
    super.dispose();
  }

  String _format(Duration d) {
    if (_isBuffering || _isSwitchingTrack) return "--:--";
    String two(int n) => n.toString().padLeft(2, '0');
    return "${two(d.inMinutes)}:${two(d.inSeconds % 60)}";
  }

  @override
  Widget build(BuildContext context) {
    final track = current;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_appVersion.isEmpty
            ? "Example Player"
            : "Example Player $_appVersion"),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 800;

          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  flex: 1,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 500),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ArtworkWidget(
                              track: track,
                              trackVersion: _trackVersion,
                              colorScheme: colorScheme,
                            ),
                            const SizedBox(height: 32),
                            ..._buildPlayerControls(
                                track, colorScheme, textTheme),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 1,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 500),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              "Media Session Settings",
                              style: textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 32),
                            SettingsPanel(
                              active: _active,
                              onActivate: _activate,
                              onDeactivate: _deactivate,
                              availableActions: _availableActions,
                              onActionsChanged: (actions) {
                                setState(() => _availableActions = actions);
                                _updateAvailableActions();
                              },
                              layoutMode: _layoutMode,
                              onLayoutModeChanged: (mode) {
                                setState(() => _layoutMode = mode);
                                _updateAvailableActions();
                              },
                              shuffleAction: _shuffleAction,
                              repeatAction: _repeatAction,
                              handlesInterruptions: _handlesInterruptions,
                              onHandleInterruptionsChanged: (val) {
                                setState(() => _handlesInterruptions = val);
                                _plugin.setAutoHandleInterruptions(val,
                                    pauseWhenDucked: _pauseWhenDucked);
                                _applyPlayerAudioContext();
                              },
                              pauseWhenDucked: _pauseWhenDucked,
                              onPauseWhenDuckedChanged: (val) {
                                setState(() => _pauseWhenDucked = val);
                                _plugin.setAutoHandleInterruptions(
                                    _handlesInterruptions,
                                    pauseWhenDucked: val);
                                _applyPlayerAudioContext();
                              },
                              backgroundKeepAlive: _backgroundKeepAlive,
                              onBackgroundKeepAliveChanged: (val) {
                                setState(() => _backgroundKeepAlive = val);
                                _plugin.setBackgroundKeepAlive(val);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ArtworkWidget(
                      track: track,
                      trackVersion: _trackVersion,
                      colorScheme: colorScheme,
                    ),
                    const SizedBox(height: 32),
                    ..._buildPlayerControls(track, colorScheme, textTheme),
                    const SizedBox(height: 32),
                    const Divider(),
                    const SizedBox(height: 32),
                    Text(
                      "Media Session Settings",
                      style: textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    SettingsPanel(
                      active: _active,
                      onActivate: _activate,
                      onDeactivate: _deactivate,
                      availableActions: _availableActions,
                      onActionsChanged: (actions) {
                        setState(() => _availableActions = actions);
                        _updateAvailableActions();
                      },
                      layoutMode: _layoutMode,
                      onLayoutModeChanged: (mode) {
                        setState(() => _layoutMode = mode);
                        _updateAvailableActions();
                      },
                      shuffleAction: _shuffleAction,
                      repeatAction: _repeatAction,
                      handlesInterruptions: _handlesInterruptions,
                      onHandleInterruptionsChanged: (val) {
                        setState(() => _handlesInterruptions = val);
                        _plugin.setAutoHandleInterruptions(val,
                            pauseWhenDucked: _pauseWhenDucked);
                        _applyPlayerAudioContext();
                      },
                      pauseWhenDucked: _pauseWhenDucked,
                      onPauseWhenDuckedChanged: (val) {
                        setState(() => _pauseWhenDucked = val);
                        _plugin.setAutoHandleInterruptions(
                            _handlesInterruptions,
                            pauseWhenDucked: val);
                        _applyPlayerAudioContext();
                      },
                      backgroundKeepAlive: _backgroundKeepAlive,
                      onBackgroundKeepAliveChanged: (val) {
                        setState(() => _backgroundKeepAlive = val);
                        _plugin.setBackgroundKeepAlive(val);
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildPlayerControls(
      Track track, ColorScheme colorScheme, TextTheme textTheme) {
    return [
      Text(
        track.title,
        style: textTheme.headlineMedium?.copyWith(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.bold,
        ),
        textAlign: TextAlign.center,
        maxLines: 2,
      ),
      const SizedBox(height: 8),
      Text(
        track.artist,
        style: textTheme.titleMedium?.copyWith(
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 32),
      // Playback Progress
      SizedBox(
        height: 20,
        child: (_isBuffering ||
                _isSwitchingTrack ||
                (_status == PlaybackStatus.playing &&
                    _currentDuration <= Duration.zero))
            ? Center(
                child: LinearProgressIndicator(
                  minHeight: 12.0,
                  borderRadius: BorderRadius.circular(6.0),
                ),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth <= 0) return const SizedBox.shrink();
                  return SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 12,
                      padding: EdgeInsets.zero,
                      overlayShape: SliderComponentShape.noOverlay,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 8.0,
                      ),
                    ),
                    child: (() {
                      final double durationMs =
                          _currentDuration.inMilliseconds.toDouble();
                      final double positionMs =
                          _position.inMilliseconds.toDouble();
                      // Ensure max is always at least 1.0 and greater than min (0.0)
                      final double safeMax = durationMs > 0 ? durationMs : 1.0;
                      // Ensure value is strictly within [0.0, safeMax]
                      final double safeValue = positionMs.clamp(0.0, safeMax);

                      return Slider(
                        value: safeValue,
                        min: 0.0,
                        max: safeMax,
                        onChangeStart: (_hasError ||
                                _currentDuration <= Duration.zero ||
                                (_availableActions != null &&
                                    !_availableActions!
                                        .contains(MediaAction.seekTo)))
                            ? null
                            : (v) {
                                setState(() {
                                  _isDragging = true;
                                  if (_status == PlaybackStatus.playing ||
                                      _status == PlaybackStatus.buffering) {
                                    _shouldResumeAfterDrag = true;
                                    _audioPlayer.pause();
                                  } else {
                                    _shouldResumeAfterDrag = false;
                                  }
                                });
                              },
                        onChanged: (_hasError ||
                                _currentDuration <= Duration.zero ||
                                (_availableActions != null &&
                                    !_availableActions!
                                        .contains(MediaAction.seekTo)))
                            ? null
                            : (v) {
                                setState(() {
                                  _position = Duration(milliseconds: v.toInt());
                                });
                              },
                        onChangeEnd: (_hasError ||
                                _currentDuration <= Duration.zero ||
                                (_availableActions != null &&
                                    !_availableActions!
                                        .contains(MediaAction.seekTo)))
                            ? null
                            : (v) async {
                                final newPosition =
                                    Duration(milliseconds: v.toInt());
                                await _audioPlayer.seek(newPosition);
                                if (_shouldResumeAfterDrag) {
                                  await _audioPlayer.resume();
                                }
                                setState(() {
                                  _isDragging = false;
                                  _position = newPosition;
                                  _lastSeekTime = DateTime.now();
                                });
                                _updatePlayback();
                              },
                      );
                    })(),
                  );
                },
              ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_format(_position), style: textTheme.labelMedium),
            Text(
              _format(_currentDuration),
              style: textTheme.labelMedium,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      // Unified control row
      SizedBox(
        height: 64,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlayerToggleButton(
              isOn: _repeatMode != 0,
              enabled: _active,
              onTap: _toggleRepeat,
              icon: _repeatMode == 2
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              normalWidth: 40,
              pressedWidth: 50,
              colorScheme: colorScheme,
            ),
            const SizedBox(width: 6),
            PlayerActionButton(
              onTap: _prev,
              icon: Icons.skip_previous_rounded,
              isFilled: false,
              normalWidth: 64,
              pressedWidth: 80,
              squeezed: _playPressed,
              colorScheme: colorScheme,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: PlayerActionButton(
                onTap: (_isBuffering || _isSwitchingTrack)
                    ? null
                    : () {
                        if (_hasError || _status != PlaybackStatus.playing) {
                          _play();
                        } else {
                          _pause();
                        }
                      },
                icon: _status == PlaybackStatus.playing
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                isFilled: true,
                normalWidth: null,
                pressedWidth: null,
                onPressChanged: (v) => setState(() => _playPressed = v),
                colorScheme: colorScheme,
              ),
            ),
            const SizedBox(width: 6),
            PlayerActionButton(
              onTap: _next,
              icon: Icons.skip_next_rounded,
              isFilled: false,
              normalWidth: 64,
              pressedWidth: 80,
              squeezed: _playPressed,
              colorScheme: colorScheme,
            ),
            const SizedBox(width: 6),
            PlayerToggleButton(
              isOn: _isShuffle,
              enabled: _active,
              onTap: _toggleShuffle,
              icon: Icons.shuffle_rounded,
              normalWidth: 40,
              pressedWidth: 50,
              colorScheme: colorScheme,
            ),
          ],
        ),
      ),
    ];
  }
}

/// A custom application-level adapter mapping the example app's players
/// state to the [FlutterMediaSession] plugin.
class _ExamplePlayerAdapter implements MediaSessionAdapter {
  final _PlayerHomeState state;
  FlutterMediaSession? _session;
  StreamSubscription? _actionSubscription;

  _ExamplePlayerAdapter(this.state);

  @override
  void bind(FlutterMediaSession session) {
    _session = session;
    _actionSubscription =
        FlutterMediaSessionPlatform.instance.onMediaAction.listen((action) {
      switch (action.name) {
        case 'play':
          // Controllers send play after picking an item; the track is already starting then.
          state._ensureActive().then((_) {
            if (!state._isSwitchingTrack) state._play();
          });
          break;
        case 'pause':
          if (action.isInterruption) {
            state._showMessage('Paused by an interruption');
          }
          state._pause();
          break;
        case 'playFromMediaId':
          if (action.mediaId != null) {
            state._playFromMediaId(action.mediaId!,
                start: action.isResumption
                    ? (action.startPosition ?? Duration.zero)
                    : null);
          }
          break;
        case 'playFromSearch':
          state._playFromSearch(action.query ?? '');
          break;
        case 'stop':
          state._stop();
          break;
        case 'skipToNext':
          state._next();
          break;
        case 'skipToPrevious':
          state._prev();
          break;
        case 'rewind':
          final newPos = state._position - const Duration(seconds: 10);
          state.handleSeekAction(
              newPos < Duration.zero ? Duration.zero : newPos);
          break;
        case 'fastForward':
          final newPos = state._position + const Duration(seconds: 10);
          state.handleSeekAction(newPos > state._currentDuration
              ? state._currentDuration
              : newPos);
          break;
        case 'seekTo':
          if (action.seekPosition != null) {
            state.handleSeekAction(action.seekPosition!);
          }
          break;
        default:
          if (action.name == 'shuffle') {
            if (state.mounted) state._toggleShuffle();
          } else if (action.name == 'repeat') {
            if (state.mounted) state._toggleRepeat();
          }
          break;
      }
    });
  }

  @override
  void unbind() {
    _actionSubscription?.cancel();
    _actionSubscription = null;
    _session = null;
  }

  /// Synchronizes all metadata and playback states to the system controls.
  void sync() {
    if (_session == null) return;

    FlutterMediaSessionPlatform.instance.updateMetadata(
      MediaMetadata(
        title: state.current.title,
        artist: state.current.artist,
        album: 'SoundHelix Demo',
        artworkUri: state.current.artwork,
        duration: state._currentDuration,
      ),
    );

    PlaybackStatus status = state._status;
    if (state._isBuffering || state._isSwitchingTrack) {
      status = PlaybackStatus.buffering;
    }

    FlutterMediaSessionPlatform.instance.updatePlaybackState(
      PlaybackState(
        status: status,
        position: state._position,
        repeatMode: MediaRepeatMode.values[state._repeatMode],
        shuffleModeEnabled: state._isShuffle,
      ),
    );
  }

  /// Synchronizes available system actions.
  void syncAvailableActions(Set<MediaAction>? actions) {
    if (_session == null) return;
    FlutterMediaSessionPlatform.instance.updateAvailableActions(actions);
  }

  /// Synchronizes customizable action slot layout.
  void syncActionLayout(ActionSlotLayout layout) {
    if (_session == null) return;
    FlutterMediaSessionPlatform.instance.setActionLayout(layout);
  }
}
