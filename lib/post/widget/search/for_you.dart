import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Personalized "For you" feed backed by [LocalRecommendationEngine].
///
/// Ranks posts on-device from local follows, likes, favorites, and cached
/// browsing history, falling back to `order:rank` during cold start or when
/// personalized recommendations are disabled in settings.
class ForYouPage extends StatelessWidget {
  const ForYouPage({super.key});

  @override
  Widget build(BuildContext context) => const RouterDrawerEntry<ForYouPage>(
    child: PostsPage(params: PostParams(tags: 'order:recommended')),
  );
}
