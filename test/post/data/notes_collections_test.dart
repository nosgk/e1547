import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PostNoteStore', () {
    test('persists, trims, and removes personal post notes', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = PostNoteStore(prefs);
      expect(store.noteFor(101), isNull);
      expect(store.hasNote(101), isFalse);

      await store.setNote(101, '  great shading study  ');
      expect(store.noteFor(101), 'great shading study');
      expect(store.hasNote(101), isTrue);

      final reloaded = PostNoteStore(prefs);
      expect(reloaded.noteFor(101), 'great shading study');

      await reloaded.setNote(101, '   ');
      expect(reloaded.noteFor(101), isNull);
      expect(reloaded.hasNote(101), isFalse);
    });
  });

  group('PostCollectionStore', () {
    test('creates, renames, updates posts, and deletes collections', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = PostCollectionStore(prefs);

      final PostCollection c = await store.createCollection('Lighting refs');
      expect(store.all, hasLength(1));
      expect(c.name, 'Lighting refs');

      await store.addPosts(c.id, [10, 20, 10]);
      expect(store.byId(c.id)!.postIds, [10, 20]);
      expect(store.collectionsContaining(20).map((e) => e.id), [c.id]);

      await store.togglePost(c.id, 20);
      expect(store.byId(c.id)!.postIds, [10]);

      await store.renameCollection(c.id, 'Color refs');
      expect(store.byId(c.id)!.name, 'Color refs');

      final reloaded = PostCollectionStore(prefs);
      expect(reloaded.byId(c.id)!.name, 'Color refs');
      expect(reloaded.byId(c.id)!.postIds, [10]);

      await reloaded.deleteCollection(c.id);
      expect(reloaded.all, isEmpty);
    });
  });
}
