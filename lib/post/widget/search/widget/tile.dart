import 'dart:math';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/translate/translate.dart';
import 'package:flutter/material.dart';

class PostImageTile extends StatelessWidget {
  const PostImageTile({
    super.key,
    required this.post,
    this.size,
    this.fit,
    this.showProgress,
    this.withLowRes,
    this.onTap,
    this.bottomBar,
  });

  final Post post;
  final VoidCallback? onTap;
  final PostImageSize? size;
  final BoxFit? fit;
  final bool? showProgress;
  final bool? withLowRes;
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    if (isSkeleton(context)) {
      final CardThemeData card = Theme.of(context).cardTheme;
      final ShapeBorder? shape = card.shape;
      return Padding(
        padding: card.margin ?? const EdgeInsets.all(4),
        child: Bone(
          width: double.infinity,
          height: double.infinity,
          borderRadius: shape is RoundedRectangleBorder
              ? shape.borderRadius
              : BorderRadius.circular(AppStyle.of(context).smallRadius),
        ),
      );
    }

    bool? previewGifAutoplay;
    try {
      previewGifAutoplay =
          post.ext == 'gif' &&
          context.read<Settings>().previewAutoplayGifs.value;
    } on Object {
      previewGifAutoplay = false;
    }
    bool previewVideoAutoplay = false;
    try {
      previewVideoAutoplay =
          post.type == PostType.video &&
          context.read<Settings>().previewAutoplayVideos.value;
    } on Object {
      previewVideoAutoplay = false;
    }
    return GachaGuard(
      post: post,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: SelectionItemOverlay(
          item: post,
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: PostTileOverlay(
                      post: post,
                      child: ContentHero(
                        tag: post.link,
                        content: FittedContent(
                          fit: fit ?? BoxFit.cover,
                          aspectRatio: post.aspectRatio,
                        ),
                        child: previewVideoAutoplay
                            ? PreviewVideoAutoplay(post: post, fit: fit)
                            : PostImageWidget(
                                post: post,
                                size: previewGifAutoplay == true
                                    ? PostImageSize.file
                                    : (size ?? PostImageSize.sample),
                                fit: fit ?? BoxFit.cover,
                                showProgress: showProgress ?? false,
                                withLowRes: withLowRes ?? false,
                                cacheSize: context
                                    .watch<ImageCacheSize?>()
                                    ?.size,
                              ),
                      ),
                    ),
                  ),
                  if (bottomBar != null) bottomBar!,
                ],
              ),
              Positioned(top: 0, right: 0, child: PostImageTag(post: post)),
              if (onTap != null)
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class PostImageTag extends StatelessWidget {
  const PostImageTag({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final bool isUpvoted = (post.vote ?? 0) > 0;
    final bool isFavorited = post.isFavorited;
    final Widget? mediaMark = post.ext == 'gif'
        ? const ColoredBox(
            color: Colors.black45,
            child: Icon(Icons.gif, color: Colors.white, size: 20),
          )
        : post.type == PostType.video
        ? const ColoredBox(
            color: Colors.black45,
            child: Icon(Icons.play_arrow, color: Colors.white, size: 20),
          )
        : null;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PostNoteBadge(postId: post.id),
        if (isUpvoted)
          const ColoredBox(
            color: Colors.black45,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 2),
              child: Icon(
                Icons.check,
                color: Colors.deepOrangeAccent,
                size: 18,
              ),
            ),
          ),
        if (isFavorited)
          const ColoredBox(
            color: Colors.black45,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 2),
              child: Icon(Icons.favorite, color: Colors.pinkAccent, size: 18),
            ),
          ),
        ?mediaMark,
      ],
    );
  }
}

class PostTileOverlay extends StatelessWidget {
  const PostTileOverlay({super.key, required this.post, required this.child});

  final PostSummary post;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (postFileIcon(context, post)) {
    final IconData icon => Center(
      child: Icon(icon, color: dimTextColor(context)),
    ),
    null => child,
  };
}

class PostInfoBar extends StatelessWidget {
  const PostInfoBar({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return IconTheme(
      data: Theme.of(context).iconTheme.copyWith(size: 16),
      child: ColoredBox(
        color: Theme.of(context).cardColor,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(post.score.toString()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(
                            post.score >= 0
                                ? Icons.arrow_upward
                                : Icons.arrow_downward,
                            color: switch (post.vote) {
                              1 => Colors.deepOrange,
                              -1 => Colors.blue,
                              _ => null,
                            },
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(post.favCount.toString()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(
                            Icons.favorite,
                            color: post.isFavorited ? Colors.pinkAccent : null,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${post.commentCount}'),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(Icons.comment),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(post.rating.name.toUpperCase()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: post.rating.icon,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void defaultPushPostDetail(BuildContext context, Post post) {
  int? cacheSize = context.read<ImageCacheSize>().size;
  final params = context.read<PostParamsController?>();
  final filter = context.read<PostFilter?>();
  Navigator.of(context).push(
    DismissRoute<void>(
      builder: (context) => ImageCacheSizeProvider(
        size: cacheSize,
        child: PostRouteScope(
          params: params,
          filter: filter,
          child: params != null
              ? PostDetailGallery(initialPostId: post.id)
              : PostDetail(post: post),
        ),
      ),
    ),
  );
}

class PostTile extends StatelessWidget {
  const PostTile({super.key, required this.post, this.onTap});

  final Post post;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PostImageTile(
      post: post,
      onTap: onTap ?? () => defaultPushPostDetail(context, post),
      bottomBar: ValueListenableBuilder<bool>(
        valueListenable: context.watch<Settings>().showPostInfo,
        builder: (context, value, child) =>
            value ? PostInfoBar(post: post) : const SizedBox(),
      ),
    );
  }
}

class PostComicTile extends StatelessWidget {
  const PostComicTile({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: post.aspectRatio,
      child: PostImageTile(
        post: post,
        size: post.type == PostType.video
            ? PostImageSize.sample
            : PostImageSize.file,
        withLowRes: true,
        showProgress: false,
        onTap: () => defaultPushPostDetail(context, post),
      ),
    );
  }
}

class PostFeedTile extends StatelessWidget {
  const PostFeedTile({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    int? cacheSize = context.read<ImageCacheSize>().size;

    Widget actions() {
      return Dimmed(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.comment),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => PostCommentsPage(postId: post.id),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(post.commentCount.toString()),
              ],
            ),
            MutationBuilder(
              mutation: context.watch<Client>().posts.useVote(id: post.id),
              builder: (context, state, mutate) {
                final client = context.watch<Client>();
                final messenger = ScaffoldMessenger.of(context);
                final enabled = client.hasLogin && !state.isLoading;

                return VoteDisplay(
                  vote: post.vote,
                  score: post.score,
                  onUpvote: enabled
                      ? (isLiked) async {
                          if ((await mutate((
                            upvote: true,
                            replace: !isLiked,
                          ))).isError) {
                            messenger.showSnackBar(
                              SnackBar(
                                duration: const Duration(seconds: 1),
                                content: Text(
                                  'Failed to upvote Post #${post.id}',
                                ),
                              ),
                            );
                            return isLiked;
                          }
                          return !isLiked;
                        }
                      : null,
                  onDownvote: enabled
                      ? (isLiked) async {
                          if ((await mutate((
                            upvote: false,
                            replace: !isLiked,
                          ))).isError) {
                            messenger.showSnackBar(
                              SnackBar(
                                duration: const Duration(seconds: 1),
                                content: Text(
                                  'Failed to downvote Post #${post.id}',
                                ),
                              ),
                            );
                            return isLiked;
                          }
                          return !isLiked;
                        }
                      : null,
                );
              },
            ),
            Row(
              children: [
                FavoriteButton(post: post),
                const SizedBox(width: 4),
                Text(post.favCount.toString()),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: () => Share.text(
                context,
                context.read<Client>().withHost(post.link),
              ),
            ),
          ],
        ),
      );
    }

    Widget menu() {
      return PopupMenuButton<VoidCallback>(
        icon: Icon(Icons.more_vert, color: dimTextColor(context)),
        iconSize: 18,
        onSelected: (value) => value(),
        itemBuilder: (context) => [
          if (post.file != null)
            PopupMenuTile(
              value: () => postDownloadingNotification(context, {post}),
              title: 'Download'.tr,
              icon: Icons.file_download,
            ),
          PopupMenuTile(
            value: () => launch(context.read<Client>().withHost(post.link)),
            title: 'Browse'.tr,
            icon: Icons.open_in_browser,
          ),
        ],
      );
    }

    Widget image() {
      final params = context.read<PostParamsController?>();
      final filter = context.read<PostFilter?>();
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 400),
        child: AspectRatio(
          aspectRatio: max(post.aspectRatio, 0.9),
          child: PostImageTile(
            post: post,
            onTap: () => Navigator.of(context).push(
              DismissRoute<void>(
                builder: (context) => ImageCacheSizeProvider(
                  size: cacheSize,
                  child: PostRouteScope(
                    params: params,
                    filter: filter,
                    child: params != null
                        ? PostFullscreenGallery(initialPostId: post.id)
                        : PostFullscreen(post: post),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(4),
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => defaultPushPostDetail(context, post),
            child: Padding(
              padding: const EdgeInsets.all(8).copyWith(bottom: 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 4),
                      Expanded(
                        child: TimedText(
                          created: post.createdAt,
                          child: DefaultTextStyle(
                            style: Theme.of(context).textTheme.bodyMedium!
                                .copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                            child: ArtistName(post: post),
                          ),
                        ),
                      ),
                      menu(),
                    ],
                  ),
                  if (post.description.isNotEmpty)
                    TranslatableHost(
                      text: post.description,
                      builder: (context, translation) => Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TranslationOriginal(
                                    category: TranslationCategory.description,
                                    entry: translation,
                                    original: DText(
                                      post.description.ellipse(200),
                                    ),
                                  ),
                                  TranslationDisplay(
                                    entry: translation,
                                    compact: true,
                                    category: TranslationCategory.description,
                                  ),
                                  TranslationButton(
                                    entry: translation,
                                    compact: true,
                                    category: TranslationCategory.description,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  image(),
                  const SizedBox(height: 8),
                  actions(),
                ],
              ),
            ),
          ),
        ),
        const Divider(indent: 8, endIndent: 8),
      ],
    );
  }
}
