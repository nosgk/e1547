import 'dart:convert';

import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

extension PostTagging on PostSummary {
  bool get isDisplayable => !isDeleted && file != null && ext != 'swf';

  bool hasTag(String tag) {
    if (tag.trim().isEmpty) return false;

    if (tag.contains(':')) {
      String identifier = tag.split(':')[0];
      String value = tag.split(':')[1];
      switch (identifier) {
        case 'id':
          return id == int.tryParse(value);
        case 'rating':
          return rating == Rating.values.asNameMap()[value] ||
              value == rating.title.toLowerCase();
        case 'type':
          return ext.toLowerCase() == value.toLowerCase();
        case 'width':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(width);
        case 'height':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(height);
        case 'filesize':
          NumberRange? range = NumberRange.tryParse(_sizeToBytes(value));
          if (range == null) return false;
          return range.has(size);
        case 'score':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(score);
        case 'favcount':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(favCount);
        case 'fav':
          return isFavorited;
        case 'status':
          return switch (value) {
            'deleted' => isDeleted,
            _ => false,
          };
        case 'uploader':
        case 'user':
          if (value.startsWith('!')) {
            return uploaderId == int.tryParse(value.substring(1));
          }
          return uploaderName?.toLowerCase() == value;
        case 'userid':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(uploaderId);
        case 'username':
          return uploaderName?.toLowerCase() == value;
        case 'pool':
          return pools?.contains(int.tryParse(value)) ?? false;
        case 'tagcount':
          NumberRange? range = NumberRange.tryParse(value);
          if (range == null) return false;
          return range.has(allTags.length);
      }
    }

    if (tag.contains('*')) {
      final RegExp pattern = RegExp(
        '^${RegExp.escape(tag.toLowerCase()).replaceAll(r'\*', '.*')}\$',
      );
      return allTags.any(pattern.hasMatch);
    }

    return allTags.contains(tag.toLowerCase());
  }
}

final RegExp _sizeUnit = RegExp(
  r'(\d+(?:\.\d+)?)\s*(kb|mb|b)',
  caseSensitive: false,
);

/// Rewrites the units in a filesize expression into plain byte counts.
String _sizeToBytes(String value) => value.replaceAllMapped(_sizeUnit, (match) {
  final double number = double.parse(match.group(1)!);
  final int factor = switch (match.group(2)!.toLowerCase()) {
    'kb' => 1024,
    'mb' => 1048576,
    _ => 1,
  };
  return (number * factor).truncate().toString();
});

final RegExp _tagPrefix = RegExp(r'^[~-]+');

extension PostDenying on PostSummary {
  bool isDeniedBy(List<String> denylist) =>
      getDeniers(denylist).iterator.moveNext();

  Iterable<String> getDeniers(List<String> denylist) sync* {
    final Set<String> seen = {};
    for (String line in denylist) {
      line = line.trim().toLowerCase();
      if (line.isEmpty || line.startsWith('#')) continue;

      line = line.replaceFirst(RegExp(r' #.*$'), '').trim();
      if (line.isEmpty || !seen.add(line)) continue;

      bool pass = true;
      bool isOptional = false;
      bool hasOptional = false;
      bool hasTags = false;

      for (String tag in line.split(' ')) {
        if (tag.isEmpty) continue;

        bool optional = false;
        bool inverted = false;

        final String? prefix = _tagPrefix.stringMatch(tag);
        if (prefix != null) {
          optional = prefix.contains('~');
          inverted = prefix.contains('-');
          tag = tag.substring(prefix.length);
        }

        if (tag.isEmpty) continue;
        hasTags = true;

        bool matches = hasTag(tag);

        if (inverted) {
          matches = !matches;
        }

        if (optional) {
          isOptional = true;
          if (matches) {
            hasOptional = true;
          }
        } else {
          if (!matches) {
            pass = false;
            break;
          }
        }
      }

      if (pass && isOptional) {
        pass = hasOptional;
      }

      if (!pass || !hasTags) continue;

      yield line;
    }
  }
}

enum PostType { image, video, unsupported }

extension PostTyping on PostSummary {
  PostType get type {
    switch (ext) {
      case 'mp4':
      case 'webm':
        if (PlatformCapabilities.hasVideos) {
          return PostType.video;
        }
        return PostType.unsupported;
      case 'swf':
        return PostType.unsupported;
      default:
        return PostType.image;
    }
  }
}

extension PostShaping on PostSummary {
  double get aspectRatio => width > 0 && height > 0 ? width / height : 1;
}

extension PostVideoPlaying on Post {
  /// Playable `mp4`/`webm` variants keyed by `"WIDTHxHEIGHT"`.
  ///
  /// Includes [mp4] when it points to a URL not already present in [variants]
  /// and dimensions are known.
  Map<String, String> get videoVariants {
    final Map<String, String> result = {};
    if (variants != null) {
      for (final MapEntry(:key, :value) in variants!.entries) {
        if (value == null || value.isEmpty) continue;
        final String ext = videoUrlExtension(value);
        if (ext != 'mp4' && ext != 'webm') continue;
        result[key] = value;
      }
    }
    final String? mp4Url = mp4;
    if (mp4Url != null &&
        mp4Url.isNotEmpty &&
        width > 0 &&
        height > 0 &&
        !result.values.contains(mp4Url)) {
      result.putIfAbsent('${width}x$height', () => mp4Url);
    }
    return result;
  }

  /// Whether at least one playable variant differs from the source [file].
  bool get hasVideoQualities =>
      file != null && videoVariants.values.any((url) => url != file);

  /// Re-encoded variants (excluding the untouched [file]), sorted from lowest
  /// to highest pixel count, with unparsable keys placed last.
  List<MapEntry<String, String>> get sortedVideoVariants {
    int? pixels(String key) {
      final List<int?> parts = key.split('x').map(int.tryParse).toList();
      if (parts.length != 2 ||
          parts[0] == null ||
          parts[1] == null ||
          parts[0]! <= 0 ||
          parts[1]! <= 0) {
        return null;
      }
      return parts[0]! * parts[1]!;
    }

    return videoVariants.entries.where((entry) => entry.value != file).toList()
      ..sort((a, b) {
        final int? pa = pixels(a.key);
        final int? pb = pixels(b.key);
        if (pa == null && pb == null) return a.key.compareTo(b.key);
        if (pa == null) return 1;
        if (pb == null) return -1;
        return pa.compareTo(pb);
      });
  }

  /// Picks the variant URL closest to [target], or [file] for
  /// [VideoResolution.source] / when no valid variants exist.
  String videoUrl(VideoResolution target) {
    final String source = file!;
    if (target == VideoResolution.source) return source;
    String closestUrl = source;
    int? closestDifference;
    for (final MapEntry(:key, :value) in videoVariants.entries) {
      final List<int?> parts = key.split('x').map(int.tryParse).toList();
      if (parts.length != 2 ||
          parts[0] == null ||
          parts[1] == null ||
          parts[0]! <= 0 ||
          parts[1]! <= 0) {
        continue;
      }
      final int pixelSize = parts[0]! * parts[1]!;
      final int difference = (target.pixels - pixelSize).abs();
      if (closestDifference == null || difference < closestDifference) {
        closestDifference = difference;
        closestUrl = value;
      }
    }
    return closestUrl;
  }

  /// Resolves the active video URL from [PostVideoQuality] override or
  /// [Settings.videoResolution], subscribing [context] to changes.
  String? resolvedVideoUrl(BuildContext context) {
    if (type != PostType.video || file == null) return null;
    final PostVideoQuality? override = context.watch<PostVideoQuality?>();
    final Settings settings = context.watch<Settings>();
    return override?.url ?? videoUrl(settings.videoResolution.value);
  }

  VideoPlayer? getVideo(
    BuildContext context, {
    Duration? seekTo,
    bool resume = false,
  }) {
    if (type == PostType.video && file != null) {
      // An inactive subtree holds no player, so that a stack of post routes
      // cannot pin one video each.
      if (!TickerMode.valuesOf(context).enabled) return null;

      final VideoService service = context.watch<VideoService>();
      final String url = resolvedVideoUrl(context)!;
      return service.getVideo(url, seekTo: seekTo, resume: resume);
    }
    return null;
  }
}

extension PostDownloading on Post {
  String? get downloadUrl => switch (defaultTargetPlatform) {
    TargetPlatform.iOS => mp4 ?? file,
    _ => file,
  };

  String get downloadFileName {
    final String file = '$id.$ext';
    final List<String> artists = filterArtists(tags['artist'] ?? const []);
    if (artists.isEmpty) return file;
    final String named = '${artists.join(', ')} - $file';
    if (utf8.encode(named).length > 255) return file;
    return named;
  }
}

extension PostLinking on Post {
  static String getPostLink(int id) => '/posts/$id';

  String get link => getPostLink(id);
}

extension PostVoting on Post {
  Post withVote({required bool upvote, required bool replace}) {
    final result = applyVote(
      score: score,
      vote: vote,
      upvote: upvote,
      replace: replace,
    );
    return copyWith(score: result.score, vote: result.vote);
  }
}
