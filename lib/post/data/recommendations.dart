import 'dart:math' as math;

import 'package:e1547/post/post.dart';
import 'package:e1547/tag/tag.dart';

/// Origin of a local user-interest signal.
enum RecommendationSignalSource {
  liked(3),
  followed(2.2),
  favorited(1.6),
  history(0.8);

  const RecommendationSignalSource(this.baseWeight);

  final double baseWeight;
}

/// A single local interaction item used to build the user's tag profile.
class RecommendationSeed {
  const RecommendationSeed({
    required this.source,
    required this.tagsByCategory,
    this.postId,
    this.interactedAt,
  });

  final RecommendationSignalSource source;
  final Map<String, List<String>> tagsByCategory;
  final int? postId;
  final DateTime? interactedAt;
}

/// Weighted local tag profile computed entirely on-device.
class LocalTagProfile {
  const LocalTagProfile({
    required this.tagWeights,
    required this.cooccurrence,
    required this.signalCount,
    required this.seenPostIds,
    required this.isColdStart,
  });

  /// Minimum number of local interaction signals before activating tag-based
  /// ranking instead of falling back to `order:rank`.
  static const int defaultColdStartThreshold = 5;

  final Map<String, double> tagWeights;
  final Map<String, Map<String, double>> cooccurrence;
  final int signalCount;
  final Set<int> seenPostIds;
  final bool isColdStart;

  /// Top-N non-denylisted seed tags for candidate recall (`~tag1 ~tag2 ...`).
  List<String> topSeedTags({int limit = 12}) {
    final List<MapEntry<String, double>> entries = tagWeights.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(limit).map((e) => e.key).toList();
  }
}

/// Pure on-device recommendation engine (adapted from `e1547_plus`, GPL-3.0).
///
/// Builds a weighted tag-cooccurrence profile from local likes, follows,
/// favorites, and cached browsing history, enforces the user's denylist at
/// highest priority (never seeding from or returning blocked items), and falls
/// back to hot/rank sorting during cold start.
class LocalRecommendationEngine {
  static const Map<String, double> _categoryWeights = {
    'artist': 2.0,
    'character': 1.6,
    'species': 1.3,
    'copyright': 1.2,
    'general': 1.0,
    'meta': 0.0,
    'lore': 0.0,
    'invalid': 0.0,
  };

  // High-frequency structural tags that carry little personal taste signal.
  static const Set<String> _genericTags = {
    'anthro',
    'feral',
    'male',
    'female',
    'solo',
    'duo',
    'group',
    'clothed',
    'nude',
    'hi_res',
    'absurd_res',
    'digital_media_(artwork)',
    'simple_background',
    'detailed_background',
    'standing',
    'sitting',
    'looking_at_viewer',
    'conditional_dnp',
  };

  static Set<String> _extractBlockedTokens(List<String> denylist) {
    final Set<String> blocked = {};
    for (final String rawRule in denylist) {
      final String rule = rawRule.replaceFirst(RegExp(r' #.*$'), '').trim();
      if (rule.isEmpty || rule.startsWith('#')) continue;
      for (final String token in rule.split(RegExp(r'\s+'))) {
        final String clean = token.trim().toLowerCase();
        if (clean.isEmpty || clean.startsWith('-')) continue;
        final String bare = clean.replaceFirst(RegExp(r'^~+'), '');
        if (bare.isNotEmpty) blocked.add(bare);
      }
    }
    return blocked;
  }

  /// Builds a [LocalTagProfile] from local [seeds], excluding any tags in
  /// [denylist].
  static LocalTagProfile buildProfile(
    Iterable<RecommendationSeed> seeds, {
    List<String> denylist = const [],
    int coldStartThreshold = LocalTagProfile.defaultColdStartThreshold,
    DateTime? now,
  }) {
    final DateTime reference = now ?? DateTime.now();
    final Set<String> blockedTokens = _extractBlockedTokens(denylist);
    final Map<String, double> weights = {};
    final Map<String, Map<String, double>> cooccur = {};
    final Set<int> seenPostIds = {};
    int signalCount = 0;

    for (final RecommendationSeed seed in seeds) {
      signalCount++;
      if (seed.postId != null) {
        seenPostIds.add(seed.postId!);
      }

      double recencyMultiplier = 1;
      if (seed.interactedAt case final DateTime ts) {
        final int days = math.max(0, reference.difference(ts).inDays);
        // Smooth half-life decay (~60 days) so recent taste leads.
        recencyMultiplier = 1.0 / (1.0 + days / 60.0);
      }

      final List<({String tag, double weight})> seedTags = [];
      for (final entry in seed.tagsByCategory.entries) {
        final double catWeight = _categoryWeights[entry.key] ?? 1.0;
        if (catWeight <= 0) continue;
        for (final String rawTag in entry.value) {
          final String tag = rawTag.trim().toLowerCase().replaceFirst(
            RegExp(r'^~+'),
            '',
          );
          if (tag.isEmpty ||
              tag.startsWith('-') ||
              tag.contains(':') ||
              tag.contains(' ') ||
              tag.contains('*') ||
              tag.contains('(') && tag.length == 1) {
            continue;
          }
          if (blockedTokens.contains(tag)) continue;

          final double genericPenalty = _genericTags.contains(tag) ? 0.25 : 1.0;
          final double w =
              seed.source.baseWeight *
              catWeight *
              genericPenalty *
              recencyMultiplier;
          weights[tag] = (weights[tag] ?? 0) + w;
          seedTags.add((tag: tag, weight: w));
        }
      }

      // Lightweight local co-occurrence graph across top tags of the seed.
      seedTags.sort((a, b) => b.weight.compareTo(a.weight));
      final List<({String tag, double weight})> topLocal = seedTags
          .take(15)
          .toList();
      for (int i = 0; i < topLocal.length; i++) {
        for (int j = i + 1; j < topLocal.length; j++) {
          final String a = topLocal[i].tag;
          final String b = topLocal[j].tag;
          if (a == b) continue;
          final double pairWeight = math.sqrt(
            topLocal[i].weight * topLocal[j].weight,
          );
          final Map<String, double> mapA = cooccur[a] ??= {};
          final Map<String, double> mapB = cooccur[b] ??= {};
          mapA[b] = (mapA[b] ?? 0) + pairWeight;
          mapB[a] = (mapB[a] ?? 0) + pairWeight;
        }
      }
    }

    return LocalTagProfile(
      tagWeights: weights,
      cooccurrence: cooccur,
      signalCount: signalCount,
      seenPostIds: seenPostIds,
      isColdStart: signalCount < coldStartThreshold || weights.isEmpty,
    );
  }

  /// Scores and ranks [candidates] against [profile], enforcing [denylist]
  /// with highest priority and applying artist diversity & seen-item penalties.
  static List<Post> rankCandidates(
    Iterable<Post> candidates, {
    required LocalTagProfile profile,
    List<String> denylist = const [],
    bool excludeSeen = true,
  }) {
    final List<({Post post, double score})> scored = [];

    double profileNormSq = 0;
    for (final double w in profile.tagWeights.values) {
      profileNormSq += w * w;
    }
    final double profileNorm = profileNormSq > 0
        ? math.sqrt(profileNormSq)
        : 1.0;

    for (final Post post in candidates) {
      if (post.isDeleted || post.file == null || post.ext == 'swf') continue;
      if (denylist.isNotEmpty && post.getDeniers(denylist).isNotEmpty) {
        continue;
      }
      if (excludeSeen && profile.seenPostIds.contains(post.id)) {
        continue;
      }

      double dot = 0;
      double cooccurBonus = 0;
      final List<String> postTags = post.allTags
          .map((e) => e.toLowerCase())
          .toList();
      for (final String tag in postTags) {
        final double w = profile.tagWeights[tag] ?? 0;
        if (w > 0) dot += w;
        final Map<String, double>? neighbors = profile.cooccurrence[tag];
        if (neighbors != null) {
          for (final String other in postTags) {
            if (other != tag) {
              cooccurBonus += (neighbors[other] ?? 0) * 0.05;
            }
          }
        }
      }

      final double tagSim = dot / profileNorm;
      final double popPrior = math.log(1 + math.max(0, post.favCount)) * 0.15;
      scored.add((post: post, score: tagSim + cooccurBonus + popPrior));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    // Apply mild artist diversity penalty so one artist does not dominate a page.
    final Map<String, int> artistHits = {};
    final List<({Post post, double score})> diversified = [];
    for (final item in scored) {
      final List<String> artists = filterArtists(
        item.post.tags['artist'] ?? const [],
      );
      double penalty = 0;
      for (final String artist in artists) {
        final int hits = artistHits[artist] ?? 0;
        penalty += hits * 0.35;
        artistHits[artist] = hits + 1;
      }
      diversified.add((post: item.post, score: item.score - penalty));
    }
    diversified.sort((a, b) => b.score.compareTo(a.score));

    return diversified.map((e) => e.post).toList();
  }
}
