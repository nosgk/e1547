import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

void main() {
  group('ArtistTagBlocker', () {
    test('discovers artists from posts carrying trigger tags', () {
      final Post aiPost = samplePost(
        tags: const {
          'artist': ['PromptBot', 'conditional_dnp'],
          'meta': ['ai_generated'],
        },
      );
      final Post humanPost = samplePost(
        id: 2,
        tags: const {
          'artist': ['RealArtist'],
          'general': ['solo'],
        },
      );

      final Set<String> found = ArtistTagBlocker.findTriggeredArtists(
        [aiPost, humanPost],
        const ['ai_generated', 'ai_assisted'],
      );
      expect(found, {'promptbot'});
    });

    test('matches posts from previously discovered blocked artists', () {
      final Post cleanLaterPost = samplePost(
        id: 3,
        tags: const {
          'artist': ['PromptBot'],
          'general': ['solo'],
        },
      );

      expect(
        ArtistTagBlocker.matchedEntries(
          cleanLaterPost,
          enabled: false,
          blockedArtists: const {'promptbot'},
          triggerTags: const {'ai_generated'},
        ),
        isEmpty,
      );

      expect(
        ArtistTagBlocker.matchedEntries(
          cleanLaterPost,
          enabled: true,
          blockedArtists: const {'promptbot'},
          triggerTags: const {'ai_generated'},
        ),
        ['artist_tag:promptbot'],
      );
    });
  });
}
