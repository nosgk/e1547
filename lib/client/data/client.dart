import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/flag/flag.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/reply/reply.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/ticket/ticket.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:e1547/wiki/wiki.dart';
import 'package:flutter/foundation.dart';

export 'package:dio/dio.dart' show CancelToken;

class Client with Disposable {
  Client({
    required this.identity,
    required this.traits,
    required this.storage,
    Duration? connectTimeout,
    ProxyConfig? proxy,
  }) : dio = createDefaultDio(
         identity,
         queryCache: storage.queryCache,
         connectTimeout: connectTimeout,
         proxy: proxy,
       );

  final Dio dio;
  final AppStorage storage;
  final Identity identity;
  final ValueNotifier<Traits> traits;

  late final AccountClient accounts = AccountClient(
    dio: dio,
    identity: identity,
    traits: traits,
    postsService: posts,
  );
  late final UserClient users = UserClient(dio: dio);

  late final PostClient posts = PostClient(
    dio: dio,
    pools: pools,
    traits: traits,
    identity: identity,
    recommendationSeeds: _collectRecommendationSeeds,
    recommendationViewedIds: _collectViewedPostIds,
    recommendationMode: () => RecommendationMode.fromName(
      storage.preferences.getString('recommendationMode'),
    ),
    recommendationFilterSeen: () =>
        storage.preferences.getBool('recommendationFilterSeen') ?? true,
    recommendationsEnabled: () =>
        storage.preferences.getBool('personalizedRecommendations') ?? true,
    denylistEnabled: () =>
        storage.preferences.getBool('denylistEnabled') ?? true,
  );

  Future<Set<int>> _collectViewedPostIds() async {
    final Set<int> viewed = {};
    try {
      final List<History> recent = await histories.page(
        limit: 500,
        query: const HistoryParams(
          categories: {HistoryCategory.items},
          types: {HistoryType.posts},
        ).toQuery(),
      );
      final RegExp pattern = RegExp(r'/posts/(\d+)');
      for (final History entry in recent) {
        final RegExpMatch? postMatch = pattern.firstMatch(entry.link);
        if (postMatch != null) {
          viewed.add(int.parse(postMatch.group(1)!));
        }
      }
    } on Object {
      // Ignore history read errors when filtering optional seen posts.
    }
    return viewed;
  }

  Future<List<RecommendationSeed>> _collectRecommendationSeeds() async {
    final List<RecommendationSeed> seeds = [];

    try {
      final List<Follow> followed = await follows.all();
      for (final Follow item in followed) {
        final List<String> tokens = TagMap(
          item.tags,
        ).keys.where((t) => !t.contains(':') && !t.startsWith('-')).toList();
        if (tokens.isEmpty) continue;
        seeds.add(
          RecommendationSeed(
            source: RecommendationSignalSource.followed,
            tagsByCategory: {'artist': tokens},
            interactedAt: item.updated,
          ),
        );
      }
    } on Object {
      // Ignore database read errors when collecting optional local seeds.
    }

    try {
      final List<History> recent = await histories.page(
        limit: 120,
        query: const HistoryParams(
          categories: {HistoryCategory.items},
          types: {HistoryType.posts},
        ).toQuery(),
      );
      final RegExp postLink = RegExp(r'/posts/(\d+)');
      for (final History entry in recent) {
        final RegExpMatch? match = postLink.firstMatch(entry.link);
        if (match == null) continue;
        final int? postId = int.tryParse(match.group(1)!);
        if (postId == null) continue;
        final Post? cached = posts.postCache.get(postId);
        if (cached == null) continue;
        final RecommendationSignalSource source;
        if ((cached.vote ?? 0) > 0) {
          source = RecommendationSignalSource.liked;
        } else if (cached.isFavorited) {
          source = RecommendationSignalSource.favorited;
        } else {
          source = RecommendationSignalSource.history;
        }
        seeds.add(
          RecommendationSeed(
            source: source,
            postId: cached.id,
            tagsByCategory: cached.tags,
            interactedAt: entry.visitedAt,
          ),
        );
      }
    } on Object {
      // Ignore history read errors when collecting optional local seeds.
    }

    return seeds;
  }

  late final TagClient tags = TagClient(dio: dio);
  late final WikiClient wikis = WikiClient(dio: dio);

  late final CommentClient comments = CommentClient(dio: dio);

  late final PoolClient pools = PoolClient(dio: dio);
  // TODO: add Sets

  late final TopicClient topics = TopicClient(dio: dio);
  late final ReplyClient replies = ReplyClient(dio: dio);

  late final FlagClient flags = FlagClient(dio: dio);
  late final TicketClient tickets = TicketClient(dio: dio);

  late final FollowClient follows = FollowClient(
    database: storage.sqlite,
    identity: identity,
    dio: dio,
  );

  late final FollowServer followServer = FollowServer(
    database: storage.sqlite,
    identity: identity,
    traits: traits,
    postsClient: posts,
    poolsClient: pools,
    tagsClient: tags,
    onSynced: () => dio.queryCache?.invalidateKey(follows.queryKey),
  );

  late final HistoryServer historyServer = HistoryServer(
    database: storage.sqlite,
    identity: identity,
    traits: traits,
  );

  late final HistoryClient histories = HistoryClient(
    server: historyServer,
    dio: dio,
  );

  @override
  void dispose() {
    dio.close();
    for (final client in [
      accounts,
      users,
      posts,
      tags,
      wikis,
      comments,
      pools,
      topics,
      replies,
      flags,
      tickets,
      follows,
      followServer,
      historyServer,
      histories,
    ]) {
      Disposable.tryDispose(client);
    }
    super.dispose();
  }
}

extension ClientExtension on Client {
  String get host => identity.host;
  bool get hasLogin => identity.username != null;
  String withHost(String path) => identity.withHost(path);
}
