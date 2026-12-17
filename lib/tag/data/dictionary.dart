import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A single reverse-search match from Chinese text to an e621 tag.
typedef TagDictionaryMatch = ({String tag, String label});

/// Offline Chinese translation dictionary for common e621 tags.
///
/// Backed by `assets/i18n/tag_dict_zh.json` (combined from SleazyFork #554343
/// v2.2 by jcjyids and curated descriptions from `e1547_plus`, both GPL-3.0).
/// Lookups are O(1) on normalized tags; the reverse index for Chinese search
/// is built lazily on first query.
class TagDictionary extends ChangeNotifier {
  TagDictionary._();

  static final TagDictionary instance = TagDictionary._();

  static const String asset = 'assets/i18n/tag_dict_zh.json';

  static final RegExp _cjkPattern = RegExp(r'[\u4e00-\u9fff]');
  static final RegExp _prefixPattern = RegExp(r'^[~-]+');

  Map<String, String> _tags = const {};
  Map<String, String> _descriptions = const {};
  List<MapEntry<String, String>>? _reverseIndex;
  bool _loaded = false;
  Future<void>? _pending;

  bool get loaded => _loaded;
  int get count => _tags.length;

  /// Returns whether [text] contains at least one CJK Unified Ideograph.
  static bool containsCjk(String text) => _cjkPattern.hasMatch(text);

  /// Strips leading `-`/`~` modifiers, trims, lowercases, and converts spaces
  /// into underscores to match e621's canonical tag spelling.
  static String normalize(String rawTag) {
    final String stripped = rawTag.trim().replaceFirst(_prefixPattern, '');
    return stripped.toLowerCase().replaceAll(' ', '_');
  }

  /// Loads the bundled dictionary once. Concurrent callers share the same
  /// future, and failures never throw so offline lookups degrade cleanly.
  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _pending ??= _load().whenComplete(() => _pending = null);
  }

  Future<void> _load() async {
    try {
      final String raw = await rootBundle.loadString(asset);
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        final Object? rawTags = decoded['tags'];
        final Object? rawDesc = decoded['desc'];
        if (rawTags is Map<String, Object?>) {
          _tags = {
            for (final MapEntry(:key, :value) in rawTags.entries)
              if (value is String && value.isNotEmpty) key: value,
          };
        }
        if (rawDesc is Map<String, Object?>) {
          _descriptions = {
            for (final MapEntry(:key, :value) in rawDesc.entries)
              if (value is String && value.isNotEmpty) key: value,
          };
        }
        _reverseIndex = null;
      }
    } on Object catch (error, trace) {
      debugPrint('TagDictionary: failed to load dictionary: $error\n$trace');
    }
    _loaded = true;
    notifyListeners();
  }

  /// Returns the concise Chinese label for [rawTag], or `null` if unknown.
  String? lookup(String rawTag) {
    if (_tags.isEmpty) return null;
    final String key = normalize(rawTag);
    if (key.isEmpty) return null;
    return _tags[key];
  }

  /// Returns the curated Chinese explanation for [rawTag], or `null` if none.
  String? description(String rawTag) {
    if (_descriptions.isEmpty) return null;
    final String key = normalize(rawTag);
    if (key.isEmpty) return null;
    return _descriptions[key];
  }

  /// Searches tags whose Chinese label matches [query], ranked as:
  /// exact match > prefix match > substring match, breaking ties by shorter
  /// label, then shorter tag name, then alphabetical order.
  List<TagDictionaryMatch> searchChinese(String query, {int limit = 10}) {
    final String needle = query.trim().toLowerCase();
    if (needle.isEmpty || limit <= 0 || _tags.isEmpty) return const [];

    final List<MapEntry<String, String>> entries = _reverseIndex ??= _tags
        .entries
        .map((e) => MapEntry(e.key, e.value.toLowerCase()))
        .toList(growable: false);

    final List<TagDictionaryMatch> exact = [];
    final List<TagDictionaryMatch> prefix = [];
    final List<TagDictionaryMatch> contains = [];

    for (final entry in entries) {
      final String lower = entry.value;
      if (lower == needle) {
        exact.add((tag: entry.key, label: _tags[entry.key]!));
      } else if (lower.startsWith(needle)) {
        prefix.add((tag: entry.key, label: _tags[entry.key]!));
      } else if (lower.contains(needle)) {
        contains.add((tag: entry.key, label: _tags[entry.key]!));
      }
    }

    int compare(TagDictionaryMatch a, TagDictionaryMatch b) {
      final int byLabel = a.label.length.compareTo(b.label.length);
      if (byLabel != 0) return byLabel;
      final int byTag = a.tag.length.compareTo(b.tag.length);
      if (byTag != 0) return byTag;
      return a.tag.compareTo(b.tag);
    }

    exact.sort(compare);
    prefix.sort(compare);
    contains.sort(compare);

    final List<TagDictionaryMatch> results = [];
    for (final bucket in [exact, prefix, contains]) {
      for (final item in bucket) {
        results.add(item);
        if (results.length >= limit) return results;
      }
    }
    return results;
  }

  @visibleForTesting
  void loadForTest({
    required Map<String, String> tags,
    Map<String, String> descriptions = const {},
  }) {
    _tags = {
      for (final MapEntry(:key, :value) in tags.entries) normalize(key): value,
    };
    _descriptions = {
      for (final MapEntry(:key, :value) in descriptions.entries)
        normalize(key): value,
    };
    _reverseIndex = null;
    _loaded = true;
    notifyListeners();
  }

  @visibleForTesting
  void reset() {
    _tags = const {};
    _descriptions = const {};
    _reverseIndex = null;
    _loaded = false;
    _pending = null;
    notifyListeners();
  }
}
