import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final TagDictionary dict = TagDictionary.instance;

  tearDown(dict.reset);

  test('detects CJK ideographs and normalizes prefixes, case, and spaces', () {
    expect(TagDictionary.containsCjk('龙'), isTrue);
    expect(TagDictionary.containsCjk('dragon'), isFalse);
    expect(TagDictionary.normalize('-Blue_Dragon'), 'blue_dragon');
    expect(TagDictionary.normalize('~Red Fox '), 'red_fox');
  });

  test('looks up labels and curated descriptions with normalization', () {
    dict.loadForTest(
      tags: const {'fox': '狐狸', 'red_fox': '红狐'},
      descriptions: const {'fox': '狐狸。'},
    );
    expect(dict.lookup('FOX'), '狐狸');
    expect(dict.lookup('-red fox'), '红狐');
    expect(dict.lookup('unknown'), isNull);
    expect(dict.description('~Fox'), '狐狸。');
  });

  test('ranks Chinese reverse search: exact > prefix > contains', () {
    dict.loadForTest(
      tags: const {
        'dragon': '龙',
        'dragon_tail': '龙尾',
        'dragon_wings': '龙翅膀',
        'fire_dragon': '火龙',
      },
    );
    final List<TagDictionaryMatch> matches = dict.searchChinese('龙');
    expect(matches.map((m) => m.tag).toList(), [
      'dragon',
      'dragon_tail',
      'dragon_wings',
      'fire_dragon',
    ]);
    expect(dict.searchChinese('龙', limit: 2).length, 2);
    expect(dict.searchChinese('   '), isEmpty);
  });
}
