import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/flag/flag.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/ticket/ticket.dart';
import 'package:flutter/material.dart';

List<PopupMenuItem<VoidCallback>> postMenuPostActions(
  BuildContext context,
  Post post,
) {
  return [
    PopupMenuTile(
      value: () async =>
          Share.text(context, context.read<Client>().withHost(post.link)),
      title: 'Share'.tr,
      icon: Icons.share,
    ),
    if (post.file != null)
      PopupMenuTile(
        value: () => postDownloadingNotification(context, {post}),
        title: 'Download'.tr,
        icon: Icons.file_download,
      ),
    PopupMenuTile(
      value: () => showPostNoteDialog(context, post.id),
      title: 'Local note'.tr,
      icon: Icons.sticky_note_2_outlined,
    ),
    PopupMenuTile(
      value: () => showPostCollectionsDialog(context, [post.id]),
      title: 'Add to collection'.tr,
      icon: Icons.collections_bookmark_outlined,
    ),
    PopupMenuTile(
      value: () => showQuickBlockPostDialog(context, post),
      title: 'Block'.tr,
      icon: Icons.block,
    ),
    PopupMenuTile(
      value: () async => launch(context.read<Client>().withHost(post.link)),
      title: 'Browse'.tr,
      icon: Icons.open_in_browser,
    ),
  ];
}

/// Opens a quick tag-picker dialog to add one or more tags from [post]
/// (or `id:<post.id>`) directly to the denylist.
Future<void> showQuickBlockPostDialog(BuildContext context, Post post) async {
  final client = context.read<Client>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final List<String> candidates = <String>{
    'id:${post.id}',
    ...post.tags['artist'] ?? const [],
    ...post.tags['character'] ?? const [],
    ...post.tags['species'] ?? const [],
    ...post.tags['general'] ?? const [],
  }.take(40).toList();
  final Set<String> picked = {'id:${post.id}'};

  final bool? confirm = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text('Block tags'.tr),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in candidates)
                  FilterChip(
                    label: Text(tag),
                    selected: picked.contains(tag),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        picked.add(tag);
                      } else {
                        picked.remove(tag);
                      }
                    }),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('CANCEL'.tr),
          ),
          FilledButton(
            onPressed: picked.isEmpty
                ? null
                : () => Navigator.of(dialogContext).pop(true),
            child: Text('Block'.tr),
          ),
        ],
      ),
    ),
  );
  if (confirm != true || picked.isEmpty) return;

  final traits = client.traits.value;
  final current = traits.denylist.toList();
  final added = [
    for (final tag in picked)
      if (!current.contains(tag)) tag,
  ];
  if (added.isEmpty) return;
  try {
    await client.accounts.push(
      traits: traits.copyWith(denylist: [...current, ...added]),
    );
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          'Added {count} entries to blacklist'.trArgs({'count': added.length}),
        ),
      ),
    );
  } on ClientException {
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text('Failed to update blacklist!'.tr),
      ),
    );
  }
}

List<PopupMenuItem<VoidCallback>> postMenuUserActions(
  BuildContext context,
  Post post,
) {
  final cacheSize = context.read<ImageCacheSize?>()?.size;
  return [
    PopupMenuTile(
      title: 'Edit'.tr,
      icon: Icons.edit,
      value: () => guardWithLogin(
        context: context,
        callback: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => ImageCacheSizeProvider(
              size: cacheSize,
              child: PostEditPage(post: post),
            ),
          ),
        ),
        error: 'You must be logged in to edit posts!'.tr,
      ),
    ),
    PopupMenuTile(
      title: 'Comment'.tr,
      icon: Icons.comment,
      value: () => guardWithLogin(
        context: context,
        callback: () => writeComment(context: context, postId: post.id),
        error: 'You must be logged in to comment!'.tr,
      ),
    ),
    PopupMenuTile(
      title: 'Report'.tr,
      icon: Icons.report,
      value: () => guardWithLogin(
        context: context,
        callback: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => PostReportScreen(post: post)),
        ),
        error: 'You must be logged in to report posts!'.tr,
      ),
    ),
    PopupMenuTile(
      title: 'Flag'.tr,
      icon: Icons.flag,
      value: () => guardWithLogin(
        context: context,
        callback: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => PostFlagScreen(post: post)),
        ),
        error: 'You must be logged in to flag posts!'.tr,
      ),
    ),
  ];
}
