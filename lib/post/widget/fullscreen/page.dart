import 'dart:async';

import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PostFullscreen extends StatefulWidget {
  const PostFullscreen({super.key, required this.post, this.quality});

  final Post post;
  final PostVideoQualityController? quality;

  @override
  State<PostFullscreen> createState() => PostFullscreenState();
}

class PostFullscreenState extends State<PostFullscreen> {
  double? _videoAspect;
  VideoPlayer? _aspectPlayer;
  StreamSubscription<double?>? _aspectSubscription;
  List<DeviceOrientation>? _appliedOrientations;
  Timer? _unlockOrientationTimer;

  @override
  void initState() {
    super.initState();
    _applyVideoRotation();
  }

  @override
  void didUpdateWidget(covariant PostFullscreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id) {
      _forgetVideoAspect();
      _applyVideoRotation();
    }
  }

  void _trackVideoAspect(VideoPlayer player) {
    if (_aspectPlayer == player) return;
    _aspectPlayer = player;
    _aspectSubscription?.cancel();
    _aspectSubscription = player.displayAspectStream.listen((aspect) {
      if (aspect == null) return;
      _applyVideoRotation(aspect);
      if (aspect != _videoAspect && mounted) {
        setState(() => _videoAspect = aspect);
      }
    });
    _videoAspect = player.displayAspect;
    if (_videoAspect != null) _applyVideoRotation(_videoAspect);
  }

  void _forgetVideoAspect() {
    _aspectSubscription?.cancel();
    _aspectSubscription = null;
    _aspectPlayer = null;
    _videoAspect = null;
  }

  void _applyVideoRotation([double? aspect]) {
    if (widget.post.type != PostType.video) return;
    final Settings? settings = context.read<Settings?>();
    if (!(settings?.rotateVideosToAspect.value ?? true)) return;
    final List<DeviceOrientation> orientations = rotationsForVideo(
      aspect ?? widget.post.aspectRatio,
    );
    if (identical(orientations, _appliedOrientations) ||
        listEquals(orientations, _appliedOrientations)) {
      return;
    }
    _appliedOrientations = orientations;
    _unlockOrientationTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      SystemChrome.setPreferredOrientations(orientations);
      _unlockOrientationTimer = Timer(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        SystemChrome.setPreferredOrientations(const []);
      });
    });
  }

  @visibleForTesting
  static List<DeviceOrientation> rotationsForVideo(double aspectRatio) {
    return aspectRatio > 1
        ? const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]
        : const [DeviceOrientation.portraitUp];
  }

  @override
  void dispose() {
    _unlockOrientationTimer?.cancel();
    _unlockOrientationTimer = null;
    _forgetVideoAspect();
    if (_appliedOrientations != null) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Post post = widget.post;
    return PostHistoryConnector(
      post: post,
      child: PostVideoQualityScope(
        postId: post.id,
        controller: widget.quality,
        child: PostVideoRoute(
          post: post,
          stopOnDispose: false,
          child: PostFullscreenFrame(
            post: post,
            child: PostImageOverlay(
              post: post,
              builder: (context) {
                switch (post.type) {
                  case PostType.image:
                    return _PostFullscreenImage(post: post);
                  case PostType.video:
                    VideoPlayer? player = post.getVideo(context);
                    if (player != null) _trackVideoAspect(player);
                    return Center(
                      child: ContentHero(
                        tag: post.link,
                        content: FittedContent(
                          fit: BoxFit.contain,
                          aspectRatio: _videoAspect ?? post.aspectRatio,
                        ),
                        child: player != null
                            ? VideoGestures(
                                player: player,
                                child: PostVideoWidget(post: post),
                              )
                            : PostVideoWidget(post: post),
                      ),
                    );
                  case PostType.unsupported:
                    // this never occurs, ImageOverlay will display instead.
                    throw StateError(
                      'PostFullscreen received an unsupported image!',
                    );
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _PostFullscreenImage extends StatefulWidget {
  const _PostFullscreenImage({required this.post});

  final Post post;

  @override
  State<_PostFullscreenImage> createState() => _PostFullscreenImageState();
}

class _PostFullscreenImageState extends State<_PostFullscreenImage> {
  final ZoomController zoom = ZoomController();
  final ImageLoadController load = ImageLoadController();

  @override
  void dispose() {
    zoom.dispose();
    load.dispose();
    super.dispose();
  }

  void onSpare(Offset spare) =>
      DismissController.maybeOf(context)?.push(spare.dy);

  void onSpareEnd(Velocity velocity) {
    final DismissController? dismiss = DismissController.maybeOf(context);
    if (dismiss != null && dismiss.release(velocity.pixelsPerSecond.dy)) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Post post = widget.post;
    final Size content = Size(post.aspectRatio, 1);
    return Stack(
      fit: StackFit.expand,
      children: [
        DismissPointers(
          child: DismissTransform(
            child: Zoomable(
              controller: zoom,
              content: content,
              onSpare: onSpare,
              onSpareEnd: onSpareEnd,
              onSpareCancel: () => DismissController.maybeOf(context)?.settle(),
              child: Center(
                child: AspectRatio(
                  aspectRatio: content.aspectRatio,
                  child: ContentHero(
                    tag: post.link,
                    content: FittedContent(
                      fit: BoxFit.contain,
                      aspectRatio: content.aspectRatio,
                    ),
                    child: PostImageWidget(
                      post: post,
                      fit: BoxFit.cover,
                      size: PostImageSize.file,
                      lowResCacheSize: context.watch<ImageCacheSize?>()?.size,
                      load: load,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        DismissFade(
          child: ImageLoadOverlay(
            load: load,
            moves: zoom.transformation,
            locate: (size) => switch (containedRect(content, size)) {
              final Rect image => MatrixUtils.transformRect(
                zoom.transformation.value,
                image,
              ),
              null => null,
            },
          ),
        ),
      ],
    );
  }
}
