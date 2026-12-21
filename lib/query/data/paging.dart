import 'package:e1547/query/query.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

extension QueryPagingState<T, Arg> on InfiniteQueryStatus<List<T>, Arg> {
  PagingState<Arg, T> get paging {
    return PagingState(
      pages: data?.pages,
      keys: data?.args,
      error: error,
      isLoading: switch (this) {
        InfiniteQueryLoading l =>
          l.isFetchingNextPage ||
              (l.isInitialFetch && (data?.pages ?? []).isEmpty),
        _ => false,
      },
      hasNextPage: switch (this) {
        InfiniteQuerySuccess e => e.hasNextPage,
        InfiniteQueryLoading l when l.isRefetching && !l.isFetchingNextPage =>
          false,
        _ => true,
      },
    );
  }
}

extension QueryDataIntPagingState<T> on InfiniteQueryData<List<T>, int>? {
  int? get nextPage => (this?.lastPage?.isNotEmpty ?? true)
      ? (this?.args.lastOrNull ?? 0) + 1
      : null;
}

/// Paging helpers for queries whose page arguments are either a page number
/// (an int) or a server cursor (a String such as `'b<id>'`).
extension QueryDataObjectPagingState<T extends Comparable<Object>>
    on InfiniteQueryData<List<T>, Object>? {
  /// Next page argument for numbered pagination, capped at [maxPage].
  Object? nextPageArg({int? maxPage}) {
    final data = this;
    if (data == null) return 1;
    final lastPage = data.lastPage;
    if (lastPage != null && lastPage.isEmpty) return null;
    final lastArg = data.args.lastOrNull;
    if (lastArg is! int) return null;
    final next = lastArg + 1;
    if (maxPage != null && next > maxPage) return null;
    return next;
  }

  /// Next page argument for descending-id cursor pagination (`b<id>` on e621).
  Object? nextCursorPage() {
    final data = this;
    if (data == null) return 1;
    final lastPage = data.lastPage;
    if (lastPage == null) return 1;
    if (lastPage.isEmpty) return null;
    final minPageItem = lastPage.reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    return 'b$minPageItem';
  }
}

extension InfiniteQueryRetry<T, Arg> on InfiniteQuery<List<T>, Arg> {
  /// Retries either the initial query (when no page has loaded yet) or the
  /// next page fetch.
  Future<void> retryPaging() {
    final pages = state.data?.pages;
    if (pages == null || pages.isEmpty) {
      return refetch();
    }
    return getNextPage();
  }
}

extension QueryStatusErroring<T> on QueryStatus<T> {
  Object? get error {
    return switch (this) {
      QueryError e => e.error,
      _ => null,
    };
  }
}

extension InfiniteQueryStatusErroring<T, Arg>
    on InfiniteQueryStatus<List<T>, Arg> {
  Object? get error {
    return switch (this) {
      InfiniteQueryError e => e.error,
      _ => null,
    };
  }
}
