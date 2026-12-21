import 'package:e1547/pool/pool.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Pool makePool(int id, String name, {String description = ''}) => Pool(
    id: id,
    name: name,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
    description: description,
    postIds: const [],
    postCount: 1,
    active: true,
  );

  group('Pool chapters', () {
    test('parses Arabic, Roman, and Chinese chapter indices', () {
      final a = parsePoolChapter('Star_Journey_Chapter_3');
      expect(a?.seriesKey, 'star_journey');
      expect(a?.chapter, 3);

      final b = parsePoolChapter('Star_Journey_Part_IV');
      expect(b?.seriesKey, 'star_journey');
      expect(b?.chapter, 4);

      final c = parsePoolChapter('星海物语_第十二章');
      expect(c?.seriesKey, '星海物语');
      expect(c?.chapter, 12);
    });

    test('finds immediate previous and next sibling chapters', () {
      final ch1 = makePool(1, 'Comic_Chapter_1');
      final ch2 = makePool(2, 'Comic_Chapter_2');
      final ch3 = makePool(3, 'Comic_Chapter_3');
      final other = makePool(9, 'Other_Chapter_1');

      final adj = findAdjacentChapters(ch2, [ch3, other, ch1, ch2]);
      expect(adj.previous?.id, 1);
      expect(adj.next?.id, 3);
    });

    test('extracts previous and next pool links from description', () {
      final links = parsePoolDescriptionLinks(
        'Previous: pool #100\nNext: https://e621.net/pools/102',
        currentPoolId: 101,
      );
      expect(links.previousId, 100);
      expect(links.nextId, 102);
      expect(links.allIds, [100, 102]);
    });
  });
}
