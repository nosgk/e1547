import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:like_button/like_button.dart';

class PostSelectionAppBar extends StatelessWidget with AppBarBuilderWidget {
  const PostSelectionAppBar({super.key, required this.child});

  @override
  final PreferredSizeWidget child;

  Future<void> _blockSelected(
    BuildContext context,
    SelectionLayoutData<Post> data,
  ) async {
    final Set<Post> selected = Set.from(data.selections);
    if (selected.isEmpty) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Block selected posts?'.tr),
        content: Text(
          'Add {count} posts to your blacklist as id: entries?'.trArgs({
            'count': selected.length,
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('CANCEL'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Block'.tr),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final client = context.read<Client>();
    final messenger = ScaffoldMessenger.of(context);
    final traits = client.traits.value;
    final List<String> current = traits.denylist.toList();
    final List<String> added = [
      for (final post in selected)
        if (!current.contains('id:${post.id}')) 'id:${post.id}',
    ];
    if (added.isEmpty) {
      data.onChanged({});
      return;
    }
    try {
      await client.accounts.push(
        traits: traits.copyWith(denylist: [...current, ...added]),
      );
      data.onChanged({});
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Blocked {count} posts'.trArgs({'count': added.length}),
          ),
          action: SnackBarAction(
            label: 'Undo'.tr,
            onPressed: () {
              final latest = client.traits.value;
              final restored = latest.denylist
                  .where((e) => !added.contains(e))
                  .toList();
              client.accounts.push(traits: latest.copyWith(denylist: restored));
            },
          ),
        ),
      );
    } on ClientException {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('Failed to update blacklist!'.tr),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SelectionAppBar<Post>(
      child: child,
      titleBuilder: (context, data) => data.selections.length == 1
          ? Text(
              'post #{id}'.trArgs({'id': data.selections.first.id.toString()}),
            )
          : Text(
              '{count} posts'.trArgs({
                'count': data.selections.length.toString(),
              }),
            ),
      actionBuilder: (context, data) => [
        IconButton(
          tooltip: 'Add to collection'.tr,
          icon: const Icon(Icons.collections_bookmark_outlined),
          onPressed: () async {
            await showPostCollectionsDialog(
              context,
              data.selections.map((p) => p.id).toList(),
            );
            data.onChanged({});
          },
        ),
        IconButton(
          tooltip: 'Block'.tr,
          icon: const Icon(Icons.block),
          onPressed: () => _blockSelected(context, data),
        ),
        IconButton(
          icon: const Icon(Icons.file_download),
          onPressed: () {
            postDownloadingNotification(context, Set.from(data.selections));
            data.onChanged({});
          },
        ),
        InkResponse(
          onTap: () {},
          child: LikeButton(
            isLiked:
                data.selections.isNotEmpty &&
                data.selections.every((post) => post.isFavorited),
            circleColor: const CircleColor(start: Colors.pink, end: Colors.red),
            bubblesColor: const BubblesColor(
              dotPrimaryColor: Colors.pink,
              dotSecondaryColor: Colors.red,
            ),
            likeBuilder: (bool isLiked) => Icon(
              Icons.favorite,
              color: isLiked
                  ? Colors.pinkAccent
                  : Theme.of(context).iconTheme.color,
            ),
            onTap: (isLiked) async {
              postFavoritingNotification(
                context,
                Set.from(data.selections),
                isLiked,
              );
              data.onChanged({});
              return !isLiked;
            },
          ),
        ),
      ],
    );
  }
}
