import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/task/task.dart';
import 'package:flutter/material.dart';

const String _sourcePick = 'source';

/// Enqueues download tasks for [items]. The floating task bubble surfaces
/// progress; this call returns as soon as the tasks are persisted.
///
/// Checks for already-downloaded posts when [Settings.askOnDuplicateDownload]
/// is enabled, and when the batch contains a video with multiple qualities,
/// asks once which resolution to download.
Future<void> postDownloadingNotification(
  BuildContext context,
  Set<Post> items,
) async {
  if (items.isEmpty) return;
  final TasksController controller = context.read<TasksController>();
  final Settings? settings = context.read<Settings?>();
  if (settings?.askOnDuplicateDownload.value ?? false) {
    final Set<int> alreadyDownloaded = await controller.repository
        .findDownloadedPostIds(items.map((p) => p.id));
    if (!context.mounted) return;
    if (alreadyDownloaded.isNotEmpty) {
      bool dontAskAgain = false;
      final bool? proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text('Already downloaded'.tr),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alreadyDownloaded.length == 1
                      ? '1 selected post was already downloaded. Download again?'
                            .tr
                      : '{count} selected posts were already downloaded. Download again?'
                            .trArgs({'count': alreadyDownloaded.length}),
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text("Don't ask again".tr),
                  value: dontAskAgain,
                  onChanged: (v) => setState(() => dontAskAgain = v ?? false),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text('CANCEL'.tr),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text('Download'.tr),
              ),
            ],
          ),
        ),
      );
      if (proceed != true || !context.mounted) return;
      if (dontAskAgain) {
        settings?.askOnDuplicateDownload.value = false;
      }
    }
  }
  String? pickedKey;
  final Post? multiQualityVideo = items
      .where((post) => post.type == PostType.video && post.hasVideoQualities)
      .firstOrNull;
  if (multiQualityVideo != null) {
    pickedKey = await showDownloadVideoQualityDialog(
      context,
      multiQualityVideo,
    );
    if (!context.mounted || pickedKey == null) return;
  }
  await controller.enqueueAll(
    items.map((post) {
      final String? url = post.type == PostType.video && pickedKey != null
          ? _downloadUrl(post, pickedKey)
          : post.downloadUrl;
      return TaskRequest(
        action: TaskAction.download,
        postId: post.id,
        metadata: TaskMetadata(
          previewUrl: post.preview,
          fileUrl: url,
          fileName: _downloadFileName(post, url),
        ),
      );
    }),
  );
}

String? _downloadUrl(Post post, String key) {
  if (post.file == null) return null;
  if (key == _sourcePick) return post.downloadUrl;
  return post.videoUrl(VideoResolution.fromVariantKey(key));
}

String _downloadFileName(Post post, String? url) {
  final String name = post.downloadFileName;
  if (url == null || post.ext.isEmpty) return name;
  final String pickedExt = videoUrlExtension(url);
  if (pickedExt.isEmpty || pickedExt == post.ext.toLowerCase()) return name;
  final String suffix = '.${post.ext}';
  if (name.endsWith(suffix)) {
    return '${name.substring(0, name.length - suffix.length)}.$pickedExt';
  }
  return name;
}

/// Asks which video resolution to download for [post].
///
/// Returns the picked `"WIDTHxHEIGHT"` variant key, `'source'` for the
/// original file, or `null` if cancelled.
Future<String?> showDownloadVideoQualityDialog(
  BuildContext context,
  Post post,
) {
  final List<MapEntry<String, String>> variants = post.sortedVideoVariants;

  return showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text('Download quality'.tr),
      children: [
        for (final entry in variants)
          ListTile(
            title: Text(videoVariantLabel(entry.key, entry.value)),
            onTap: () => Navigator.of(dialogContext).pop(entry.key),
          ),
        if (post.file != null)
          ListTile(
            title: Text(
              post.ext.isEmpty
                  ? 'Source'.tr
                  : '${'Source'.tr} · ${post.ext.toLowerCase()}',
            ),
            onTap: () => Navigator.of(dialogContext).pop(_sourcePick),
          ),
      ],
    ),
  );
}

/// Enqueues favorite or unfavorite tasks for [items], skipping ones already in
/// the target state. Requires a login; without one the API would reject every
/// task, so the user gets immediate feedback instead of a pile of failures.
Future<void> postFavoritingNotification(
  BuildContext context,
  Set<Post> items,
  bool isLiked,
) async {
  if (items.isEmpty) return;
  final TasksController controller = context.read<TasksController>();
  if (!context.read<Client>().hasLogin) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text('Log in to manage favorites'.tr),
      ),
    );
    return;
  }
  final TaskAction action = isLiked
      ? TaskAction.unfavorite
      : TaskAction.favorite;
  final Iterable<Post> targets = items.where(
    (post) => isLiked ? post.isFavorited : !post.isFavorited,
  );
  if (targets.isEmpty) return;
  await controller.enqueueAll(
    targets.map(
      (post) => TaskRequest(
        action: action,
        postId: post.id,
        metadata: TaskMetadata(previewUrl: post.preview),
      ),
    ),
  );
}
