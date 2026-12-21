import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class PostList extends StatelessWidget {
  const PostList({super.key, this.displayType});

  final PostDisplayType? displayType;

  @override
  Widget build(BuildContext context) => PostPageQueryBuilder(
    builder: (context, state, query) {
      final scrollController = PrimaryScrollController.of(context);
      return PullToRefresh.noted(
        onRefresh: () async {
          final List<Object>? before = query.state.data?.pages.firstOrNull;
          await query.invalidate();
          if (query.state.isError) return RefreshNote('Failed to refresh'.tr);
          if (before != null &&
              listEquals(before, query.state.data?.pages.firstOrNull)) {
            return RefreshNote('Up to date'.tr);
          }
          return null;
        },
        child: CustomScrollView(
          primary: true,
          slivers: [
            if (state.error case final error?
                when isConnectionError(error) &&
                    (state.data?.pages.isNotEmpty ?? false))
              SliverToBoxAdapter(
                child: _OfflineBanner(onRetry: query.invalidate),
              ),
            SliverPadding(
              padding: defaultListPadding,
              sliver: SliverPostList(displayType: displayType),
            ),
            SliverPadding(
              padding: defaultListPadding.copyWith(
                bottom: defaultActionListPadding.bottom,
              ),
              sliver: SliverToBoxAdapter(
                child: PostListFooter(
                  state: state,
                  query: query,
                  scrollController: scrollController,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.cloud_off, size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Offline · showing cached posts'.tr,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            TextButton(onPressed: onRetry, child: Text('Retry'.tr)),
          ],
        ),
      ),
    );
  }
}

Text postListError(Object? error) => switch (error) {
  final connectionError when isConnectionError(connectionError) => Text(
    'No connection'.tr,
  ),
  _ => Text('Failed to load posts'.tr),
};

class SliverPostList extends StatelessWidget {
  const SliverPostList({super.key, this.displayType});

  final PostDisplayType? displayType;

  @override
  Widget build(BuildContext context) => PostPageQueryBuilder(
    builder: (context, state, query) {
      final paging = state.paging.copyWith(
        hasNextPage: switch (state) {
          InfiniteQuerySuccess e => e.hasNextPage,
          _ => query.hasNextPage(),
        },
      );
      return switch (displayType ??
          context.watch<PostDisplayController?>()?.value ??
          PostDisplayType.grid) {
        PostDisplayType.grid => PostGridSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
          onRetryFirstPage: query.invalidate,
        ),
        PostDisplayType.comic => PostComicSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
          onRetryFirstPage: query.invalidate,
        ),
        PostDisplayType.timeline => PostTimelineSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
          onRetryFirstPage: query.invalidate,
        ),
      };
    },
  );
}

class PostGridSliver extends StatelessWidget {
  const PostGridSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
    this.onRetryFirstPage,
  });

  final PagingState<Object, Post> state;
  final VoidCallback fetchNextPage;
  final VoidCallback? onRetryFirstPage;

  @override
  Widget build(BuildContext context) {
    PagedChildBuilderDelegate<Post> buildBuilderDelegate(
      ItemWidgetBuilder<Post> itemBuilder,
    ) => defaultPagedChildBuilderDelegate<Post>(
      onRetry: fetchNextPage,
      onRetryFirstPage: onRetryFirstPage ?? fetchNextPage,
      onEmpty: Text('No posts'.tr),
      onError: postListError(state.error),
      onEnd: Text('No more posts'.tr),
      itemBuilder: itemBuilder,
    );

    Widget itemBuilder(context, item, index) => ImageCacheSizeProvider(
      size: TileLayout.of(context).tileSize * 2,
      child: PostTile(post: item),
    );

    return SliverObjectSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) =>
          switch (TileLayout.of(context).stagger) {
            GridQuilt.square => PagedSliverGrid<Object, Post>(
              showNewPageErrorIndicatorAsGridChild: false,
              showNewPageProgressIndicatorAsGridChild: false,
              showNoMoreItemsIndicatorAsGridChild: false,
              state: state,
              fetchNextPage: fetchNextPage,
              builderDelegate: buildBuilderDelegate(itemBuilder),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: TileLayout.of(context).crossAxisCount,
                childAspectRatio: 1 / TileLayout.of(context).tileHeightFactor,
              ),
            ),
            GridQuilt.vertical => PagedSliverMasonryGrid<Object, Post>.count(
              showNewPageErrorIndicatorAsGridChild: false,
              showNewPageProgressIndicatorAsGridChild: false,
              showNoMoreItemsIndicatorAsGridChild: false,
              state: state,
              fetchNextPage: fetchNextPage,
              builderDelegate: buildBuilderDelegate(
                (context, item, index) => AspectRatio(
                  aspectRatio: item.aspectRatio.clamp(0.5, 2.0),
                  child: itemBuilder(context, item, index),
                ),
              ),
              crossAxisCount: TileLayout.of(context).crossAxisCount,
            ),
          },
    );
  }
}

class PostComicSliver extends StatelessWidget {
  const PostComicSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
    this.onRetryFirstPage,
  });

  final PagingState<Object, Post> state;
  final VoidCallback fetchNextPage;
  final VoidCallback? onRetryFirstPage;

  @override
  Widget build(BuildContext context) {
    return SliverObjectSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) => PagedSliverList(
        state: state,
        fetchNextPage: fetchNextPage,
        builderDelegate: defaultPagedChildBuilderDelegate<Post>(
          onRetry: fetchNextPage,
          onRetryFirstPage: onRetryFirstPage ?? fetchNextPage,
          onEmpty: Text('No posts'.tr),
          onError: postListError(state.error),
          onEnd: Text('No more posts'.tr),
          itemBuilder: (context, item, index) => Padding(
            padding:
                LimitedWidthLayout.maybeOf(context)?.padding ?? EdgeInsets.zero,
            child: ImageCacheSizeProvider(
              size: 800,
              child: PostComicTile(post: item),
            ),
          ),
        ),
      ),
    );
  }
}

class PostTimelineSliver extends StatelessWidget {
  const PostTimelineSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
    this.onRetryFirstPage,
  });

  final PagingState<Object, Post> state;
  final VoidCallback fetchNextPage;
  final VoidCallback? onRetryFirstPage;

  @override
  Widget build(BuildContext context) {
    return SliverObjectSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) => PagedSliverList(
        state: state,
        fetchNextPage: fetchNextPage,
        builderDelegate: defaultPagedChildBuilderDelegate<Post>(
          onRetry: fetchNextPage,
          onRetryFirstPage: onRetryFirstPage ?? fetchNextPage,
          onEmpty: Text('No posts'.tr),
          onError: postListError(state.error),
          onEnd: Text('No more posts'.tr),
          itemBuilder: (context, item, index) => Padding(
            padding:
                LimitedWidthLayout.maybeOf(context)?.padding ?? EdgeInsets.zero,
            child: ImageCacheSizeProvider(
              size: 800,
              child: PostFeedTile(post: item),
            ),
          ),
        ),
      ),
    );
  }
}
