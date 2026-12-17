import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

void main() {
  test('videoUrlExtension strips query strings and ignores host dots', () {
    expect(videoUrlExtension('https://static1.e621.net/a/b.MP4?t=1'), 'mp4');
    expect(videoUrlExtension('https://static1.e621.net/noext'), '');
    expect(
      videoVariantLabel('1280x720', 'https://static1.e621.net/x.mp4'),
      '1280x720 · mp4',
    );
  });

  test('VideoResolution.fromVariantKey matches closest tier or source', () {
    expect(VideoResolution.fromVariantKey('640x480'), VideoResolution.standard);
    expect(VideoResolution.fromVariantKey('1280x720'), VideoResolution.high);
    expect(VideoResolution.fromVariantKey('1920x1080'), VideoResolution.full);
    expect(VideoResolution.fromVariantKey('invalid'), VideoResolution.source);
    expect(VideoResolution.fromVariantKey('0x720'), VideoResolution.source);
  });

  test(
    'videoVariants filters playable entries, sorts, and handles mp4 fallback',
    () {
      final Post post = samplePost(
        ext: 'webm',
        file: 'https://example.com/orig.webm',
        mp4: 'https://example.com/orig.mp4',
        width: 1920,
        height: 1080,
        variants: const {
          'bad_key': 'https://example.com/bad.mp4',
          '1280x720': 'https://example.com/720.mp4',
          '854x480': 'https://example.com/480.mp4',
          '150x150': 'https://example.com/thumb.jpg',
          'null_entry': null,
        },
      );

      expect(post.hasVideoQualities, isTrue);
      expect(post.sortedVideoVariants.map((e) => e.key).toList(), [
        '854x480',
        '1280x720',
        '1920x1080',
        'bad_key',
      ]);
      expect(
        post.videoUrl(VideoResolution.source),
        'https://example.com/orig.webm',
      );
      expect(
        post.videoUrl(VideoResolution.high),
        'https://example.com/720.mp4',
      );
      expect(
        post.videoUrl(VideoResolution.standard),
        'https://example.com/480.mp4',
      );
    },
  );

  test('hasVideoQualities is false when only source file exists', () {
    final Post post = samplePost(
      ext: 'mp4',
      file: 'https://example.com/orig.mp4',
      variants: const {'1280x720': 'https://example.com/orig.mp4'},
    );
    expect(post.hasVideoQualities, isFalse);
  });
}
