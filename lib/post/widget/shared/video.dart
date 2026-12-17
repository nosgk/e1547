import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:e1547/post/post.dart';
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
                  icon: Center(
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
  void didUpdateWidget(covariant VideoBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player == widget.player) return;
    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();
    _subscribe();
  }

  void _subscribe() {
    playing = widget.player.state.playing;
    position = widget.player.state.position;
    duration = widget.player.state.duration;
    buffer = widget.player.state.buffer;
    subscriptions.addAll([
      widget.player.stream.playing.listen((event) {
        setState(() {
          playing = event;
        });
      }),
      widget.player.stream.completed.listen((event) {
        setState(() {
          position = Duration.zero;
        });
      }),
      widget.player.stream.position.listen((event) {
        if (seeking) return;
        if (position.inSeconds == event.inSeconds &&
            (event - position).inMilliseconds.abs() < 250) {
          return;
        }
        setState(() => position = event);
      }),
      widget.player.stream.duration.listen((event) {
        setState(() {
          duration = event;
        });
      }),
      widget.player.stream.buffer.listen((event) {
        setState(() {
          buffer = event;
        });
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

  Future<void> _stepFrame(int direction) =>
      stepVideoFrame(widget.player, direction);

  Future<void> _saveFrame() => saveVideoFrame(context, widget.player);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ScaffoldFrameChild(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
                        seeking = true;
                        ScaffoldFrame.maybeOf(
                          context,
                        )?.toggleFrame(shown: true);
                      },
                      onChanged: position.inMilliseconds > 0
                          ? (e) {
                              setState(() {
                                position = Duration(milliseconds: e ~/ 1);
                              });
                            }
                          : null,
                      onChangeEnd: (e) {
                        seeking = false;
                        widget.player.seek(Duration(milliseconds: e ~/ 1));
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
                      padding: const EdgeInsets.all(4),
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
                if (widget.post?.hasVideoQualities ?? false)
                  VideoQualityButton(post: widget.post!),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact always-visible seek bar for inline (non-fullscreen) players:
/// a draggable progress slider with elapsed and total time. Lives at the
/// bottom edge of the video so it does not fight the center play button.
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
  late final Animation<double> fadeAnimation = CurvedAnimation(
    parent: animationController,
    curve: Curves.easeInOut,
  );
  int combo = 0;
  Timer? comboReset;

  @override
  void dispose() {
    comboReset?.cancel();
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
        await animationController.forward();
        await animationController.reverse();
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

class VideoGestures extends StatelessWidget {
  const VideoGestures({super.key, required this.player, required this.child});

  final Widget child;
  final VideoPlayer player;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        alignment: Alignment.center,
        children: [
          child,
          Positioned.fill(
            child: Row(
              children: [
                Expanded(child: VideoGesture(forward: false, player: player)),
                SizedBox(width: constraints.maxWidth * 0.1),
                Expanded(child: VideoGesture(forward: true, player: player)),
              ],
            ),
          ),
        ],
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
  int? _leasedPostId;
  bool _wasPlaying = false;
  bool _keepPlaying = false;

  void keepPlaying() => _keepPlaying = true;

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
    final String? targetUrl = widget.post.resolvedVideoUrl(context);
    final bool qualitySwitch =
        previous != null &&
        _leasedPostId == widget.post.id &&
        targetUrl != null &&
        previous.media != targetUrl;
    final Duration? seekTo =
        qualitySwitch && previous.state.position > Duration.zero
        ? previous.state.position
        : null;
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
    if (previous != null) {
      if (!_keepPlaying) previous.pause();
      _keepPlaying = false;
      _videos?.release(previous);
    }
    player = next;
    _leasedPostId = next != null ? widget.post.id : null;
    _wasPlaying = false;
    if (next != null) {
      _videos = context.read<VideoService>();
      _videos!.acquire(next);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && player == next) _wasPlaying = next.state.playing;
      });
    }
  }

  @override
  void dispose() {
    // The lease outlives this state by a frame, so that pausing cannot land
    // on a player that has already been recycled for another video.
    if (player case VideoPlayer held) {
      bool stop = widget.stopOnDispose && !_wasPlaying;
      VideoService? videos = _videos;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        videos?.release(held);
        if (stop || !held.isLeased) held.pause();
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
        return AspectRatio(
          aspectRatio: post.aspectRatio,
          child: Video(
            controller: player.controller,
            fill: Colors.transparent,
            controls: null,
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
