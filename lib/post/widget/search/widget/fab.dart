import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

class PostsPageFab extends StatelessWidget {
  const PostsPageFab({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    return SearchPromptFab(
      tags: controller.value.toQuery(),
      onSubmit: (value) {
        final String tags = value['tags'] ?? '';
        if (_openIfLink(context, tags)) return;
        controller.update((p) => p.copyWith(tags: tags));
      },
      filters: [
        PrimaryFilterConfig(
          filter: TagSearchFilterTag(tag: 'tags', name: 'Tags'.tr),
          filters: [PostParams.tagsFilter],
        ),
      ],
    );
  }

  /// A pasted e621/e926 URL or direct post ID (`#123`, `post:123`, `post #123`,
  /// or a bare 5+ digit number) jumps straight to that page instead of
  /// becoming a tag search.
  bool _openIfLink(BuildContext context, String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    final RegExpMatch? idMatch = RegExp(
      r'^(?:(?:#|post\s*[:#]\s*)(\d+)|(\d{5,}))$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (idMatch != null) {
      final int? postId = int.tryParse(idMatch.group(1) ?? idMatch.group(2)!);
      if (postId != null && postId > 0) {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => PostLoadingPage(postId)),
        );
        return true;
      }
    }
    if (!trimmed.contains('://') && !trimmed.startsWith('/')) return false;
    final Uri? uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    final bool site = uri.host.isEmpty || isSiteHost(uri.host);
    if (!site) return false;
    return const E621LinkParser().open(context, trimmed);
  }
}
