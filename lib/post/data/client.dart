import 'dart:math';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';

class PostClient {
  PostClient({
    required this.dio,
    required this.pools,
    required this.traits,
    required this.identity,
    this.recommendationSeeds,
    this.recommendationViewedIds,
    this.recommendationMode,
    this.recommendationFilterSeen,
    this.recommendationsEnabled,
    this.denylistEnabled,
  });

  final Dio dio;
  final PoolClient pools;
  final ValueNotifier<Traits> traits;
  final Identity identity;
  final Future<List<RecommendationSeed>> Function()? recommendationSeeds;
  final Future<Set<int>> Function()? recommendationViewedIds;
  final RecommendationMode Function()? recommendationMode;
  final bool Function()? recommendationFilterSeen;
  final bool Function()? recommendationsEnabled;
  final bool Function()? denylistEnabled;

  Future<Post> get({required int id, CancelToken? cancelToken}) => dio
      .get(
        '/posts/$id.json',
        queryParameters: {'v2': true, 'mode': 'extended'},
        cancelToken: cancelToken,
      )
      .then((response) => E621Post.fromJson(response.data));

  Future<List<Post>> page({
    Object? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) => _search(
    page: page,
    limit: limit,
    query: query,
    cancelToken: cancelToken,
  ).then(_filter);

  Future<List<Post>> _search({
    Object? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    // Incoming guardrails (docs/e621-api.md §2): the API hard-caps the page
    // size at 320 and rejects numbered pages past 750 — bulk iteration has
    // to use the `page=b<id>` cursor instead. Clamping here keeps every
    // call site legal by construction.
    final Object? safePage = page;
    if (safePage is int && safePage > PostSearchUrlCodec.maxNumberedPage) {
      throw ArgumentError.value(
        safePage,
        'page',
        'numbered pages above '
            '${PostSearchUrlCodec.maxNumberedPage} are rejected by the API; '
            'paginate with the page=b<id> cursor instead',
      );
    }
    return dio
        .get(
          '/posts.json',
          queryParameters: {
            'page': safePage,
            'limit': limit?.clamp(1, PostSearchUrlCodec.maxLimit),
            'v2': true,
            'mode': 'extended',
            ...?query,
          }.toQuery(),
          cancelToken: cancelToken,
        )
        .then(
          (response) =>
              (response.data as List).map<Post>(E621Post.fromJson).toList(),
        );
  }

  /// Total posts matching [tags], from `/posts/count.json`. The server caps
  /// the reported count at ~240k (`capped` marks that truncation); bare
  /// tags have an exact alternative in the tags index.
  Future<({int count, bool capped})> postCount({
    String? tags,
    CancelToken? cancelToken,
  }) => dio
      .get(
        '/posts/count.json',
        queryParameters: {'tags': tags ?? ''}.toQuery(),
        cancelToken: cancelToken,
      )
      .then((response) {
        final data = response.data;
        final count = data is Map ? data['count'] : null;
        if (count is! num) {
          throw const FormatException('missing post count');
        }
        return (count: count.toInt(), capped: data['capped'] == true);
      });

  /// Filters out "broken" posts.
  /// Flash posts are considered to be broken by default, since we will not be able to display them.
  /// Censored posts, which have contentious tags and are unavailable to anonymous users, are also considered broken.
  /// Posts which are not deleted but have no file are censored.
  List<Post> _filter(List<Post> posts) => posts
      .whereNot((post) => !post.isDeleted && post.file == null)
      .whereNot((post) => post.ext == 'swf')
      .toList();

  Future<List<Post>> byIds({
    required List<int> ids,
    bool hidden = false,
    CancelToken? cancelToken,
  }) async {
    if (ids.isEmpty) return [];
    String filter = 'id:${ids.join(',')}';
    if (hidden) filter = '$filter status:any';
    List<Post> found = await _search(
      query: {'tags': filter},
      limit: min(ids.length, maxPageLimit),
      cancelToken: cancelToken,
    );
    if (!hidden) found = _filter(found);
    Map<int, Post> table = {for (Post e in found) e.id: e};
    return ids.map((e) => table[e]).nonNulls.toList();
  }

  Future<List<PartialPost>> artistRecommendations({
    required int id,
    int? limit,
    CancelToken? cancelToken,
  }) => dio
      .get(
        '/posts/$id/similar/artist.json',
        queryParameters: {'limit': limit}.toQuery(),
        cancelToken: cancelToken,
      )
      .then((response) {
        final Map<int, PartialPost> posts = {
          for (final PartialPost post
              in (response.data['post_data'] as List).map(
                E621Post.partialFromJson,
              ))
            post.id: post,
        };
        return [
          for (final Map<String, dynamic> result
              in (response.data['results'] as List)
                  .cast<Map<String, dynamic>>())
            if (posts[result['post_id']] case final PartialPost post) post,
        ];
      });

  Future<List<Post>> byTags({
    required List<String> tags,
    int? page,
    int? limit,
    CancelToken? cancelToken,
  }) async {
    page ??= 1;
    tags = tags.where((e) => !e.contains(' ') && !e.contains(':')).toList();
    if (tags.isEmpty) return [];
    int max = 40;
    int pages = (tags.length / max).ceil();
    int chunkSize = (tags.length / pages).ceil();

    int tagPage = page % pages != 0 ? page % pages : pages;
    int sitePage = (page / pages).ceil();

    List<String> chunk = tags
        .sublist((tagPage - 1) * chunkSize)
        .take(chunkSize)
        .toList();
    String filter = chunk.map((e) => '~$e').join(' ');
    return this.page(
      page: sitePage,
      query: {'tags': filter},
      limit: limit,
      cancelToken: cancelToken,
    );
  }

  Future<void> update({required int id, required Map<String, String?> data}) =>
      dio.put('/posts/$id.json', data: FormData.fromMap(data));

  Future<VoteResult> vote({
    required int id,
    required bool upvote,
    required bool replace,
  }) => dio
      .post(
        '/posts/$id/votes.json',
        queryParameters: {'score': upvote ? 1 : -1, 'no_unvote': replace},
      )
      .then((response) => VoteResult.fromJson(response.data));

  Future<List<Post>> favorites({
    Object? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    final Map<String, String>? filteredQuery = query == null
        ? null
        : (Map<String, String>.of(query)..remove('tags'));
    return dio
        .get(
          '/favorites.json',
          queryParameters: {
            'page': page,
            'limit': limit,
            'v2': true,
            'mode': 'extended',
            // may not contain tags, or we get redirected to a html page
            ...?filteredQuery,
          },
          cancelToken: cancelToken,
        )
        .then(
          (response) => (response.data as List<dynamic>)
              .map<Post>(E621Post.fromJson)
              .where((post) => !post.isDeleted && post.file != null)
              .toList(),
        );
  }

  Future<int> addFavorite(int postId, {CancelToken? cancelToken}) => dio
      .post(
        '/favorites.json',
        queryParameters: {'post_id': postId},
        cancelToken: cancelToken,
      )
      .then((response) => response.data['favorite_count'] as int);

  Future<int> removeFavorite(int postId, {CancelToken? cancelToken}) => dio
      .delete('/favorites/$postId.json', cancelToken: cancelToken)
      .then((response) => response.data['favorite_count'] as int);
}
