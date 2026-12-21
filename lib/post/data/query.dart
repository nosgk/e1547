import 'dart:math';

import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';

/// The highest page number e621 serves, past which it rejects requests.
const int maxSitePage = 750;

/// Orders that preserve descending ID order so `page=b<id>` cursor pagination
/// works without duplicating or skipping posts.
const Set<String?> cursorOrders = {null, 'new', 'id', 'id_desc'};

/// Whether posts for [query] are served newest-first, enabling cursor paging.
bool servesNewestFirst(QueryMap? query) =>
    cursorOrders.contains(TagMap(query?['tags'])['order']);

final Expando<QueryLoader<int, Post>> _postLoaders = Expando();
final Expando<Map<String, Set<int>>> _byTagsSeen = Expando();

extension PostQuerying on PostClient {
  static const queryDomain = 'posts';

  List<Object> get queryKey => dio.identityQueryKey(queryDomain);

  CachedQuery get queryCache => dio.queryCache!;

  QueryBridge<Post, int> get postCache =>
      queryCache.bridge(queryKey, fromJson: Post.fromJson);

  QueryBridge<PartialPost, int> get partialPostCache => queryCache.bridge([
    ...queryKey,
    'partial',
  ], fromJson: PartialPost.fromJson);

  QueryLoader<int, Post> get postLoader => _postLoaders[this] ??= postCache
      .loader((ids) => byIds(ids: ids, hidden: true), limit: maxPageLimit);

  Query<Post> useGet({required int id, bool? vendored}) => Query(
    cache: queryCache,
    key: [...queryKey, id],
    queryFn: () => postLoader.require(id),
    config: postCache.getConfig(vendored: vendored),
  );

  Query<List<PartialPost>> useArtistRecommendations({required int id}) => Query(
    cache: queryCache,
    key: [...queryKey, 'recommendations', 'artist', id],
    queryFn: () async {
      final List<PartialPost> posts = await artistRecommendations(id: id);
      partialPostCache.savePage(posts);
      return posts;
    },
  );

  InfiniteQuery<List<int>, Object> usePageOfIds({required List<int> ids}) =>
      InfiniteQuery<List<int>, Object>(
        cache: queryCache,
        key: [...queryKey, 'page_of_ids', ids.join(',')],
        getNextArg: (state) => state == null || state.args.isEmpty ? 1 : null,
        config: pagedObjectIdConfig(),
        queryFn: (_) => byIds(ids: ids).then(postCache.savePage),
      );

  InfiniteQuery<List<int>, Object> usePage({required QueryMap? query}) {
    final normalized = _normalize(query);
    final tags = TagMap(normalized?['tags']);
    final order = tags['order'];
    final username = identity.username;

    if (tags.length == 2 && order == 'pool') {
      final poolId = int.tryParse(tags['pool'] ?? '');
      if (poolId != null) return useByPool(id: poolId);
    }
    if (tags['id'] case final id? when tags.length == 1 && id.contains(',')) {
      final List<int?> ids = id.split(',').map(int.tryParse).toList();
      if (!ids.contains(null)) return usePageOfIds(ids: ids.nonNulls.toList());
    }
    if (tags.length == 2 && order == 'id') {
      final parentId = int.tryParse(tags['parent'] ?? '');
      if (parentId != null) return useByParent(id: parentId);
    }
    if (tags.length == 2 &&
        order == 'fav' &&
        username != null &&
        tags['fav'] == username) {
      return useFavorites();
    }
    if (order == PostOrder.recommended.value) {
      return useRecommended(query: normalized);
    }

    return _usePage(query: normalized);
  }

  QueryMap? _normalize(QueryMap? query) {
    final tags = TagMap(query?['tags']);
    if (tags.length != 1) return query;
    if (tags['order'] != null) return query;

    if (int.tryParse(tags['pool'] ?? '') != null) {
      tags['order'] = 'pool';
      return {...?query, 'tags': tags.toString()};
    }
    final username = identity.username;
    if (username != null && tags['fav'] == username) {
      tags['order'] = 'fav';
      return {...?query, 'tags': tags.toString()};
    }
    return query;
  }

  InfiniteQuery<List<int>, Object> _usePage({required QueryMap? query}) {
    final bool cursor = servesNewestFirst(query);
    return InfiniteQuery<List<int>, Object>(
      cache: queryCache,
      key: [...queryKey, query],
      getNextArg: (state) => cursor
          ? state.nextCursorPage()
          : state.nextPageArg(maxPage: maxSitePage),
      config: pagedObjectIdConfig(),
      queryFn: (page) =>
          this.page(page: page, query: query).then(postCache.savePage),
    );
  }

  InfiniteQuery<List<int>, Object> useRecommended({QueryMap? query}) {
    List<RecommendationSeed>? collected;
    Set<int>? collectedViewed;
    final RecommendationMode mode =
        recommendationMode?.call() ?? RecommendationMode.balanced;
    final bool filterSeen = recommendationFilterSeen?.call() ?? true;
    return InfiniteQuery<List<int>, Object>(
      cache: queryCache,
      key: [...queryKey, 'recommended', query, mode.name, filterSeen],
      getNextArg: (state) => state.nextPageArg(maxPage: maxSitePage),
      config: pagedObjectIdConfig(),
      queryFn: (page) async {
        final TagMap baseTags = TagMap(query?['tags']);
        baseTags.remove('order');

        Future<List<int>> fallbackToRank() {
          final TagMap rankTags = TagMap.from(baseTags)
            ..['order'] = PostOrder.rank.value;
          return this
              .page(page: page, query: {...?query, 'tags': rankTags.toString()})
              .then(postCache.savePage);
        }

        if (!(recommendationsEnabled?.call() ?? true)) {
          return fallbackToRank();
        }

        final bool denylistOn = denylistEnabled?.call() ?? true;
        final List<String> denylist = denylistOn
            ? traits.value.denylist
            : const [];
        final List<RecommendationSeed> seeds = collected ??=
            await recommendationSeeds?.call() ?? const [];
        final Set<int> extraSeen = filterSeen
            ? (collectedViewed ??=
                  await recommendationViewedIds?.call() ?? const {})
            : const {};
        final LocalTagProfile profile = LocalRecommendationEngine.buildProfile(
          seeds,
          denylist: denylist,
          extraSeenPostIds: extraSeen,
        );
        if (profile.isColdStart) {
          return fallbackToRank();
        }

        final int budget = max(1, min(12, 38 - baseTags.length));
        final List<String> seedTags = profile.topSeedTags(
          limit: budget,
          maxArtistTags: mode.maxArtistSeedTags,
        );
        final String orClause = seedTags.map((t) => '~$t').join(' ');
        final String baseStr = baseTags.toString();
        final String combined = [
          if (baseStr.isNotEmpty) baseStr,
          if (orClause.isNotEmpty) orClause,
        ].join(' ');

        final TagMap discoveryTags = TagMap.from(baseTags)
          ..['order'] = PostOrder.rank.value;
        final (
          List<Post> personalCandidates,
          List<Post> discoveryCandidates,
        ) = await (
          this.page(page: page, query: {...?query, 'tags': combined}),
          this
              .page(
                page: page,
                limit: mode.discoveryLimit,
                query: {...?query, 'tags': discoveryTags.toString()},
              )
              .catchError((Object _) => const <Post>[]),
        ).wait;

        List<Post> rankedPersonal = LocalRecommendationEngine.rankCandidates(
          personalCandidates,
          profile: profile,
          denylist: denylist,
          excludeSeen: filterSeen,
          mode: mode,
        );
        if (rankedPersonal.isEmpty && personalCandidates.isNotEmpty) {
          rankedPersonal = LocalRecommendationEngine.rankCandidates(
            personalCandidates,
            profile: profile,
            denylist: denylist,
            excludeSeen: false,
            mode: mode,
          );
        }
        final List<Post> filteredDiscovery = [
          for (final p in discoveryCandidates)
            if (p.isDisplayable &&
                (denylist.isEmpty || p.getDeniers(denylist).isEmpty) &&
                (!filterSeen || !profile.seenPostIds.contains(p.id)))
              p,
        ];
        final List<Post> blended = LocalRecommendationEngine.blendPools(
          personal: rankedPersonal,
          discovery: filteredDiscovery,
          mode: mode,
        );
        return postCache.savePage(blended);
      },
    );
  }

  InfiniteQuery<List<int>, Object> useFavorites() =>
      InfiniteQuery<List<int>, Object>(
        cache: queryCache,
        key: [...queryKey, 'favorites'],
        getNextArg: (state) => state.nextPageArg(maxPage: maxSitePage),
        config: pagedObjectIdConfig(),
        queryFn: (page) => favorites(page: page).then(postCache.savePage),
      );

  InfiniteQuery<List<int>, Object> useByPool({required int id}) =>
      InfiniteQuery<List<int>, Object>(
        cache: queryCache,
        key: [...queryKey, 'by_pool', id],
        getNextArg: (state) => state.nextPageArg(),
        config: pagedObjectIdConfig(),
        queryFn: (page) async {
          final poolQuery = pools.useGet(id: id);
          await poolQuery.fetch();
          final pool = poolQuery.state.data;
          if (pool == null) return const [];
          final perPage = traits.value.perPage ?? 75;
          final ids = pool.postIds;
          final int pageNum = page is int ? page : 1;
          final lower = (pageNum - 1) * perPage;
          if (lower >= ids.length) return const [];
          final slice = ids.sublist(lower, min(lower + perPage, ids.length));
          final fetched = await byIds(ids: slice);
          return postCache.savePage(fetched);
        },
      );

  InfiniteQuery<List<int>, Object> useByParent({required int id}) {
    final QueryMap query = {'tags': 'parent:$id order:id'};
    final List<int> children =
        postCache.get(id)?.relationships.children ?? const [];
    return InfiniteQuery<List<int>, Object>(
      cache: queryCache,
      key: [...queryKey, query],
      getNextArg: (state) {
        if (state == null || state.args.isEmpty) return 1;
        if (children.isNotEmpty && children.length <= maxPageLimit) {
          return null;
        }
        return state.nextPageArg();
      },
      config: pagedObjectIdConfig(),
      queryFn: (page) => this
          .page(page: page, limit: maxPageLimit, query: query)
          .then(postCache.savePage),
    );
  }

  InfiniteQuery<List<int>, Object> useByTags({required List<String> tags}) {
    final int chunks = tags.isEmpty ? 1 : (tags.length / 40).ceil();
    final String tagsKey = tags.join(' ');
    return InfiniteQuery<List<int>, Object>(
      cache: queryCache,
      key: [...queryKey, 'by_tags', tags],
      getNextArg: (state) => state.nextPageArg(maxPage: maxSitePage ~/ chunks),
      config: pagedObjectIdConfig(),
      queryFn: (page) async {
        final int site = page is int ? page : 1;
        final Map<String, Set<int>> seenMap = _byTagsSeen[this] ??= {};
        if (site == 1) {
          seenMap[tagsKey] = <int>{};
        }
        final Set<int> seen = seenMap[tagsKey] ??= <int>{};
        final List<Post> fetched = [];
        for (int chunk = 1; chunk <= chunks; chunk++) {
          fetched.addAll(
            await byTags(
              tags: tags,
              page: ((site - 1) * chunks) + chunk,
              limit: maxPageLimit,
            ),
          );
        }
        postCache.savePage(fetched);
        final List<int> sorted = fetched.map((e) => e.id).toList()
          ..sort((a, b) => b.compareTo(a));
        return [
          for (final int id in sorted)
            if (seen.add(id)) id,
        ];
      },
    );
  }

  Query<List<Post>> useByIds({required List<int> ids}) => Query(
    cache: queryCache,
    key: [...queryKey, 'ids', ids],
    queryFn: () => byIds(ids: ids, hidden: true).then((fetched) {
      postCache.savePage(fetched);
      return fetched;
    }),
  );

  Mutation<void, PostEdit> useUpdate({required int id}) => Mutation(
    mutationFn: (edit) {
      final body = edit.toForm();
      if (body == null) return Future.value();
      return postCache.optimistic(
        id,
        edit.applyTo,
        () => update(id: id, data: body),
      );
    },
    onSuccess: (_, _) => get(id: id).then(postCache.set).ignore(),
  );

  Mutation<VoteResult, VoteRequest> useVote({required int id}) => Mutation(
    mutationFn: (p) async {
      final (:upvote, :replace) = p;
      final VoteResult result = await postCache.optimistic(
        id,
        (post) => post.withVote(upvote: upvote, replace: replace),
        () => vote(id: id, upvote: upvote, replace: replace),
      );
      postCache.update(
        id,
        (post) => post.copyWith(score: result.score, vote: result.ourScore),
      );
      return result;
    },
  );

  Mutation<int, int> useAddFavorite() => Mutation(
    mutationFn: (postId) async {
      final int count = await postCache.optimistic(
        postId,
        (post) => post.copyWith(isFavorited: true, favCount: post.favCount + 1),
        () => addFavorite(postId),
      );
      postCache.update(postId, (post) => post.copyWith(favCount: count));
      return count;
    },
  );

  Mutation<int, int> useRemoveFavorite() => Mutation(
    mutationFn: (postId) async {
      final int count = await postCache.optimistic(
        postId,
        (post) =>
            post.copyWith(isFavorited: false, favCount: post.favCount - 1),
        () => removeFavorite(postId),
      );
      postCache.update(postId, (post) => post.copyWith(favCount: count));
      return count;
    },
  );

  /// Total posts matching [tags], from `/posts/count.json`. `capped` marks
  /// the server-side truncation at ~240k results.
  Query<({int count, bool capped})> useCount({required String? tags}) => Query(
    cache: queryCache,
    key: [...queryKey, 'count', tags ?? ''],
    queryFn: () => postCount(tags: tags),
  );

  /// Resolves the best-available total count for a search query.
  ///
  /// Non-filtering `order:` clauses are stripped before counting. Single plain
  /// tags first query `/tags.json` for an uncapped exact count (case-insensitive)
  /// and fall back to `/posts/count.json` when absent (e.g. aliases, 0-post
  /// tags, or transient tag-index failures). Wildcards, negations, groups, and
  /// multi-tag queries go straight to `/posts/count.json`.
  Query<({int count, bool capped})> useSearchCount({
    required String? tags,
    required TagClient tagsClient,
  }) {
    final String canonical = canonicalSearchCountKey(tags) ?? '';
    final String? bare = bareSearchTag(tags);
    return Query(
      cache: queryCache,
      key: [...queryKey, 'search_count', bare ?? canonical],
      queryFn: () async {
        if (bare != null) {
          try {
            final List<Tag> matches = await tagsClient.page(
              query: {'search[name_matches]': bare},
              limit: 1,
            );
            for (final Tag tag in matches) {
              if (tag.name.toLowerCase() == bare) {
                return (count: tag.count, capped: false);
              }
            }
          } on Object {
            // Fall through to `/posts/count.json`.
          }
          return postCount(tags: bare);
        }
        return postCount(tags: canonical);
      },
    );
  }
}

/// Returns the filtering portion of [tags] used for counting search results,
/// or `null` when the query should not display a count (empty, `order:rank`,
/// `order:recommended`, or a pure `order:` query with no filters).
String? canonicalSearchCountKey(String? tags) {
  final TagMap map = TagMap(tags);
  if (map.isEmpty) return null;
  final String? order = map['order'];
  if (order == PostOrder.rank.value || order == PostOrder.recommended.value) {
    return null;
  }
  final TagMap filters = TagMap.from(map)..remove('order');
  final String encoded = filters.toString().trim();
  return encoded.isEmpty ? null : encoded;
}

/// Returns the normalized lowercase tag name when [tags] filters by a single
/// plain tag (after ignoring non-special `order:`), or `null` otherwise.
String? bareSearchTag(String? tags) {
  final String? canonical = canonicalSearchCountKey(tags);
  if (canonical == null) return null;
  final TagMap filters = TagMap(canonical);
  if (filters.length != 1 || filters.values.single.isNotEmpty) return null;
  final String key = filters.keys.single;
  if (key.isEmpty ||
      key.startsWith('-') ||
      key.startsWith('~') ||
      key.contains('(') ||
      key.contains(')') ||
      key.contains('*') ||
      key.contains(':')) {
    return null;
  }
  return key.toLowerCase();
}
