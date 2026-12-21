import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'filter.freezed.dart';

class PostFilter extends FilterController<Post>
    implements ValueNotifier<PostFilterValue> {
  PostFilter(this.client, [PostFilterValue? value, this.settings])
    : _value = value ?? const PostFilterValue() {
    client.traits.addListener(_updateDenyList);
    settings?.denylistEnabled.addListener(_updateDenyList);
    settings?.artistTagBlockEnabled.addListener(_updateDenyList);
    settings?.artistTagBlockTriggers.addListener(_updateDenyList);
    settings?.artistTagBlockedArtists.addListener(_updateDenyList);
  }

  final Client client;
  final Settings? settings;

  PostFilterValue _value;

  final Map<int, _PostFilterCache> _filterCache = {};
  final Set<String> _pendingDiscoveredArtists = {};
  bool _flushScheduled = false;

  static const Duration _staleAfter = Duration(minutes: 5);

  DateTime _evictedAt = DateTime.now();

  bool get _denylistMasterEnabled =>
      settings?.denylistEnabled.value ??
      client.storage.preferences.getBool('denylistEnabled') ??
      true;

  List<String> get denylist =>
      _denylistMasterEnabled ? client.traits.value.denylist : const [];

  void _updateDenyList() {
    _filterCache.clear();
    notifyListeners();
  }

  void _recordDiscoveredArtists(Iterable<String> artists) {
    final Settings? active = settings;
    if (active == null || !active.artistTagBlockEnabled.value) return;
    final Set<String> existing = active.artistTagBlockedArtists.value.toSet();
    bool added = false;
    for (final artist in artists) {
      if (!existing.contains(artist) && _pendingDiscoveredArtists.add(artist)) {
        added = true;
      }
    }
    if (!added || _flushScheduled) return;
    _flushScheduled = true;
    scheduleMicrotask(() {
      _flushScheduled = false;
      if (_pendingDiscoveredArtists.isEmpty) return;
      final merged = {
        ...active.artistTagBlockedArtists.value,
        ..._pendingDiscoveredArtists,
      }.toList()..sort();
      _pendingDiscoveredArtists.clear();
      if (!listEquals(merged, active.artistTagBlockedArtists.value)) {
        active.artistTagBlockedArtists.value = merged;
      }
    });
  }

  @override
  Object idOf(Post post) => post.id;

  @override
  bool filter(Post post) => allows(post);

  bool allows(PostSummary post) => !denies(post);

  @override
  PostFilterValue get value => _value;

  @override
  set value(PostFilterValue value) {
    if (_value == value) return;
    _value = value;
    notifyListeners();
  }

  bool get denying => value.denying;
  set denying(bool enabled) => value = value.copyWith(denying: enabled);

  List<String> get allowedEntries => value.allowedEntries;
  set allowedEntries(List<String> entries) {
    final newValue = value.copyWith(allowedEntries: entries);
    if (value == newValue) return;
    _filterCache.clear();
    value = newValue;
  }

  List<int> get allowedPosts => value.allowedPosts;
  set allowedPosts(List<int> posts) =>
      value = value.copyWith(allowedPosts: posts);

  void allow(int postId) {
    if (!allowedPosts.contains(postId)) {
      allowedPosts = [...allowedPosts, postId];
    }
  }

  void disallow(int postId) {
    allowedPosts = allowedPosts.where((id) => id != postId).toList();
  }

  void enable(String entry) {
    if (!allowedEntries.contains(entry)) {
      allowedEntries = [...allowedEntries, entry];
    }
  }

  void disable(String entry) {
    if (allowedEntries.contains(entry)) {
      allowedEntries = allowedEntries.where((e) => e != entry).toList();
    }
  }

  void toggle(String entry) {
    if (allowedEntries.contains(entry)) {
      disable(entry);
    } else {
      enable(entry);
    }
  }

  Map<String, int> get blockedCountsByEntry {
    if (!denying) return const {};
    final counts = <String, int>{};
    for (final post in tracked) {
      if (allowedPosts.contains(post.id)) continue;
      for (final entry in entriesFor(post)) {
        if (allowedEntries.contains(entry)) continue;
        counts[entry] = (counts[entry] ?? 0) + 1;
      }
    }
    return counts;
  }

  List<String> entriesFor(PostSummary post) {
    final now = DateTime.now();
    _evictStaleEntries(now);

    final cached = _filterCache[post.id];

    if (cached == null ||
        (!identical(cached.post, post) && cached.hash != post.hashCode)) {
      final List<String> activeDenylist = denylist;
      final List<String> deniers = activeDenylist.isEmpty
          ? <String>[]
          : post.getDeniers(activeDenylist).toList();
      final Settings? activeSettings = settings;
      if (_denylistMasterEnabled &&
          activeSettings != null &&
          activeSettings.artistTagBlockEnabled.value) {
        final Set<String> triggers = activeSettings.artistTagBlockTriggers.value
            .map((e) => e.trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toSet();
        final Set<String> blockedArtists = activeSettings
            .artistTagBlockedArtists
            .value
            .map((e) => e.trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toSet();
        final Set<String> newlyTriggered =
            ArtistTagBlocker.findTriggeredArtists([post], triggers);
        if (newlyTriggered.isNotEmpty) {
          _recordDiscoveredArtists(newlyTriggered);
        }
        final List<String> artistEntries = ArtistTagBlocker.matchedEntries(
          post,
          enabled: true,
          blockedArtists: {...blockedArtists, ...newlyTriggered},
          triggerTags: triggers,
        );
        for (final entry in artistEntries) {
          if (!deniers.contains(entry)) deniers.add(entry);
        }
      }
      _filterCache[post.id] = (
        post: post,
        hash: post.hashCode,
        entries: deniers,
        lastAccessed: now,
      );
      return deniers;
    }

    _filterCache[post.id] = (
      post: post,
      hash: cached.hash,
      entries: cached.entries,
      lastAccessed: now,
    );
    return cached.entries;
  }

  void _evictStaleEntries(DateTime now) {
    if (now.difference(_evictedAt) < _staleAfter) return;
    _evictedAt = now;
    final cutoff = now.subtract(_staleAfter);
    _filterCache.removeWhere((_, entry) => entry.lastAccessed.isBefore(cutoff));
  }

  bool blocks(PostSummary post) {
    if (!denying || !_denylistMasterEnabled) return false;
    return entriesFor(post).any((entry) => !allowedEntries.contains(entry));
  }

  bool denies(PostSummary post) {
    if (allowedPosts.contains(post.id)) return false;
    return blocks(post);
  }

  @override
  void dispose() {
    client.traits.removeListener(_updateDenyList);
    settings?.denylistEnabled.removeListener(_updateDenyList);
    settings?.artistTagBlockEnabled.removeListener(_updateDenyList);
    settings?.artistTagBlockTriggers.removeListener(_updateDenyList);
    settings?.artistTagBlockedArtists.removeListener(_updateDenyList);
    super.dispose();
  }
}

class FavoritePostFilter extends PostFilter {
  FavoritePostFilter(super.client, [super.value, super.settings]);

  @override
  bool allows(PostSummary post) {
    if (post.isFavorited) return true;
    return super.allows(post);
  }
}

typedef _PostFilterCache = ({
  PostSummary post,
  int hash,
  List<String> entries,
  DateTime lastAccessed,
});

@freezed
abstract class PostFilterValue with _$PostFilterValue {
  const factory PostFilterValue({
    @Default(true) bool denying,
    @Default([]) List<String> allowedEntries,
    @Default([]) List<int> allowedPosts,
  }) = _PostFilterValue;
}
