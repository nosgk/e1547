import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

void main() {
  final DateTime now = DateTime.utc(2026, 6);

  RecommendationSeed seed({
    required RecommendationSignalSource source,
    required Map<String, List<String>> tags,
    int? postId,
    DateTime? at,
  }) => RecommendationSeed(
    source: source,
    tagsByCategory: tags,
    postId: postId,
    interactedAt: at ?? now,
  );

  group('LocalRecommendationEngine', () {
    test(
      'marks profile as cold start below threshold or with no usable tags',
      () {
        final LocalTagProfile few = LocalRecommendationEngine.buildProfile([
          seed(
            source: RecommendationSignalSource.liked,
            tags: const {
              'species': ['fox'],
            },
          ),
        ], now: now);
        expect(few.isColdStart, isTrue);

        final LocalTagProfile blocked = LocalRecommendationEngine.buildProfile(
          List.generate(
            6,
            (_) => seed(
              source: RecommendationSignalSource.followed,
              tags: const {
                'species': ['fox'],
              },
            ),
          ),
          denylist: const ['fox'],
          now: now,
        );
        expect(blocked.tagWeights, isEmpty);
        expect(blocked.isColdStart, isTrue);
      },
    );

    test('applies source, category, generic, and recency weights', () {
      final LocalTagProfile profile = LocalRecommendationEngine.buildProfile(
        [
          seed(
            source: RecommendationSignalSource.liked,
            tags: const {
              'artist': ['star_artist'],
              'general': ['anthro'],
              'meta': ['hi_res'],
            },
            at: now,
          ),
          seed(
            source: RecommendationSignalSource.history,
            tags: const {
              'species': ['old_species'],
            },
            at: now.subtract(const Duration(days: 180)),
          ),
        ],
        coldStartThreshold: 1,
        now: now,
      );

      expect(profile.tagWeights.containsKey('hi_res'), isFalse);
      expect(
        profile.tagWeights['star_artist']!,
        greaterThan(profile.tagWeights['anthro']!),
      );
      expect(
        profile.tagWeights['star_artist']!,
        greaterThan(profile.tagWeights['old_species']!),
      );
    });

    test(
      'ranks matching posts first, enforces denylist, skips seen and swf',
      () {
        final LocalTagProfile profile = LocalRecommendationEngine.buildProfile(
          List.generate(
            5,
            (i) => seed(
              source: RecommendationSignalSource.followed,
              postId: i == 0 ? 10 : null,
              tags: const {
                'species': ['dragon'],
                'character': ['spyro'],
              },
            ),
          ),
          now: now,
        );

        final Post seen = samplePost(
          id: 10,
          file: 'seen.png',
          tags: const {
            'species': ['dragon'],
            'character': ['spyro'],
          },
        );
        final Post denied = samplePost(
          id: 11,
          file: 'denied.png',
          tags: const {
            'species': ['dragon'],
            'general': ['gore'],
          },
        );
        final Post swf = samplePost(
          id: 12,
          file: 'flash.swf',
          ext: 'swf',
          tags: const {
            'species': ['dragon'],
          },
        );
        final Post deleted = samplePost(
          id: 13,
          file: 'del.png',
          isDeleted: true,
          tags: const {
            'species': ['dragon'],
          },
        );
        final Post best = samplePost(
          id: 14,
          file: 'best.png',
          tags: const {
            'species': ['dragon'],
            'character': ['spyro'],
          },
        );
        final Post weak = samplePost(
          id: 15,
          file: 'weak.png',
          tags: const {
            'species': ['cat'],
          },
        );

        final List<Post> ranked = LocalRecommendationEngine.rankCandidates(
          [weak, seen, denied, swf, deleted, best],
          profile: profile,
          denylist: const ['gore'],
        );
        expect(ranked.map((p) => p.id).toList(), [14, 15]);

        final List<Post> withSeen = LocalRecommendationEngine.rankCandidates(
          [seen],
          profile: profile,
          excludeSeen: false,
        );
        expect(withSeen.map((p) => p.id).toList(), [10]);
      },
    );

    test(
      'applies artist diversity penalty so one artist does not dominate',
      () {
        final LocalTagProfile profile = LocalRecommendationEngine.buildProfile(
          List.generate(
            5,
            (_) => seed(
              source: RecommendationSignalSource.followed,
              tags: const {
                'species': ['wolf'],
              },
            ),
          ),
          now: now,
        );

        final Post a1 = samplePost(
          file: '1.png',
          favCount: 50,
          tags: const {
            'artist': ['alice'],
            'species': ['wolf'],
          },
        );
        final Post a2 = samplePost(
          id: 2,
          file: '2.png',
          favCount: 49,
          tags: const {
            'artist': ['alice'],
            'species': ['wolf'],
          },
        );
        final Post b1 = samplePost(
          id: 3,
          file: '3.png',
          favCount: 40,
          tags: const {
            'artist': ['bob'],
            'species': ['wolf'],
          },
        );

        final List<Post> ranked = LocalRecommendationEngine.rankCandidates([
          a1,
          a2,
          b1,
        ], profile: profile);
        expect(ranked.map((p) => p.id).toList(), [1, 3, 2]);
      },
    );
  });
}
