import 'package:e1547/translate/translate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MarkupProtector', () {
    test('protects and restores DText tags, id links, and Textile markers', () {
      final protector = MarkupProtector();
      const String source =
          'h2. Chapter One\n'
          '* See pool #50023\n'
          '[quote]Hello [b]world[/b]![/quote]';

      final String protected = protector.protect(source);
      expect(protected, isNot(contains('[quote]')));
      expect(protected, isNot(contains('pool #50023')));
      expect(protected, isNot(contains('h2.')));

      final String simulated = protected
          .replaceAll('Chapter One', '第一章')
          .replaceAll('See', '查看')
          .replaceAll('Hello', '你好')
          .replaceAll('world', '世界');

      final String restored = protector.restore(simulated);
      expect(restored, contains('h2. 第一章'));
      expect(restored, contains('* 查看 pool #50023'));
      expect(restored, contains('[quote]你好 [b]世界[/b]![/quote]'));
    });

    test('decodes HTML entities and strips invented or orphan tags', () {
      final protector = MarkupProtector();
      final String protected = protector.protect('[spoiler]Secret[/spoiler]');
      expect(protected, isNotEmpty);

      final String restored = protector.restore(
        'It&apos;s [url=https://evil.example]click[/url] [spoiler]秘密',
      );
      expect(restored, contains("It's"));
      expect(restored, isNot(contains('[url=')));
      expect(restored, isNot(contains('[spoiler]')));
    });

    test('re-synthesizes missing quote partner around paragraph', () {
      final protector = MarkupProtector();
      final String protected = protector.protect('[quote]Quoted line[/quote]');
      expect(protected, isNotEmpty);

      final String restored = protector.restore('引用内容[/quote]\n\n回复正文');
      expect(restored, '[quote]引用内容[/quote]\n\n回复正文');
    });
  });

  group('Translation helpers', () {
    test('maps edgeEngineLanguage codes', () {
      expect(edgeEngineLanguage('zh-CN'), 'zh-Hans');
      expect(edgeEngineLanguage('zh-TW'), 'zh-Hant');
      expect(edgeEngineLanguage('zh'), 'zh-Hans');
      expect(edgeEngineLanguage('ja'), 'ja');
    });

    test('flags non-loopback cleartext HTTP endpoints only', () {
      expect(isCleartextHttpUrl('http://api.example.com/v1'), isTrue);
      expect(isCleartextHttpUrl('https://api.example.com/v1'), isFalse);
      expect(isCleartextHttpUrl('http://localhost:11434/v1'), isFalse);
      expect(isCleartextHttpUrl('http://127.0.0.1:8080/v1'), isFalse);
      expect(isCleartextHttpUrl(''), isFalse);
    });
  });
}
