import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;

  setUp(() async => env = await TestEnvironment.start());

  tearDown(() => env.dispose());

  test('canonicalSearchCountKey and bareSearchTag classify queries', () {
    expect(canonicalSearchCountKey(null), isNull);
    expect(canonicalSearchCountKey('   '), isNull);
    expect(canonicalSearchCountKey('order:rank'), isNull);
    expect(canonicalSearchCountKey('order:recommended'), isNull);
    expect(canonicalSearchCountKey('order:score'), isNull);
    expect(canonicalSearchCountKey('dragon order:score'), 'dragon');
    expect(bareSearchTag('DRAGON'), 'dragon');
    expect(bareSearchTag('dragon order:score'), 'dragon');
    expect(bareSearchTag('cat*'), isNull);
    expect(bareSearchTag('-dragon'), isNull);
    expect(bareSearchTag('~dragon'), isNull);
    expect(bareSearchTag('dragon wolf'), isNull);
  });

  test(
    'useSearchCount resolves exact bare tag and case-insensitive match',
    () async {
      env.fake.state.tags.add({
        ...env.fake.state.tags.first,
        'name': 'dragon',
        'post_count': 483884,
      });

      final lower = env.client.posts.useSearchCount(
        tags: 'dragon order:score',
        tagsClient: env.client.tags,
      );
      await lower.fetch();
      expect(lower.state.data, (count: 483884, capped: false));
      expect(
        env.fake.requests.any((r) => r.path == '/posts/count.json'),
        isFalse,
      );

      env.fake.requests.clear();
      final upper = env.client.posts.useSearchCount(
        tags: 'DRAGON',
        tagsClient: env.client.tags,
      );
      await upper.fetch();
      expect(upper.state.data, (count: 483884, capped: false));
    },
  );

  test(
    'useSearchCount falls back to /posts/count.json for aliases and wildcards',
    () async {
      final alias = env.client.posts.useSearchCount(
        tags: 'k9',
        tagsClient: env.client.tags,
      );
      await alias.fetch();
      expect(alias.state.data?.count, env.fake.state.posts.length);
      expect(
        env.fake.requests.map((r) => r.path),
        containsAllInOrder(['/tags.json', '/posts/count.json']),
      );

      env.fake.requests.clear();
      final wildcard = env.client.posts.useSearchCount(
        tags: 'cat*',
        tagsClient: env.client.tags,
      );
      await wildcard.fetch();
      expect(wildcard.state.data?.count, env.fake.state.posts.length);
      expect(env.fake.requests.map((r) => r.path), ['/posts/count.json']);
    },
  );
}
