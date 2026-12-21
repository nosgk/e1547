import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:rxdart/rxdart.dart';

class VideoButton extends StatelessWidget {
  const VideoButton({super.key, required this.player, this.size = 54});

  final VideoPlayer player;
  final double size;

  @override
  Widget build(BuildContext context) {
    ScaffoldFrameController? frameController = ScaffoldFrame.maybeOf(context);
    return SubStream<List<bool>>(
      create: () => CombineLatestStream.list([
        player.stream.playing.startWith(player.state.playing),
        player.stream.buffering.startWith(player.state.buffering),
        player.initialized.startWith(player.isInitialized),
      ]),
      keys: [player],
      builder: (context, states) => SubAnimationController(
        duration: defaultAnimationDuration,
        keys: [player],
        builder: (context, animationController) => AnimatedBuilder(
          animation: Listenable.merge([frameController]),
          builder: (context, child) {
            final [playing, buffering, initialized] =
                states.data ??
                [
                  player.state.playing,
                  player.state.buffering,
                  player.isInitialized,
                ];

            if (player.failed) return const SizedBox.shrink();

            bool loading = !initialized || buffering;
            bool alwaysVisible = !playing || loading;
            bool shown = alwaysVisible || (frameController?.visible ?? false);
            bool showPlayButton = !playing || (playing && !loading);

            return ScaffoldFrameChild(
              shown: shown,
              child: Material(
                clipBehavior: Clip.antiAlias,
                shape: const CircleBorder(),
                color: Colors.black26,
                child: IconButton(
                  iconSize: size,
                  onPressed: () {
                    if (player.state.playing) {
                      frameController?.cancel();
                      player.pause();
                    } else {
                      player.play();
                      frameController?.hideFrame(
                        duration: const Duration(milliseconds: 500),
                      );
                    }
                  },
                  icon: SizedBox(
                    width: size,
                    height: size,
                    child: CrossFade(
                      showChild: showPlayButton,
                      duration: const Duration(milliseconds: 100),
                      secondChild: const Center(
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: HexagonalLoadingIndicator(),
                        ),
                      ),
                      child: SubValue<StreamSubscription<bool>>(
                        create: () {
                          if (player.state.playing) {
                            animationController.forward();
                          } else {
                            animationController.reverse();
                          }
                          return player.stream.playing.listen((event) {
                            if (event) {
                              animationController.forward();
                            } else {
                              animationController.reverse();
                            }
                          });
                        },
                        keys: [player, animationController],
                        dispose: (value) => value.cancel(),
                        builder: (context, _) => AnimatedBuilder(
                          animation: animationController,
                          builder: (context, child) => AnimatedIcon(
                            icon: AnimatedIcons.play_pause,
                            progress: animationController,
                            size: size,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Formats a playback speed as its panel label: `1×`, `1.5×`.
String videoSpeedLabel(double rate) => rate == rate.roundToDouble()
    ? '${rate.toInt()}×'
    : '${rate.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '')}×';

class VideoBar extends StatefulWidget {
  const VideoBar({super.key, required this.player, this.post});

  final VideoPlayer player;
  final Post? post;

  @override
  State<VideoBar> createState() => _VideoBarState();
}

class _VideoBarState extends State<VideoBar> {
  bool playing = false;
  bool seeking = false;
  bool _wasPlayingBeforeScrub = false;
  double? _scrubFraction;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Duration buffer = Duration.zero;

  static bool get _is32BitAndroid => switch (Abi.current()) {
    Abi.androidArm || Abi.androidIA32 => true,
    _ => false,
  };
  static final int _maxPreviewFrames = _is32BitAndroid ? 12 : 24;
  static final int _maxPreviewBytes = (_is32BitAndroid ? 8 : 24) * 1024 * 1024;
  final LinkedHashMap<int, Uint8List> _previewFrames = LinkedHashMap();
  int _previewBytes = 0;
  DateTime? _lastPreviewCapture;
  int? _lastPreviewSecond;
  Timer? _previewDebounceTimer;
  bool _capturingPreview = false;
  int _previewEpoch = 0;

  List<StreamSubscription> subscriptions = [];

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant VideoBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player == widget.player) return;
    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();
    _resetScrubState();
    _subscribe();
  }

  void _resetScrubState() {
    seeking = false;
    _scrubFraction = null;
    _previewDebounceTimer?.cancel();
    _previewDebounceTimer = null;
    _lastPreviewSecond = null;
    _previewFrames.clear();
    _previewBytes = 0;
    _previewEpoch++;
  }

  void _subscribe() {
    playing = widget.player.state.playing;
    position = widget.player.state.position;
    duration = widget.player.state.duration;
    buffer = widget.player.state.buffer;
    subscriptions.addAll([
      widget.player.stream.playing.listen((event) {
        if (mounted) setState(() => playing = event);
      }),
      widget.player.stream.completed.listen((event) {
        if (mounted) setState(() => position = Duration.zero);
      }),
      widget.player.stream.position.listen((event) {
        if (!mounted || seeking) return;
        if (event != duration &&
            position.inSeconds == event.inSeconds &&
            (event - position).inMilliseconds.abs() < 200) {
          return;
        }
        setState(() => position = event);
      }),
      widget.player.stream.duration.listen((event) {
        if (mounted) setState(() => duration = event);
      }),
      widget.player.stream.buffer.listen((event) {
        if (!mounted) return;
        if ((event - buffer).abs() > const Duration(milliseconds: 500) ||
            event == duration) {
          setState(() => buffer = event);
        }
      }),
    ]);
  }

  void _schedulePreviewCapture(Duration target) {
    final int sec = target.inSeconds;
    if (_previewFrames.containsKey(sec)) {
      final Uint8List cached = _previewFrames.remove(sec)!;
      _previewFrames[sec] = cached;
      return;
    }
    if (_lastPreviewSecond == sec) return;
    _previewDebounceTimer?.cancel();
    _previewDebounceTimer = Timer(const Duration(milliseconds: 260), () {
      if (!mounted || !seeking) return;
      unawaited(_capturePreviewAt(target));
    });
  }

  Future<void> _capturePreviewAt(Duration target) async {
    if (_capturingPreview) return;
    final int sec = target.inSeconds;
    if (_previewFrames.containsKey(sec)) {
      final Uint8List cached = _previewFrames.remove(sec)!;
      _previewFrames[sec] = cached;
      return;
    }
    final DateTime now = DateTime.now();
    if (_lastPreviewCapture != null &&
        now.difference(_lastPreviewCapture!) <
            const Duration(milliseconds: 400)) {
      return;
    }
    _capturingPreview = true;
    _lastPreviewCapture = now;
    _lastPreviewSecond = sec;
    final int epoch = _previewEpoch;
    try {
      if (_previewEpoch != epoch) return;
      await widget.player.seek(target);
      if (_previewEpoch != epoch || !mounted) return;
      final Uint8List? shot = await widget.player.screenshot();
      if (_previewEpoch != epoch || !mounted) return;
      if (shot == null || shot.isEmpty) return;
      setState(() {
        _previewFrames[sec] = shot;
        _previewBytes += shot.length;
        while (_previewFrames.length > _maxPreviewFrames ||
            _previewBytes > _maxPreviewBytes) {
          final Uint8List? evicted = _previewFrames.remove(
            _previewFrames.keys.first,
          );
          if (evicted == null) break;
          _previewBytes -= evicted.length;
        }
      });
    } on Object {
      // Ignore screenshot failures on unsupported backends or uninitialized players.
    } finally {
      _capturingPreview = false;
    }
  }

  @override
  void dispose() {
    _previewDebounceTimer?.cancel();
    for (final s in subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _stepFrame(int direction) =>
      stepVideoFrame(widget.player, direction);

  Future<void> _saveFrame() => saveVideoFrame(context, widget.player);

  Widget _buildSeekPreview(BuildContext context, double maxWidth) {
    const double previewWidth = 144;
    const double previewHeight = 81;
    final double fraction = (_scrubFraction ?? 0).clamp(0.0, 1.0);
    final double available = math.max(0, maxWidth - previewWidth - 24);
    final double left = 12 + available * fraction;
    final Uint8List? frame = _previewFrames[position.inSeconds];

    return SizedBox(
      width: maxWidth,
      height: previewHeight + 28,
      child: Stack(
        children: [
          Positioned(
            left: left,
            bottom: 0,
            child: Container(
              width: previewWidth,
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white24),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black45,
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: previewWidth,
                    height: previewHeight,
                    child: frame != null
                        ? Image.memory(
                            frame,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            cacheWidth:
                                (144 * MediaQuery.devicePixelRatioOf(context))
                                    .round(),
                          )
                        : widget.post != null
                        ? PostImageWidget(
                            post: widget.post!,
                            size: PostImageSize.preview,
                            fit: BoxFit.cover,
                            showProgress: false,
                          )
                        : const ColoredBox(
                            color: Colors.black54,
                            child: Center(
                              child: Icon(
                                Icons.movie_outlined,
                                color: Colors.white54,
                              ),
                            ),
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      videoTime(position),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ScaffoldFrameChild(
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (seeking &&
                  duration > Duration.zero &&
                  _scrubFraction != null) ...[
                _buildSeekPreview(context, constraints.maxWidth),
                const SizedBox(height: 8),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const VideoServiceVolumeControl(),
                    const SizedBox(width: 4),
                    Text(videoTime(position)),
                    Flexible(
                      child: Slider(
                        max: duration.inMilliseconds.toDouble(),
                        value: position.inMilliseconds.toDouble().clamp(
                          0.0,
                          duration.inMilliseconds.toDouble(),
                        ),
                        secondaryTrackValue: buffer.inMilliseconds
                            .toDouble()
                            .clamp(0.0, duration.inMilliseconds.toDouble()),
                        onChangeStart: (e) {
                          _wasPlayingBeforeScrub = widget.player.state.playing;
                          if (_wasPlayingBeforeScrub) {
                            unawaited(widget.player.pause());
                          }
                          setState(() {
                            seeking = true;
                            _scrubFraction = duration.inMilliseconds > 0
                                ? (e / duration.inMilliseconds).clamp(0.0, 1.0)
                                : 0.0;
                          });
                          ScaffoldFrame.maybeOf(
                            context,
                          )?.toggleFrame(shown: true);
                        },
                        onChanged: duration.inMilliseconds > 0
                            ? (e) {
                                final Duration target = Duration(
                                  milliseconds: e ~/ 1,
                                );
                                setState(() {
                                  position = target;
                                  _scrubFraction = (e / duration.inMilliseconds)
                                      .clamp(0.0, 1.0);
                                });
                                _schedulePreviewCapture(target);
                              }
                            : null,
                        onChangeEnd: (e) {
                          final Duration target = Duration(
                            milliseconds: e ~/ 1,
                          );
                          _previewDebounceTimer?.cancel();
                          _previewDebounceTimer = null;
                          _previewEpoch++;
                          setState(() {
                            seeking = false;
                            _scrubFraction = null;
                          });
                          unawaited(widget.player.seek(target));
                          if (_wasPlayingBeforeScrub) {
                            unawaited(widget.player.play());
                          }
                          _wasPlayingBeforeScrub = false;
                          ScaffoldFrame.maybeOf(
                            context,
                          )?.toggleFrame(shown: false);
                        },
                      ),
                    ),
                    Text(videoTime(duration)),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: Navigator.of(context).maybePop,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.fullscreen_exit,
                          size: 24,
                          color: Theme.of(context).iconTheme.color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Previous frame'.tr,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.skip_previous),
                    onPressed: () => _stepFrame(-1),
                  ),
                  IconButton(
                    tooltip: 'Next frame'.tr,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.skip_next),
                    onPressed: () => _stepFrame(1),
                  ),
                  IconButton(
                    tooltip: 'Save frame'.tr,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.photo_camera_outlined),
                    onPressed: _saveFrame,
                  ),
                  VideoPlaybackButton(post: widget.post),
                  if (widget.post?.hasVideoQualities ?? false)
                    VideoQualityButton(post: widget.post!),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact speed label button that opens [showVideoPlaybackDialog] for speed
/// (and quality when inside a [PostVideoQualityScope]).
class VideoPlaybackButton extends StatelessWidget {
  const VideoPlaybackButton({super.key, this.post, this.fontSize = 13});

  final Post? post;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final VideoService? service = context.watch<VideoService?>();
    if (service == null) return const SizedBox.shrink();
    final double rate = service.playbackRate;
    return Tooltip(
      message: 'Playback settings'.tr,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          ScaffoldFrame.maybeOf(context)?.toggleFrame(shown: true);
          showVideoPlaybackDialog(context, post: post);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Text(
            videoSpeedLabel(rate),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.92),
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              shadows: const [Shadow(blurRadius: 4)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows a combined playback speed & quality selector dialog.
Future<void> showVideoPlaybackDialog(BuildContext context, {Post? post}) {
  const List<double> speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  final Settings? settings = context.read<Settings?>();
  final VideoService service = context.read<VideoService>();
  final PostVideoQualityController? qualityController = context
      .read<PostVideoQualityController?>();
  final bool hasQualities =
      post != null && post.hasVideoQualities && qualityController != null;
  final String? currentUrl = hasQualities
      ? (post.resolvedVideoUrl(context) ?? post.file)
      : null;

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text('Playback settings'.tr),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
          child: Text(
            'Playback speed'.tr,
            style: Theme.of(dialogContext).textTheme.titleSmall,
          ),
        ),
        for (final double speed in speeds)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(videoSpeedLabel(speed)),
            trailing: (service.playbackRate - speed).abs() < 0.01
                ? Icon(
                    Icons.check,
                    color: Theme.of(dialogContext).colorScheme.primary,
                  )
                : null,
            onTap: () {
              if (settings != null) {
                settings.videoPlaybackSpeed.value = speed;
              }
              Navigator.of(dialogContext).pop();
            },
          ),
        if (hasQualities) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
            child: Text(
              'Video quality'.tr,
              style: Theme.of(dialogContext).textTheme.titleSmall,
            ),
          ),
          for (final entry in post.sortedVideoVariants)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              title: Text(videoVariantLabel(entry.key, entry.value)),
              trailing: entry.value == currentUrl
                  ? Icon(
                      Icons.check,
                      color: Theme.of(dialogContext).colorScheme.primary,
                    )
                  : null,
              onTap: () {
                qualityController.value = entry.value;
                Navigator.of(dialogContext).pop();
              },
            ),
          if (post.file != null)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              title: Text(
                post.ext.isEmpty
                    ? 'Source'.tr
                    : '${'Source'.tr} · ${post.ext.toLowerCase()}',
              ),
              trailing: post.file == currentUrl
                  ? Icon(
                      Icons.check,
                      color: Theme.of(dialogContext).colorScheme.primary,
                    )
                  : null,
              onTap: () {
                qualityController.value = post.file!;
                Navigator.of(dialogContext).pop();
              },
            ),
        ],
      ],
    ),
  );
}

/// Compact always-visible seek bar for inline (non-fullscreen) players:
/// a draggable progress slider with elapsed and total time, frame-step,
/// frame capture, speed, and quality controls.
class InlineVideoBar extends StatefulWidget {
  const InlineVideoBar({super.key, required this.player, this.post});

  final VideoPlayer player;
  final Post? post;

  @override
  State<InlineVideoBar> createState() => _InlineVideoBarState();
}

class _InlineVideoBarState extends State<InlineVideoBar> {
  bool seeking = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Duration buffer = Duration.zero;

  List<StreamSubscription> subscriptions = [];

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant InlineVideoBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player == widget.player) return;
    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();
    _subscribe();
  }

  void _subscribe() {
    position = widget.player.state.position;
    duration = widget.player.state.duration;
    buffer = widget.player.state.buffer;
    subscriptions.addAll([
      widget.player.stream.completed.listen((event) {
        if (mounted) {
          setState(() => position = Duration.zero);
        }
      }),
      widget.player.stream.position.listen((event) {
        if (!mounted || seeking) return;
        if (position.inSeconds == event.inSeconds &&
            (event - position).inMilliseconds.abs() < 250) {
          return;
        }
        setState(() => position = event);
      }),
      widget.player.stream.duration.listen((event) {
        if (mounted) setState(() => duration = event);
      }),
      widget.player.stream.buffer.listen((event) {
        if (mounted) setState(() => buffer = event);
      }),
    ]);
  }

  @override
  void dispose() {
    for (final s in subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double max = duration.inMilliseconds.toDouble();
    if (max <= 0) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.bottomCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous frame'.tr,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: Colors.white.withValues(alpha: 0.9),
                icon: const Icon(Icons.skip_previous),
                onPressed: () => stepVideoFrame(widget.player, -1),
              ),
              IconButton(
                tooltip: 'Save frame'.tr,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: Colors.white.withValues(alpha: 0.9),
                icon: const Icon(Icons.photo_camera_outlined),
                onPressed: () => saveVideoFrame(context, widget.player),
              ),
              IconButton(
                tooltip: 'Next frame'.tr,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: Colors.white.withValues(alpha: 0.9),
                icon: const Icon(Icons.skip_next),
                onPressed: () => stepVideoFrame(widget.player, 1),
              ),
              VideoPlaybackButton(post: widget.post, fontSize: 12),
              if (widget.post?.hasVideoQualities ?? false)
                VideoQualityButton(
                  post: widget.post!,
                  iconSize: 18,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
            ],
          ),
          SizedBox(
            height: 28,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    videoTime(position),
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.9),
                      shadows: const [Shadow(blurRadius: 4)],
                    ),
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2.5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                    child: Slider(
                      max: max,
                      value: position.inMilliseconds.toDouble().clamp(0.0, max),
                      secondaryTrackValue: buffer.inMilliseconds
                          .toDouble()
                          .clamp(0.0, max),
                      onChangeStart: (e) {
                        setState(() => seeking = true);
                        widget.player.pause();
                      },
                      onChanged: (e) {
                        setState(
                          () => position = Duration(milliseconds: e ~/ 1),
                        );
                      },
                      onChangeEnd: (e) async {
                        await widget.player.seek(
                          Duration(milliseconds: e ~/ 1),
                        );
                        await widget.player.play();
                        if (mounted) {
                          setState(() => seeking = false);
                        }
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    videoTime(duration),
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.9),
                      shadows: const [Shadow(blurRadius: 4)],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Per-frame seek distance derived from the video's fps (falls back to 24).
Duration videoFrameStep(VideoPlayer player) {
  final double? fps = player.state.tracks.video
      .map((track) => track.fps)
      .whereType<double>()
      .where((fps) => fps > 1 && fps < 240)
      .firstOrNull;
  final int micros = ((1000000 / (fps ?? 24)).round()).clamp(1000, 200000);
  return Duration(microseconds: micros);
}

/// Pauses [player] and seeks by one frame in [direction].
Future<void> stepVideoFrame(VideoPlayer player, int direction) async {
  final Duration current = player.state.position;
  final Duration target = videoSeekTarget(
    position: current,
    duration: player.state.duration,
    offset: videoFrameStep(player) * direction,
  );
  if (target == current) return;
  await player.pause();
  await player.seek(target);
}

/// Captures the current frame as a PNG and saves it through the downloader.
Future<void> saveVideoFrame(BuildContext context, VideoPlayer player) async {
  final messenger = ScaffoldMessenger.of(context);
  final Uint8List? bytes = await player.screenshot(format: 'image/png');
  if (bytes == null) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not capture frame'.tr)),
    );
    return;
  }
  final File file = File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}e1547-frame-${DateTime.now().millisecondsSinceEpoch}.png',
  );
  await file.writeAsBytes(bytes, flush: true);
  try {
    await FileDownloader.downloadImage(file: file, directory: null);
    messenger.showSnackBar(SnackBar(content: Text('Frame saved'.tr)));
  } on FileDownloadException {
    messenger.showSnackBar(SnackBar(content: Text('Could not save frame'.tr)));
  } finally {
    if (file.existsSync()) await file.delete();
  }
}

const Duration videoSeekStep = Duration(seconds: 10);

Duration videoSeekTarget({
  required Duration position,
  required Duration duration,
  required Duration offset,
}) {
  final target = position + offset;
  if (target < Duration.zero) return Duration.zero;
  if (duration > Duration.zero && target > duration) return duration;
  return target;
}

String videoTime(Duration duration) {
  final String minutes = duration.inMinutes
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  final String seconds = duration.inSeconds
      .remainder(60)
      .toString()
      .padLeft(2, '0');
  if (duration.inHours > 0) return '${duration.inHours}:$minutes:$seconds';
  return '$minutes:$seconds';
}

class VideoGesture extends StatefulWidget {
  const VideoGesture({super.key, required this.forward, required this.player});

  final bool forward;
  final VideoPlayer player;

  @override
  State<VideoGesture> createState() => _VideoGestureState();
}

class _VideoGestureState extends State<VideoGesture>
    with SingleTickerProviderStateMixin {
  late AnimationController animationController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  late final CurvedAnimation fadeAnimation = CurvedAnimation(
    parent: animationController,
    curve: Curves.easeInOut,
  );
  int combo = 0;
  Timer? comboReset;

  @override
  void dispose() {
    comboReset?.cancel();
    fadeAnimation.dispose();
    animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: () async {
        Duration current = widget.player.state.position;
        Duration target = videoSeekTarget(
          position: current,
          duration: widget.player.state.duration,
          offset: widget.forward ? videoSeekStep : -videoSeekStep,
        );
        if (target == current) return;

        setState(() {
          combo++;
        });

        widget.player.seek(target);
        comboReset?.cancel();
        comboReset = Timer(
          const Duration(milliseconds: 900),
          () => setState(() => combo = 0),
        );
        try {
          await animationController.forward().orCancel;
          await animationController.reverse().orCancel;
        } on TickerCanceled {
          // Widget unmounted mid-animation.
        }
      },
      child: FadeTransition(
        opacity: fadeAnimation,
        child: Stack(
          children: [
            IconMessage(
              icon: Icon(
                widget.forward ? Icons.fast_forward : Icons.fast_rewind,
                color: Colors.white,
              ),
              title: Text(
                '{count} seconds'.trArgs({
                  'count': '${videoSeekStep.inSeconds * combo}',
                }),
                style: const TextStyle(color: Colors.white),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                double size = constraints.maxHeight * 2;
                return AnimatedBuilder(
                  animation: fadeAnimation,
                  builder: (context, child) => Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        right: widget.forward
                            ? null
                            : constraints.maxWidth * 0.2,
                        left: widget.forward
                            ? constraints.maxWidth * 0.2
                            : null,
                        child: Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            color: Theme.of(context).splashColor,
                            borderRadius: widget.forward
                                ? BorderRadius.only(
                                    topLeft: Radius.circular(size),
                                    bottomLeft: Radius.circular(size),
                                  )
                                : BorderRadius.only(
                                    topRight: Radius.circular(size),
                                    bottomRight: Radius.circular(size),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

enum _ActiveGestureKind { brightness, volume, seek, speed }

class VideoGestures extends StatefulWidget {
  const VideoGestures({super.key, required this.player, required this.child});

  final Widget child;
  final VideoPlayer player;

  @override
  State<VideoGestures> createState() => _VideoGesturesState();
}

class _VideoGesturesState extends State<VideoGestures> {
  _ActiveGestureKind? _activeKind;
  double _brightness = 0.5;
  double _volume = 1;
  Duration? _seekTarget;
  Duration _seekDelta = Duration.zero;
  Duration? _seekBase;
  double? _speedBeforeBoost;
  Timer? _hudClearTimer;
  bool _brightnessTouched = false;

  @override
  void dispose() {
    _hudClearTimer?.cancel();
    if (_speedBeforeBoost != null) {
      unawaited(widget.player.setRate(_speedBeforeBoost!));
    }
    if (_brightnessTouched) {
      unawaited(PlayerPlatform.setBrightness(-1));
    }
    super.dispose();
  }

  void _scheduleHudClear() {
    _hudClearTimer?.cancel();
    _hudClearTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() {
        _activeKind = null;
        _seekTarget = null;
        _seekDelta = Duration.zero;
      });
    });
  }

  Future<void> _startBrightnessDrag() async {
    _hudClearTimer?.cancel();
    _brightness = await PlayerPlatform.getBrightness();
    if (!mounted) return;
    setState(() => _activeKind = _ActiveGestureKind.brightness);
  }

  void _updateBrightnessDrag(double dy, double height) {
    if (height <= 0) return;
    final double next = (_brightness - dy / height).clamp(0.0, 1.0);
    setState(() {
      _brightness = next;
      _activeKind = _ActiveGestureKind.brightness;
    });
    _brightnessTouched = true;
    unawaited(PlayerPlatform.setBrightness(next));
  }

  Future<void> _startVolumeDrag() async {
    _hudClearTimer?.cancel();
    final double? sysVol = await PlayerPlatform.getVolume();
    _volume = sysVol ?? (widget.player.state.volume / 100.0).clamp(0.0, 1.0);
    if (!mounted) return;
    setState(() => _activeKind = _ActiveGestureKind.volume);
  }

  void _updateVolumeDrag(double dy, double height) {
    if (height <= 0) return;
    final double next = (_volume - dy / height).clamp(0.0, 1.0);
    setState(() {
      _volume = next;
      _activeKind = _ActiveGestureKind.volume;
    });
    unawaited(() async {
      final bool handled = await PlayerPlatform.setVolume(next);
      if (!handled) {
        await widget.player.setVolume(next * 100.0);
      }
    }());
  }

  void _startSeekDrag() {
    if (widget.player.state.duration <= Duration.zero) return;
    _hudClearTimer?.cancel();
    _seekBase = widget.player.state.position;
    setState(() {
      _activeKind = _ActiveGestureKind.seek;
      _seekTarget = widget.player.state.position;
      _seekDelta = Duration.zero;
    });
  }

  void _updateSeekDrag(double dx, double width) {
    if (_activeKind != _ActiveGestureKind.seek || width <= 0) return;
    final Duration total = widget.player.state.duration;
    if (total <= Duration.zero) return;
    final int spanMs = math.min(
      const Duration(seconds: 90).inMilliseconds,
      total.inMilliseconds,
    );
    final Duration step = Duration(milliseconds: (dx / width * spanMs).round());
    final Duration nextDelta = _seekDelta + step;
    final Duration base = _seekBase ?? widget.player.state.position;
    final Duration target = videoSeekTarget(
      position: base,
      duration: total,
      offset: nextDelta,
    );
    setState(() {
      _seekDelta = target - base;
      _seekTarget = target;
    });
  }

  void _endSeekDrag() {
    if (_activeKind != _ActiveGestureKind.seek) return;
    if (_seekTarget case final Duration target) {
      unawaited(widget.player.seek(target));
    }
    _scheduleHudClear();
  }

  void _startSpeedBoost() {
    _hudClearTimer?.cancel();
    final double current = widget.player.state.rate;
    _speedBeforeBoost ??= current;
    final double boosted = current >= 1.5 ? math.min(3, current * 1.5) : 2;
    unawaited(widget.player.setRate(boosted));
    setState(() => _activeKind = _ActiveGestureKind.speed);
  }

  void _endSpeedBoost() {
    if (_speedBeforeBoost case final double previous) {
      _speedBeforeBoost = null;
      unawaited(widget.player.setRate(previous));
    }
    if (_activeKind == _ActiveGestureKind.speed) {
      setState(() => _activeKind = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        alignment: Alignment.center,
        children: [
          widget.child,
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _startSeekDrag(),
              onHorizontalDragUpdate: (d) =>
                  _updateSeekDrag(d.delta.dx, constraints.maxWidth),
              onHorizontalDragEnd: (_) => _endSeekDrag(),
              onHorizontalDragCancel: _endSeekDrag,
              onLongPressStart: (_) => _startSpeedBoost(),
              onLongPressEnd: (_) => _endSpeedBoost(),
              onLongPressCancel: _endSpeedBoost,
              child: Row(
                children: [
                  Expanded(
                    flex: 35,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragStart: (_) => _startBrightnessDrag(),
                      onVerticalDragUpdate: (d) => _updateBrightnessDrag(
                        d.delta.dy,
                        constraints.maxHeight,
                      ),
                      onVerticalDragEnd: (_) => _scheduleHudClear(),
                      onVerticalDragCancel: _scheduleHudClear,
                      child: VideoGesture(
                        forward: false,
                        player: widget.player,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 30,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: () {
                        if (widget.player.state.playing) {
                          unawaited(widget.player.pause());
                        } else {
                          unawaited(widget.player.play());
                        }
                      },
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Expanded(
                    flex: 35,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragStart: (_) => _startVolumeDrag(),
                      onVerticalDragUpdate: (d) =>
                          _updateVolumeDrag(d.delta.dy, constraints.maxHeight),
                      onVerticalDragEnd: (_) => _scheduleHudClear(),
                      onVerticalDragCancel: _scheduleHudClear,
                      child: VideoGesture(forward: true, player: widget.player),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_activeKind != null) _buildHud(context),
        ],
      ),
    );
  }

  Widget _buildHud(BuildContext context) {
    final Widget content = switch (_activeKind!) {
      _ActiveGestureKind.brightness => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _brightness < 0.35
                ? Icons.brightness_low
                : _brightness < 0.7
                ? Icons.brightness_medium
                : Icons.brightness_high,
            color: Colors.white,
            size: 20,
          ),
          const SizedBox(width: 8),
          Text(
            '${(_brightness * 100).round()}%',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      _ActiveGestureKind.volume => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _volume <= 0.01
                ? Icons.volume_off
                : _volume < 0.5
                ? Icons.volume_down
                : Icons.volume_up,
            color: Colors.white,
            size: 20,
          ),
          const SizedBox(width: 8),
          Text(
            '${(_volume * 100).round()}%',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      _ActiveGestureKind.seek => Text(
        '${videoTime(_seekTarget ?? Duration.zero)} '
        '(${_seekDelta.isNegative ? '-' : '+'}'
        '${videoTime(_seekDelta.abs())})',
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      _ActiveGestureKind.speed => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.fast_forward, color: Colors.white, size: 20),
          const SizedBox(width: 6),
          Text(
            videoSpeedLabel(widget.player.state.rate),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    };

    return IgnorePointer(
      child: Align(
        alignment: _activeKind == _ActiveGestureKind.speed
            ? const Alignment(0, -0.75)
            : Alignment.center,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(20),
          ),
          child: content,
        ),
      ),
    );
  }
}

class PostVideoRoute extends StatefulWidget {
  const PostVideoRoute({
    super.key,
    required this.child,
    required this.post,
    this.stopOnDispose = true,
  });

  final Widget child;
  final Post post;
  final bool stopOnDispose;

  static PostVideoRouteState of(BuildContext context) =>
      context.findAncestorStateOfType<PostVideoRouteState>()!;

  static PostVideoRouteState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<PostVideoRouteState>();

  @override
  State<PostVideoRoute> createState() => PostVideoRouteState();
}

class PostVideoRouteState extends State<PostVideoRoute> {
  VideoPlayer? player;
  VideoService? _videos;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration>? _progressSub;
  StreamSubscription<bool>? _completedSub;
  DateTime? _lastSavedProgressAt;
  int? _leasedPostId;
  bool _wasPlaying = false;
  bool _keepPlaying = false;

  void keepPlaying() => _keepPlaying = true;

  void _syncWakelock(bool playing) {
    if (playing) {
      unawaited(VideoWakelock.enable());
    } else if (!VideoService.hasActivePlayer) {
      unawaited(VideoWakelock.disable());
    }
  }

  void _bindProgress(VideoPlayer? target, int postId) {
    _progressSub?.cancel();
    _progressSub = null;
    _completedSub?.cancel();
    _completedSub = null;
    if (target == null) return;
    _progressSub = target.stream.position.listen((pos) {
      final DateTime now = DateTime.now();
      if (_lastSavedProgressAt != null &&
          now.difference(_lastSavedProgressAt!) < const Duration(seconds: 2)) {
        return;
      }
      _lastSavedProgressAt = now;
      unawaited(
        _videos?.saveProgress(
          postId,
          position: pos,
          duration: target.state.duration,
        ),
      );
    });
    _completedSub = target.stream.completed.listen((done) {
      if (!done) return;
      unawaited(
        _videos?.saveProgress(
          postId,
          position: target.state.duration,
          duration: target.state.duration,
        ),
      );
    });
  }

  void _saveCurrentProgress(int postId, VideoPlayer held) {
    unawaited(
      _videos?.saveProgress(
        postId,
        position: held.state.position,
        duration: held.state.duration,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lease();
  }

  @override
  void didUpdateWidget(covariant PostVideoRoute oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post != widget.post) _lease();
  }

  void _lease() {
    final VideoPlayer? previous = player;
    final int? previousPostId = _leasedPostId;
    final VideoService videos = context.read<VideoService>();
    final String? targetUrl = widget.post.resolvedVideoUrl(context);
    final bool qualitySwitch =
        previous != null &&
        previousPostId == widget.post.id &&
        targetUrl != null &&
        previous.media != targetUrl;
    final Duration? seekTo = qualitySwitch
        ? (previous.state.position > Duration.zero
              ? previous.state.position
              : null)
        : (previous == null || previousPostId != widget.post.id
              ? videos.savedPositionFor(widget.post.id)
              : null);
    final bool resume = qualitySwitch && previous.state.playing;
    final VideoPlayer? next = widget.post.getVideo(
      context,
      seekTo: seekTo,
      resume: resume,
    );
    if (next == previous) {
      _leasedPostId = next != null ? widget.post.id : null;
      return;
    }
    _playingSub?.cancel();
    _playingSub = null;
    _progressSub?.cancel();
    _progressSub = null;
    _completedSub?.cancel();
    _completedSub = null;
    if (previous != null) {
      if (previousPostId != null) {
        _saveCurrentProgress(previousPostId, previous);
      }
      if (!_keepPlaying) previous.pause();
      _keepPlaying = false;
      _videos?.release(previous);
      if (!VideoService.hasActivePlayer) {
        unawaited(VideoWakelock.disable());
      }
    }
    player = next;
    _leasedPostId = next != null ? widget.post.id : null;
    _wasPlaying = false;
    if (next != null) {
      _videos = videos;
      _videos!.acquire(next);
      _syncWakelock(next.state.playing);
      _playingSub = next.stream.playing.listen(_syncWakelock);
      _bindProgress(next, widget.post.id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && player == next) _wasPlaying = next.state.playing;
      });
    }
  }

  @override
  void dispose() {
    _playingSub?.cancel();
    _playingSub = null;
    _progressSub?.cancel();
    _progressSub = null;
    _completedSub?.cancel();
    _completedSub = null;
    if (player case VideoPlayer held) {
      if (_leasedPostId != null) {
        _saveCurrentProgress(_leasedPostId!, held);
      }
      bool stop = widget.stopOnDispose && !_wasPlaying;
      VideoService? videos = _videos;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        videos?.release(held);
        if (stop || !held.isLeased) held.pause();
        if (VideoService.hasActivePlayer) {
          unawaited(VideoWakelock.enable());
        } else {
          unawaited(VideoWakelock.disable());
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(widget.post.id), child: widget.child);
}

class PostVideoWidget extends StatelessWidget {
  const PostVideoWidget({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    VideoPlayer? player = post.getVideo(context);

    Widget placeholder() {
      return PostImageWidget(
        post: post,
        size: PostImageSize.sample,
        fit: BoxFit.cover,
        showProgress: false,
        lowResCacheSize: context.watch<ImageCacheSize?>()?.size,
      );
    }

    if (player == null) return placeholder();

    return SubStream<bool>(
      create: () => player.initialized,
      keys: [player],
      builder: (context, snapshot) {
        bool initialized = snapshot.data ?? player.isInitialized;
        if (!initialized) return placeholder();
        if (player.failed) {
          final String? media = player.media;
          return AspectRatio(
            aspectRatio: post.aspectRatio,
            child: Stack(
              fit: StackFit.expand,
              children: [
                placeholder(),
                IconMessage(
                  icon: const Icon(Icons.error_outline),
                  title: Text('Failed to load video'.tr),
                  action: TextButton.icon(
                    onPressed: media == null ? null : () => player.load(media),
                    icon: const Icon(Icons.refresh),
                    label: Text('Retry'.tr),
                  ),
                ),
              ],
            ),
          );
        }
        return SubStream<double?>(
          create: () => player.displayAspectStream,
          keys: [player],
          builder: (context, aspectSnapshot) => AspectRatio(
            aspectRatio:
                aspectSnapshot.data ?? player.displayAspect ?? post.aspectRatio,
            child: Video(
              controller: player.controller,
              fill: Colors.transparent,
              controls: null,
            ),
          ),
        );
      },
    );
  }
}

/// Provides a per-post [PostVideoQualityController] and reactive
/// [PostVideoQuality] override above [PostVideoRoute].
class PostVideoQualityScope extends StatefulWidget {
  const PostVideoQualityScope({
    super.key,
    required this.postId,
    required this.child,
    this.controller,
  });

  final int postId;
  final PostVideoQualityController? controller;
  final Widget child;

  @override
  State<PostVideoQualityScope> createState() => _PostVideoQualityScopeState();
}

class _PostVideoQualityScopeState extends State<PostVideoQualityScope> {
  PostVideoQualityController? _owned;

  PostVideoQualityController get _controller => widget.controller ?? _owned!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _owned = PostVideoQualityController();
    }
  }

  @override
  void didUpdateWidget(covariant PostVideoQualityScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _owned?.dispose();
      _owned = widget.controller == null ? PostVideoQualityController() : null;
    } else if (oldWidget.postId != widget.postId && _owned != null) {
      _owned!.value = null;
    }
  }

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<PostVideoQualityController>.value(
      value: _controller,
      child: ValueListenableBuilder<String?>(
        valueListenable: _controller,
        builder: (context, url, child) => Provider<PostVideoQuality?>.value(
          value: url != null ? PostVideoQuality(url: url) : null,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Opens [showVideoQualityDialog] for [post] when inside a
/// [PostVideoQualityScope].
class VideoQualityButton extends StatelessWidget {
  const VideoQualityButton({
    super.key,
    required this.post,
    this.iconSize,
    this.color,
  });

  final Post post;
  final double? iconSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final PostVideoQualityController? controller = context
        .watch<PostVideoQualityController?>();
    if (controller == null || !post.hasVideoQualities) {
      return const SizedBox.shrink();
    }
    final String currentUrl = post.resolvedVideoUrl(context) ?? post.file!;
    return IconButton(
      tooltip: 'Video quality'.tr,
      visualDensity: VisualDensity.compact,
      iconSize: iconSize,
      color: color,
      icon: const Icon(Icons.high_quality_outlined),
      onPressed: () {
        final ScaffoldFrameController? frame = ScaffoldFrame.maybeOf(context);
        frame?.toggleFrame(shown: true);
        showVideoQualityDialog(
          context,
          post: post,
          currentUrl: currentUrl,
          onSelected: (url) => controller.value = url,
        );
      },
    );
  }
}

/// Shows a dialog listing all re-encoded video variants of [post] plus its
/// source file, sorted from lowest to highest pixel count.
Future<void> showVideoQualityDialog(
  BuildContext context, {
  required Post post,
  required String currentUrl,
  required ValueChanged<String> onSelected,
}) {
  final List<MapEntry<String, String>> variants = post.sortedVideoVariants;

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text('Video quality'.tr),
      children: [
        for (final entry in variants)
          ListTile(
            title: Text(videoVariantLabel(entry.key, entry.value)),
            trailing: entry.value == currentUrl
                ? Icon(
                    Icons.check,
                    color: Theme.of(dialogContext).colorScheme.primary,
                  )
                : null,
            onTap: () {
              onSelected(entry.value);
              Navigator.of(dialogContext).pop();
            },
          ),
        if (post.file != null)
          ListTile(
            title: Text(
              post.ext.isEmpty
                  ? 'Source'.tr
                  : '${'Source'.tr} · ${post.ext.toLowerCase()}',
            ),
            trailing: post.file == currentUrl
                ? Icon(
                    Icons.check,
                    color: Theme.of(dialogContext).colorScheme.primary,
                  )
                : null,
            onTap: () {
              onSelected(post.file!);
              Navigator.of(dialogContext).pop();
            },
          ),
      ],
    ),
  );
}
