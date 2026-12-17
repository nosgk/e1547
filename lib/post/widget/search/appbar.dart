import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:intl/intl.dart';

class PostPageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const PostPageAppBar({super.key, this.actions});

  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    final map = TagMap(controller.value.tags);
    final bool isRecommended = map['order'] == PostOrder.recommended.value;
    final bool isPureOrder = map.length == 1 && map.containsKey('order');
    final bool showInfo =
        map.isNotEmpty &&
        !isRecommended &&
        !isPureOrder &&
        map['order'] != 'rank' &&
        map['fav'] == null;
    final bool showShare =
        map.isNotEmpty && !isRecommended && map['fav'] == null;
    final bool showDrawerButton =
        !(ModalRoute.of(context)?.impliesAppBarDismissal ?? false) &&
        (Scaffold.maybeOf(context)?.hasDrawer ?? false);

    return DefaultAppBar(
      leading: showDrawerButton ? const FollowUnseenDrawerButton() : null,
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [PostPageTitle(), PostSearchCount()],
      ),
      actions: [
        if (showShare) const _PostPageShareButton(),
        if (showInfo) const _PostPageInfoButton(),
        if (controller.canSearch) const PostsPageFilterButton(),
        ...?actions,
        const PostsContextDrawerButton(),
      ],
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}

/// Shares the current search as its canonical e621 web URL, so links opened
/// on any device land on the same feed (inbound parsing accepts them back).
class _PostPageShareButton extends StatelessWidget {
  const _PostPageShareButton();

  @override
  Widget build(BuildContext context) {
    final params = context.watch<PostParamsController>().value;
    return IconButton(
      tooltip: 'Share search'.tr,
      icon: const Icon(Icons.ios_share),
      onPressed: () => Share.text(context, PostSearchUrlCodec.encode(params)),
    );
  }
}

class _PostPageInfoButton extends StatelessWidget {
  const _PostPageInfoButton();

  @override
  Widget build(BuildContext context) {
    final params = context.watch<PostParamsController>().value;
    final tags = params.tags ?? '';
    final poolId = params.poolId;

    Widget button({Pool? pool}) => IconButton(
      icon: const Icon(Icons.info_outline),
      onPressed: () => pool != null
          ? showPoolPrompt(context: context, pool: pool)
          : showTagSearchPrompt(context: context, tag: tags),
    );

    if (poolId == null) return button();

    return QueryBuilder(
      query: context.watch<Client>().pools.useGet(id: poolId, vendored: true),
      builder: (context, state) => button(pool: state.data),
    );
  }
}

class PostsContextDrawerButton extends StatelessWidget {
  const PostsContextDrawerButton({super.key});

  @override
  Widget build(BuildContext context) {
    final int blocked = context.watch<PostFilter?>()?.blockedCount ?? 0;
    return ContextDrawerButton(count: blocked > 0 ? blocked : null);
  }
}

class PostPageTitle extends StatelessWidget {
  const PostPageTitle({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final params = context.watch<PostParamsController>().value;
    final tags = params.tags ?? '';
    final map = TagMap(tags);

    if (map.isEmpty) return _title(context, 'Search'.tr);
    if (map['order'] == 'rank') return _title(context, 'Hot'.tr);
    if (map['order'] == PostOrder.recommended.value) {
      return _title(context, 'For you'.tr);
    }
    final fav = map['fav'];
    if (fav != null) {
      return _title(
        context,
        fav == client.identity.username
            ? 'Favorites'.tr
            : "{fav}'s Favorites".trArgs({'fav': fav}),
      );
    }

    final uploader = map['user'];
    if (uploader != null) {
      return _title(
        context,
        uploader == client.identity.username
            ? 'Uploads'.tr
            : "{uploader}'s Uploads".trArgs({'uploader': uploader}),
      );
    }

    final fallback = tagToName(map.toString());

    final poolId = params.poolId;
    if (poolId != null) {
      return QueryBuilder(
        query: client.pools.useGet(id: poolId, vendored: true),
        builder: (context, state) => _title(
          context,
          state.data != null ? tagToName(state.data!.name) : fallback,
        ),
      );
    }

    return SubFuture<Follow?>(
      keys: [tags, client],
      create: () => client.follows.getByTags(tags: tags),
      builder: (context, snapshot) =>
          _title(context, snapshot.data?.name ?? fallback),
    );
  }

  Widget _title(BuildContext context, String text) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
}

/// Total for the current search, stacked cleanly beneath the title so narrow
/// screens never clip it. Uses [PostQuerying.useSearchCount] for exact bare-tag
/// counts with automatic `/posts/count.json` fallback and tappable retry on
/// failure.
class PostSearchCount extends StatelessWidget {
  const PostSearchCount({super.key});

  @override
  Widget build(BuildContext context) {
    final String? tags = context.watch<PostParamsController>().value.tags;
    final String? canonical = canonicalSearchCountKey(tags);
    if (canonical == null) return const SizedBox.shrink();

    final Client client = context.watch<Client>();
    final query = client.posts.useSearchCount(
      tags: tags,
      tagsClient: client.tags,
    );
    final TextStyle? style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: dimTextColor(context, 0.72),
      height: 1.2,
    );

    return QueryBuilder(
      key: ValueKey('PostSearchCount/$canonical'),
      query: query,
      builder: (context, state) {
        final data = state.data;
        if (data != null) {
          final String formatted =
              NumberFormat.decimalPattern().format(data.count) +
              (data.capped ? '+' : '');
          return Text(
            '{count} results'.trArgs({'count': formatted}),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
        }
        if (state.isError) {
          return InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => unawaited(query.invalidate()),
            child: Tooltip(
              message: 'Retry'.tr,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('—', style: style),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.refresh,
                    size: 12,
                    color: dimTextColor(context, 0.72),
                  ),
                ],
              ),
            ),
          );
        }
        return Text('…', maxLines: 1, style: style);
      },
    );
  }
}
