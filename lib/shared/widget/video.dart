import 'dart:async';
import 'dart:io';

import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:media_kit/media_kit.dart';
import 'package:rxdart/rxdart.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

export 'package:media_kit_video/media_kit_video.dart';

/// Keeps the screen awake while a video plays, logging platform failures
/// instead of silently letting aggressive power managers dim the display.
class VideoWakelock {
  static final Logger _logger = Logger('VideoWakelock');

  static Future<void> enable() async {
    try {
      await WakelockPlus.enable();
    } on Object catch (e) {
      _logger.warn('Failed to enable screen wakelock', {'error': '$e'});
    }
  }

  static Future<void> disable() async {
    try {
      await WakelockPlus.disable();
    } on Object catch (e) {
      _logger.warn('Failed to release screen wakelock', {'error': '$e'});
    }
  }
}

/// Returns the true display aspect ratio from [params], honoring rotation tags.
double? displayAspectOf(VideoParams params) {
  int? width = params.dw ?? params.w;
  int? height = params.dh ?? params.h;
  if (params.rotate == 90 || params.rotate == 270) {
    final int? swap = width;
    width = height;
    height = swap;
  }
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }
  return width / height;
}

class VideoPlayer extends Player {
  VideoPlayer({super.platformPlayer, PlayerConfiguration? configuration})
    : super(
        configuration:
            configuration ??
            const PlayerConfiguration(bufferSize: 8 * 1024 * 1024),
      ) {
    applyProxy(systemProxy.value);
    _subscriptions.addAll([
      stream.videoParams.listen((event) {
        _hasParams = event.w != null && event.h != null;
        _update();
      }),
      stream.error.listen((_) {
        _failed = true;
        _update();
      }),
    ]);
    unawaited(
      controller.waitUntilFirstFrameRendered
          .then((_) {
            _rendered = true;
            _update();
          })
          .catchError((_) {}),
    );
  }

  late final VideoController _controller = VideoController(
    this,
    configuration: const VideoControllerConfiguration(scale: 0.75),
  );
  VideoController get controller => _controller;

  final List<StreamSubscription> _subscriptions = [];

  final BehaviorSubject<bool> _initialized = BehaviorSubject.seeded(false);
  Stream<bool> get initialized => _initialized.stream;

  bool get isInitialized => _initialized.value;

  double? get displayAspect =>
      _hasParams ? displayAspectOf(state.videoParams) : null;

  Stream<double?> get displayAspectStream =>
      stream.videoParams.map(displayAspectOf).distinct();

  bool _rendered = false;
  bool _hasParams = false;
  bool _failed = false;

  bool get failed => _failed;

  ProxyConfig? _appliedProxy;
  Map<String, String>? _headers;

  /// Applies the resolved Android system proxy to mpv so proxied hosts play.
  void applyProxy(ProxyConfig? proxy) {
    if (_appliedProxy == proxy) return;
    _appliedProxy = proxy;
    final Object? platformPlayer = platform;
    if (platformPlayer is NativePlayer) {
      final String value = proxy == null
          ? ''
          : 'http://${proxy.host}:${proxy.port}';
      unawaited(
        platformPlayer
            .setProperty('http-proxy', value)
            .catchError((Object _) {}),
      );
    }
  }

  String? _media;
  String? get media => _media;

  int _leases = 0;

  bool get isLeased => _leases > 0;

  void _update() {
    if (_initialized.isClosed) return;
    bool value = _failed || (_rendered && _hasParams);
    if (_initialized.value == value) return;
    _initialized.add(value);
  }

  /// Marks this player as initialized for widget tests without a native handle.
  @visibleForTesting
  void markReadyForTest() {
    _failed = false;
    _rendered = true;
    _hasParams = true;
    _update();
  }

  Future<void> load(
    String media, {
    Duration? position,
    bool play = false,
    Map<String, String>? headers,
  }) async {
    _media = media;
    _failed = false;
    _hasParams = false;
    _rendered = false;
    _headers = headers ?? _headers;
    _update();
    applyProxy(systemProxy.value);
    if (platform case NativePlayer native) {
      await native.setProperty('stream-buffer-size', '32MiB');
    }
    await open(
      Media(media, start: position, httpHeaders: _headers),
      play: play,
    );
    unawaited(
      controller.waitUntilFirstFrameRendered
          .then((_) {
            if (_media != media) return;
            _rendered = true;
            _update();
          })
          .catchError((_) {}),
    );
  }

  Future<void> unload() async {
    _media = null;
    _failed = false;
    _hasParams = false;
    _update();
    await stop();
  }

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _initialized.close();
    await super.dispose();
  }
}

class VideoService extends ChangeNotifier {
  VideoService({
    bool muteVideos = false,
    VideoPlayer Function()? createPlayer,
    ValueListenable<double>? rateSetting,
    ValueListenable<bool>? resumeSetting,
    VideoProgressStore? progressStore,
    Map<String, String> Function()? headers,
    int? maxLoaded,
  }) : _muteVideos = muteVideos,
       _createPlayer = createPlayer ?? VideoPlayer.new,
       _rateSetting = rateSetting,
       _resumeSetting = resumeSetting,
       _progressStore = progressStore,
       _headers = headers,
       maxLoaded = maxLoaded ?? _defaultMaxLoaded {
    _rateSetting?.addListener(_onRateSettingChanged);
    systemProxy.addListener(_onSystemProxyChanged);
  }

  void _onSystemProxyChanged() {
    final ProxyConfig? proxy = systemProxy.value;
    for (final VideoPlayer player in _videos.values) {
      player.applyProxy(proxy);
    }
  }

  static void ensureInitialized() => MediaKit.ensureInitialized();

  /// Pauses every loaded player (e.g. when the app lock engages).
  static void pauseAll() {
    for (final VideoPlayer player in _videos.values) {
      unawaited(player.pause());
    }
  }

  /// Whether any leased player is currently playing.
  static bool get hasActivePlayer =>
      _videos.values.any((player) => player.isLeased && player.state.playing);

  // To prevent the app from crashing due to OutOfMemoryErrors,
  // the list of all loaded videos is global.
  static final Map<String, VideoPlayer> _videos = {};

  // Disposing a Player closes the mpv wakeup callback,
  // which mpv can still invoke afterwards, aborting the process.
  static final List<VideoPlayer> _idle = [];

  final Logger _logger = Logger('Videos');

  final int maxLoaded;

  static int get _defaultMaxLoaded {
    if (!Platform.isAndroid) return 3;
    try {
      final match = RegExp(
        r'MemTotal:\s+(\d+)\s+kB',
      ).firstMatch(File('/proc/meminfo').readAsStringSync());
      final int? totalKb = match == null ? null : int.parse(match.group(1)!);
      if (totalKb == null) return 3;
      if (totalKb < 2 * 1024 * 1024) return 1;
      if (totalKb < 4 * 1024 * 1024) return 2;
      return 3;
    } on Object {
      return 3;
    }
  }

  final VideoPlayer Function() _createPlayer;
  final ValueListenable<double>? _rateSetting;
  final ValueListenable<bool>? _resumeSetting;
  final VideoProgressStore? _progressStore;
  final Map<String, String> Function()? _headers;

  bool _muteVideos;

  bool get muteVideos => _muteVideos;

  set muteVideos(bool value) {
    _muteVideos = value;
    for (final VideoPlayer player in _videos.values) {
      player.setVolume(muteVideos ? 0 : 100);
    }
    notifyListeners();
    _logger.debug('Videos muted: {muted}', {'muted': _muteVideos});
  }

  double get playbackRate => (_rateSetting?.value ?? 1.0).clamp(0.25, 4.0);

  void _applyRate(VideoPlayer player, double rate) {
    unawaited(Future<void>.sync(() => player.setRate(rate)).catchError((_) {}));
  }

  void _onRateSettingChanged() {
    final double rate = playbackRate;
    for (final VideoPlayer player in _videos.values) {
      _applyRate(player, rate);
    }
    notifyListeners();
  }

  Duration? savedPositionFor(int postId) {
    if (!(_resumeSetting?.value ?? true)) return null;
    return _progressStore?.get(postId);
  }

  Future<void> saveProgress(
    int postId, {
    required Duration position,
    required Duration duration,
  }) async {
    if (!(_resumeSetting?.value ?? true)) return;
    await _progressStore?.save(postId, position: position, duration: duration);
  }

  @override
  void dispose() {
    _rateSetting?.removeListener(_onRateSettingChanged);
    systemProxy.removeListener(_onSystemProxyChanged);
    super.dispose();
  }

  VideoPlayer getVideo(String key, {Duration? seekTo, bool resume = false}) {
    // Re-inserting moves the key to the back of the map,
    // so that eviction walks from least to most recently used.
    VideoPlayer? player = _videos.remove(key);
    if (player != null) {
      _videos[key] = player;
      player.applyProxy(systemProxy.value);
      if (seekTo != null && seekTo > Duration.zero) {
        unawaited(player.seek(seekTo));
      }
      if (resume && !player.state.playing) {
        unawaited(player.play());
      }
      return player;
    }
    while (_videos.length >= maxLoaded) {
      String? spare;
      for (final MapEntry(:key, :value) in _videos.entries) {
        if (value.isLeased) continue;
        spare = key;
        break;
      }
      if (spare == null) {
        _logger.debug('Loading {loaded} videos, all others in use', {
          'loaded': _videos.length + 1,
        });
        break;
      }
      _logger.debug('Evicting {spare}, {loaded} of {max} videos loaded', {
        'spare': spare,
        'loaded': _videos.length,
        'max': maxLoaded,
      });
      unloadVideo(spare);
    }
    player = _idle.isNotEmpty ? _idle.removeAt(0) : _createPlayer();
    _videos[key] = player;
    player.applyProxy(systemProxy.value);
    player.setPlaylistMode(PlaylistMode.single);
    player.setVolume(_muteVideos ? 0 : 100);
    _applyRate(player, playbackRate);
    unawaited(
      player.load(
        key,
        position: seekTo,
        play: resume,
        headers: _headers?.call(),
      ),
    );
    _logger.debug('Loaded {video}', {'video': key});
    return player;
  }

  /// Keeps the player out of recycling until a matching [release].
  void acquire(VideoPlayer player) => player._leases++;

  void release(VideoPlayer player) {
    if (player._leases == 0) return;
    player._leases--;
  }

  void unloadVideo(String key) {
    VideoPlayer? player = _videos.remove(key);
    if (player == null) return;
    _idle.add(player);
    player.unload();
    _logger.debug('Unloaded {video}', {'video': key});
  }
}

class VideoServiceProvider
    extends SubChangeNotifierProvider<Settings, VideoService> {
  VideoServiceProvider({super.child, TransitionBuilder? builder})
    : super(
        create: (context, settings) => VideoService(
          muteVideos: settings.muteVideos.value,
          rateSetting: settings.videoPlaybackSpeed,
          resumeSetting: settings.resumeVideoPlayback,
          progressStore: VideoProgressStore(settings.preferences),
          headers: () => {
            HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
          },
        ),
        builder: (context, child) => Consumer2<VideoService, Settings>(
          builder: (context, service, settings, child) => SubListener(
            listenable: settings.muteVideos,
            listener: () => service.muteVideos = settings.muteVideos.value,
            builder: (context) => builder?.call(context, child) ?? child!,
          ),
          child: child,
        ),
      );
}

class VideoServiceVolumeControl extends StatelessWidget {
  const VideoServiceVolumeControl({super.key});

  @override
  Widget build(BuildContext context) {
    VideoService service = context.watch<VideoService>();
    bool muted = service.muteVideos;
    return InkWell(
      onTap: () => service.muteVideos = !muted,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(
          muted ? Icons.volume_off : Icons.volume_up,
          size: 24,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Per-post video URL override chosen via the in-player quality picker.
@immutable
class PostVideoQuality {
  const PostVideoQuality({required this.url});

  final String url;

  @override
  bool operator ==(Object other) =>
      other is PostVideoQuality && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Holds the active per-post video URL override (`null` = follow settings).
class PostVideoQualityController extends ValueNotifier<String?> {
  PostVideoQualityController([super.value]);
}

enum VideoResolution {
  standard,
  high,
  full,
  ultra,
  source;

  String get title => switch (this) {
    VideoResolution.standard => 'Standard (480p)'.tr,
    VideoResolution.high => 'High (720p)'.tr,
    VideoResolution.full => 'Full (1080p)'.tr,
    VideoResolution.ultra => 'Ultra (4K)'.tr,
    VideoResolution.source => 'Source'.tr,
  };

  int get pixels => switch (this) {
    VideoResolution.standard => 640 * 480,
    VideoResolution.high => 1280 * 720,
    VideoResolution.full => 1920 * 1080,
    VideoResolution.ultra => 3840 * 2160,
    VideoResolution.source => 4096 * 2160,
  };

  /// Maps a `"WIDTHxHEIGHT"` variant key to the closest [VideoResolution].
  ///
  /// Falls back to [VideoResolution.source] when the key cannot be parsed.
  static VideoResolution fromVariantKey(String key) {
    final List<int?> parts = key.split('x').map(int.tryParse).toList();
    if (parts.length != 2 ||
        parts[0] == null ||
        parts[1] == null ||
        parts[0]! <= 0 ||
        parts[1]! <= 0) {
      return VideoResolution.source;
    }
    final int target = parts[0]! * parts[1]!;
    return VideoResolution.values.fold(
      VideoResolution.values.first,
      (best, resolution) =>
          (target - resolution.pixels).abs() < (target - best.pixels).abs()
          ? resolution
          : best,
    );
  }
}

/// Returns the lowercase extension of [url] without its query string, or `''`.
String videoUrlExtension(String url) {
  final String clean = url.split('?').first;
  final int dot = clean.lastIndexOf('.');
  final int slash = clean.lastIndexOf('/');
  return dot == -1 || dot < slash ? '' : clean.substring(dot + 1).toLowerCase();
}

/// Formats a variant entry for quality pickers (e.g. `1280x720 · mp4`).
String videoVariantLabel(String key, String url) {
  final String ext = videoUrlExtension(url);
  return ext.isEmpty ? key : '$key · $ext';
}
