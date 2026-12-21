/// Placeholder extraction and restoration for DText markup.
///
/// The translation engine must never see raw DText: `[b]`, `[quote]` and
/// `[url=...]` tags would be mangled or understood as markup; Textile
/// block markers (`h2.`, `* `) can be translated as ordinary words and
/// stop the DText grammar recognizing the block; and bare id links —
/// `pool #50023`, `user #123` — can lose their prefixes (`pool` becomes
/// `池`). The protector swaps those syntax markers for private-use
/// placeholders, which translation engines normally leave alone, and
/// puts them back after the answer returns.
library;

/// Holds the tags of one text across a translation.
class MarkupProtector {
  static final RegExp _tag = RegExp(r'\[[^\[\]]+\]');

  static final RegExp _textileBlockMarker = RegExp(
    r'^(?:h[1-6]\.|\*+(?= ))',
    multiLine: true,
    caseSensitive: false,
  );

  static final RegExp _idLink = RegExp(
    r'(?<![a-z])(?:post changes|take down request|take down|takedown request'
    r'|takedown|mod action|post|thumb|flag|note|forum|topic|comment|pool'
    r'|user|artist|ban|bur|alias|implication|record|wiki|set|blip|ticket)'
    r'\s+#(\d+)(?!\w)',
    caseSensitive: false,
  );

  static final RegExp _paddedPlaceholder = RegExp(
    r'(\s*)[\uE000\uE001]\s*(\d+)\s*[\uE000\uE001](\s*)',
  );

  static final RegExp _escapedPlaceholder = RegExp('&#(5734[45]);');

  static final RegExp _namedEntity = RegExp(
    '&(?:apos|quot|lt|gt|nbsp|amp|hellip|mdash|ndash'
    '|#x27|#39|#160|#8217|#x2019|#8212|#x2014|#8211|#x2013|#8230|#x2026);',
  );

  static String _entityOf(String reference) => switch (reference) {
    '&apos;' || '&#39;' || '&#x27;' => "'",
    '&quot;' => '"',
    '&lt;' => '<',
    '&gt;' => '>',
    '&nbsp;' || '&#160;' => ' ',
    '&amp;' => '&',
    '&hellip;' || '&#8230;' || '&#x2026;' => '…',
    '&mdash;' || '&#8212;' || '&#x2014;' => '—',
    '&ndash;' || '&#8211;' || '&#x2013;' => '–',
    '&#8217;' || '&#x2019;' => '’',
    _ => reference,
  };

  static final RegExp _strayRunes = RegExp(
    '\uE000\\s*\\d*|\\d*\\s*\uE000|\uE001',
  );

  static final RegExp _residualIndex = RegExp(
    r'(?:(?<=^)|(?<=[\s\[]))(\d+)(?=[\s\[,!.\]]|$)',
  );

  final Map<String, String> _placeholders = {};
  final Map<String, (String, String)> _padding = {};

  String _placeholder(int index) => '\uE000$index\uE001';

  static bool _isWs(int codeUnit) =>
      codeUnit == 0x20 ||
      codeUnit == 0x09 ||
      codeUnit == 0x0a ||
      codeUnit == 0x0d;

  /// Returns [dtext] with every DText tag, id link, and Textile block marker
  /// replaced by a private-use placeholder.
  String protect(String dtext) {
    _placeholders.clear();
    _padding.clear();
    var index = 0;

    String placeholderFor(String subject, String text, int start, int end) {
      final placeholder = _placeholder(index++);
      _placeholders[placeholder] = text;
      final leftBuffer = StringBuffer();
      var i = start - 1;
      while (i >= 0 && _isWs(subject.codeUnitAt(i))) {
        leftBuffer.writeCharCode(subject.codeUnitAt(i));
        i--;
      }
      final left = String.fromCharCodes(
        leftBuffer.toString().codeUnits.reversed,
      );
      final rightBuffer = StringBuffer();
      var j = end;
      while (j < subject.length && _isWs(subject.codeUnitAt(j))) {
        rightBuffer.writeCharCode(subject.codeUnitAt(j));
        j++;
      }
      _padding[placeholder] = (left, rightBuffer.toString());
      return placeholder;
    }

    final tagged = dtext.replaceAllMapped(_tag, (match) {
      return placeholderFor(dtext, match[0]!, match.start, match.end);
    });
    final linked = tagged.replaceAllMapped(_idLink, (match) {
      return placeholderFor(tagged, match[0]!, match.start, match.end);
    });
    return linked.replaceAllMapped(_textileBlockMarker, (match) {
      return placeholderFor(linked, match[0]!, match.start, match.end);
    });
  }

  /// Restores protected placeholders back into [translated], decoding HTML
  /// entities and stripping stray/invented/unbalanced tags safely.
  String restore(String translated) {
    final unescaped = translated
        .replaceAllMapped(_namedEntity, (match) => _entityOf(match[0]!))
        .replaceAllMapped(
          _escapedPlaceholder,
          (match) => String.fromCharCode(int.parse(match[1]!)),
        );
    final restored = unescaped.replaceAllMapped(_paddedPlaceholder, (match) {
      final placeholder = '\uE000${match[2]}\uE001';
      final tag = _placeholders[placeholder] ?? '';
      final (wsBefore, wsAfter) = _padding[placeholder] ?? ('', '');
      var restoredTag = tag;
      if (wsBefore.isEmpty) {
        restoredTag = restoredTag.replaceFirst(RegExp(r'^\s+'), '');
      }
      if (wsAfter.isEmpty) {
        restoredTag = restoredTag.replaceFirst(RegExp(r'\s+$'), '');
      }
      return '$wsBefore$restoredTag$wsAfter';
    });
    final cleaned = restored.replaceAll(_strayRunes, '');
    final tagIndices = {
      for (final entry in _placeholders.entries)
        if (entry.value.startsWith('[') && entry.value.endsWith(']')) entry.key,
    };
    final residueCleaned = cleaned.replaceAllMapped(_residualIndex, (match) {
      final index = int.tryParse(match[1]!);
      if (index == null) return match[0]!;
      return tagIndices.contains(_placeholder(index)) ? '' : match[0]!;
    });
    final whitespaceTrimmed = residueCleaned
        .replaceAll(RegExp(r' {2,}'), ' ')
        .trimLeft();

    final sourceTags = _placeholders.values
        .where((value) => value.startsWith('[') && value.endsWith(']'))
        .toList(growable: false);
    final tagPattern = RegExp(r'\[[^\[\]]+\]');
    final answerTags = tagPattern
        .allMatches(whitespaceTrimmed)
        .map((m) => m[0]!)
        .toList();
    if (answerTags.length <= sourceTags.length) {
      return _balancePairs(whitespaceTrimmed);
    }
    final budget = <String, int>{};
    for (final tag in sourceTags) {
      budget[tag] = (budget[tag] ?? 0) + 1;
    }
    var stripped = whitespaceTrimmed;
    for (final tag in answerTags) {
      if ((budget[tag] ?? 0) > 0) {
        budget[tag] = budget[tag]! - 1;
      } else {
        final last = stripped.lastIndexOf(tag);
        if (last >= 0) {
          stripped =
              stripped.substring(0, last) +
              stripped.substring(last + tag.length);
        }
      }
    }
    return _balancePairs(stripped);
  }

  static const List<String> _pairedTags = [
    'quote',
    'section',
    'spoiler',
    'code',
  ];

  static final Map<String, RegExp> _openerOverrides = {
    'spoiler': RegExp(r'\[spoilers?(?:=[^\]]*)?\]', caseSensitive: false),
    'section': RegExp(
      r'\[section(?:=[^\]]*|,expanded(?:=[^\]]*)?)?\]',
      caseSensitive: false,
    ),
  };
  static final Map<String, RegExp> _closerOverrides = {
    'spoiler': RegExp(r'\[/spoilers?\]', caseSensitive: false),
  };

  static String _dropEmptyContainers(String text) {
    var result = text;
    for (final tag in _pairedTags) {
      final opener =
          _openerOverrides[tag] ??
          RegExp('\\[$tag(?:=[^\\]]*)?\\]', caseSensitive: false);
      final closer =
          _closerOverrides[tag] ?? RegExp('\\[/$tag\\]', caseSensitive: false);
      result = result.replaceAllMapped(
        RegExp('${opener.pattern}\\s*${closer.pattern}', caseSensitive: false),
        (match) => '',
      );
    }
    return result;
  }

  String _balancePairs(String text) {
    var result = _dropEmptyContainers(text);
    for (final tag in _pairedTags) {
      final opener =
          _openerOverrides[tag] ??
          RegExp('\\[$tag(?:=[^\\]]*)?\\]', caseSensitive: false);
      final closer =
          _closerOverrides[tag] ?? RegExp('\\[/$tag\\]', caseSensitive: false);
      final matches = <(int, int, bool)>[];
      for (final match in opener.allMatches(result)) {
        matches.add((match.start, match.end, true));
      }
      for (final match in closer.allMatches(result)) {
        matches.add((match.start, match.end, false));
      }
      matches.sort((a, b) => a.$1.compareTo(b.$1));
      final openStack = <(int, int)>[];
      final removals = <(int, int)>[];
      final insertions = <(int, String)>[];
      for (final (start, end, isOpener) in matches) {
        if (isOpener) {
          openStack.add((start, end));
        } else if (openStack.isNotEmpty) {
          openStack.removeLast();
        } else if (tag == 'quote' && !_insideCodeBlock(result, start)) {
          final insertAt = _paragraphStartBefore(result, start);
          insertions.add((insertAt, '[quote]'));
        } else if (!_insideCodeBlock(result, start)) {
          removals.add((start, end));
        }
      }
      for (final (start, end) in openStack) {
        if (tag == 'quote' && !_insideCodeBlock(result, start)) {
          insertions.add((_paragraphEndAfter(result, end), '[/quote]'));
        } else if (!_insideCodeBlock(result, start)) {
          removals.add((start, end));
        }
      }
      if (removals.isEmpty && insertions.isEmpty) continue;
      final edits = <(int, int, String)>[
        for (final (start, end) in removals) (start, end, ''),
        for (final (at, text) in insertions) (at, at, text),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      final buffer = StringBuffer();
      var cursor = 0;
      for (final (start, end, replacement) in edits) {
        if (start < cursor) continue;
        buffer.write(result.substring(cursor, start));
        buffer.write(replacement);
        cursor = end;
      }
      buffer.write(result.substring(cursor));
      result = buffer.toString();
    }
    return _dropEmptyContainers(result);
  }

  List<String> extractTags(String dtext) =>
      _tag.allMatches(dtext).map((match) => match[0]!).toList();

  static final RegExp _paragraphBreak = RegExp(r'\r?\n\r?\n');
  static final RegExp _lineBreak = RegExp(r'\r?\n');
  static final RegExp _codeOpener = RegExp(
    r'\[code(?:=[^\]]*)?\]',
    caseSensitive: false,
  );
  static final RegExp _codeCloser = RegExp(r'\[/code\]', caseSensitive: false);

  int _paragraphStartBefore(String text, int end) {
    final breaks = _paragraphBreak
        .allMatches(text)
        .where((m) => m.end <= end)
        .toList();
    if (breaks.isNotEmpty) return breaks.last.end;
    final lines = _lineBreak
        .allMatches(text)
        .where((m) => m.end <= end)
        .toList();
    if (lines.isNotEmpty) return lines.last.end;
    return 0;
  }

  int _paragraphEndAfter(String text, int start) {
    final paragraph = _paragraphBreak.firstMatch(text.substring(start));
    if (paragraph != null) return start + paragraph.start;
    final line = _lineBreak.firstMatch(text.substring(start));
    if (line != null) return start + line.start;
    return text.length;
  }

  bool _insideCodeBlock(String text, int position) {
    var depth = 0;
    final matches = <(int, int, bool)>[];
    for (final m in _codeOpener.allMatches(text)) {
      matches.add((m.start, m.end, true));
    }
    for (final m in _codeCloser.allMatches(text)) {
      matches.add((m.start, m.end, false));
    }
    matches.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (start, _, isOpener) in matches) {
      if (start >= position) break;
      depth += isOpener ? 1 : (depth > 0 ? -1 : 0);
    }
    return depth > 0;
  }
}
