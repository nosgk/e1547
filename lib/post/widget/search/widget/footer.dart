import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Paging readouts for the footer of a posts list.
extension PostListPaging on InfiniteQueryStatus<List<Post>, Object> {
  int get currentPage {
    final data = this.data;
    if (data == null) return 0;
    var end = data.pages.length;
    while (end > 0 && data.pages[end - 1].isEmpty) {
      end--;
    }
    final args = data.args.take(end).toList();
    final pageArgs = args.isEmpty ? data.args : args;
    final pageNumber = pageArgs.whereType<int>().lastOrNull ?? 0;
    final cursorPages = pageArgs.whereType<String>().length;
    return pageNumber + cursorPages;
  }

  bool get atSitePageLimit => switch (this) {
    InfiniteQuerySuccess e =>
      !e.hasNextPage && e.data.args.lastOrNull == maxSitePage,
    _ => false,
  };
}

/// Waits out the fetch a posts search currently has in flight.
Future<void> awaitPostsSearchSettled({
  required InfiniteQuery<List<Object>, Object> query,
}) async {
  while (true) {
    while (query.state is InfiniteQueryLoading) {
      await query.stream.firstWhere((state) => state is! InfiniteQueryLoading);
    }
    await null;
    if (query.state is! InfiniteQueryLoading) break;
  }
}

/// Jumps a posts search to [page].
Future<void> jumpPostsSearchToPage({
  required InfiniteQuery<List<Object>, Object> query,
  required int page,
  ScrollController? scrollController,
}) async {
  if (scrollController?.hasClients ?? false) {
    scrollController!.animateTo(
      0,
      duration: defaultAnimationDuration,
      curve: Curves.easeInOut,
    );
  }
  await awaitPostsSearchSettled(query: query);
  query.setData(
    InfiniteQueryData<List<int>, Object>(pages: const [], args: [page]),
  );
  query.invalidate();
}

/// The footer of a posts list: reports page/post counts and offers page jumping.
class PostListFooter extends StatefulWidget {
  const PostListFooter({
    super.key,
    required this.state,
    required this.query,
    required this.scrollController,
  });

  final InfiniteQueryStatus<List<Post>, Object> state;
  final InfiniteQuery<List<Object>, Object> query;
  final ScrollController scrollController;

  @override
  State<PostListFooter> createState() => _PostListFooterState();
}

class _PostListFooterState extends State<PostListFooter> {
  int? _pendingPage;
  bool _isJumping = false;

  Future<void> jumpToPage(BuildContext context) async {
    final page = await showPageJumpPrompt(
      context: context,
      currentPage: widget.state.currentPage,
    );
    if (page == null || !mounted) return;
    setState(() => _pendingPage = page);
    _applyPendingJumps();
  }

  Future<void> _applyPendingJumps() async {
    if (_isJumping) return;
    _isJumping = true;
    try {
      while (mounted) {
        final page = _pendingPage;
        if (page == null) return;
        await awaitPostsSearchSettled(query: widget.query);
        if (!mounted) return;
        if (_pendingPage == null) return;
        if (_pendingPage != page) continue;
        setState(() => _pendingPage = null);
        await jumpPostsSearchToPage(
          query: widget.query,
          page: page,
          scrollController: widget.scrollController,
        );
      }
    } finally {
      _isJumping = false;
    }
  }

  void _cancelPendingJump() {
    setState(() => _pendingPage = null);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.state.data;
    if (data == null) return const SizedBox.shrink();
    final bool ended = switch (widget.state) {
      InfiniteQuerySuccess success =>
        !success.hasNextPage || success.data.pages.lastOrNull?.isEmpty == true,
      _ => false,
    };
    if (ended && data.pages.expand((page) => page).isEmpty) {
      return const SizedBox.shrink();
    }

    final pendingPage = _pendingPage;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Dimmed(
                child: pendingPage != null
                    ? Text(
                        'Going to page {page}...'.trArgs({'page': pendingPage}),
                      )
                    : Text(
                        'Page {page} · {count} posts'.trArgs({
                          'page': widget.state.currentPage,
                          'count': data.pages.expand((page) => page).length,
                        }),
                      ),
              ),
            ),
            if (pendingPage != null)
              IconButton(
                tooltip: 'Cancel'.tr,
                onPressed: _cancelPendingJump,
                icon: const Icon(Icons.close),
              ),
            IconButton(
              tooltip: 'Jump to page'.tr,
              onPressed: () => jumpToPage(context),
              icon: const Icon(Icons.onetwothree),
            ),
          ],
        ),
        if (widget.state.atSitePageLimit)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Dimmed(
              child: Text(
                'Reached the site page limit ({max} pages)'.trArgs({
                  'max': maxSitePage,
                }),
              ),
            ),
          ),
      ],
    );
  }
}

/// Shows a dialog that returns the page to jump a posts search to.
Future<int?> showPageJumpPrompt({
  required BuildContext context,
  required int currentPage,
}) => showDialog<int>(
  context: context,
  builder: (context) => _PageJumpDialog(currentPage: currentPage),
);

/// Drawer tile that reports and jumps the pages of a posts search.
class DrawerPageJumper extends StatelessWidget {
  const DrawerPageJumper({super.key, required this.state, required this.query});

  final InfiniteQueryStatus<List<Post>, Object> state;
  final InfiniteQuery<List<Object>, Object> query;

  @override
  Widget build(BuildContext context) {
    final data = state.data;
    if (data == null) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: const Icon(Icons.onetwothree),
          title: Text('Jump to page'.tr),
          subtitle: Text(
            'Page {page} · {count} posts'.trArgs({
              'page': state.currentPage,
              'count': data.pages.expand((page) => page).length,
            }),
          ),
          onTap: () async {
            final NavigatorState navigator = Navigator.of(context);
            final ScaffoldMessengerState messenger = ScaffoldMessenger.of(
              context,
            );
            final ScrollController? scrollController =
                PrimaryScrollController.maybeOf(context);
            Scaffold.maybeOf(context)?.closeEndDrawer();
            final int? page = await showPageJumpPrompt(
              context: navigator.context,
              currentPage: state.currentPage,
            );
            if (page == null) return;
            messenger.clearSnackBars();
            messenger.showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 2),
                content: Text('Going to page {page}...'.trArgs({'page': page})),
              ),
            );
            await jumpPostsSearchToPage(
              query: query,
              page: page,
              scrollController: scrollController,
            );
          },
        ),
        if (state.atSitePageLimit)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Dimmed(
              child: Text(
                'Reached the site page limit ({max} pages)'.trArgs({
                  'max': maxSitePage,
                }),
              ),
            ),
          ),
      ],
    );
  }
}

class _PageJumpDialog extends StatefulWidget {
  const _PageJumpDialog({required this.currentPage});

  final int currentPage;

  @override
  State<_PageJumpDialog> createState() => _PageJumpDialogState();
}

class _PageJumpDialogState extends State<_PageJumpDialog> {
  late final TextEditingController controller = TextEditingController(
    text: widget.currentPage > 0 ? widget.currentPage.toString() : '1',
  );
  bool hasError = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    final page = int.tryParse(controller.text);
    if (page == null || page < 1 || page > maxSitePage) {
      setState(() => hasError = true);
      return;
    }
    Navigator.of(context).maybePop(page);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Jump to page'.tr),
      content: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: 'Page number'.tr,
          errorText: hasError
              ? 'Enter a page between 1 and {max}'.trArgs({'max': maxSitePage})
              : null,
        ),
        onChanged: (_) => setState(() => hasError = false),
        onSubmitted: (_) => submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: Text('CANCEL'.tr),
        ),
        TextButton(onPressed: submit, child: Text('OK'.tr)),
      ],
    );
  }
}
