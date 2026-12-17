import 'dart:async';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// Opens the sectioned filter prompt for the current [PostParamsController].
Future<void> showPostsFilterPrompt({required BuildContext context}) {
  final controller = context.read<PostParamsController>();
  return showPrompt<void>(
    context,
    pinnedHeader: true,
    parentBuilder: (context, child) =>
        ChangeNotifierProvider<PostParamsController>.value(
          value: controller,
          child: child,
        ),
    header: (context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: Text('Filters'.tr, style: Theme.of(context).textTheme.titleLarge),
    ),
    body: const PostsFilterPanel(),
  );
}

/// Toolbar button that opens [showPostsFilterPrompt], highlighting when any
/// structured filter tag is active.
class PostsPageFilterButton extends StatelessWidget {
  const PostsPageFilterButton({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    final map = TagMap(controller.value.tags);
    final bool active = PostParams.tagsFilter.filters
        .whereType<FilterTag>()
        .any((filter) => map.containsKey(filter.tag));

    return IconButton(
      tooltip: 'Filters'.tr,
      icon: Icon(
        Icons.filter_list,
        color: active ? Theme.of(context).colorScheme.primary : null,
      ),
      onPressed: () => showPostsFilterPrompt(context: context),
    );
  }
}

/// Sectioned editor for structured post search filters with debounced live
/// apply, active counts per section, query preview, and reset.
class PostsFilterPanel extends StatefulWidget {
  const PostsFilterPanel({super.key});

  @override
  State<PostsFilterPanel> createState() => _PostsFilterPanelState();
}

class _PostsFilterPanelState extends State<PostsFilterPanel> {
  static const Duration _debounceDuration = Duration(milliseconds: 250);

  static const List<_PostsFilterSection> _sections = [
    _PostsFilterSection(title: 'Sort', tags: {'order', 'score', 'favcount'}),
    _PostsFilterSection(
      title: 'Content',
      tags: {'rating', 'inpool', 'ischild', 'isparent'},
    ),
    _PostsFilterSection(title: 'Time & status', tags: {'date', 'status'}),
  ];

  Timer? _debounce;
  VoidCallback? _pendingApply;
  late TagMap _draft;
  late String? _applied;

  @override
  void initState() {
    super.initState();
    final controller = context.read<PostParamsController>();
    _draft = TagMap(controller.value.tags);
    _applied = controller.value.tags;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pendingApply?.call();
    super.dispose();
  }

  void _update(PostParamsController controller, TagMap map) {
    setState(() => _draft = map);
    _debounce?.cancel();
    _pendingApply = () => _applyDraft(controller);
    _debounce = Timer(_debounceDuration, () {
      _pendingApply = null;
      _applyDraft(controller);
    });
  }

  void _applyDraft(PostParamsController controller) {
    final String tags = _draft.toString();
    _applied = tags.isEmpty ? null : tags;
    controller.update(
      (params) => params.copyWith(tags: tags.isEmpty ? null : tags),
    );
  }

  void _reset(PostParamsController controller) {
    _debounce?.cancel();
    _pendingApply = null;
    final TagMap map = TagMap.from(_draft);
    for (final section in _sections) {
      for (final tag in section.tags) {
        map.remove(tag);
      }
    }
    setState(() => _draft = map);
    _applyDraft(controller);
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    if (controller.value.tags != _applied) {
      final String draftTags = _draft.toString();
      final bool hasPending =
          (draftTags.isEmpty ? null : draftTags) != _applied;
      if (!hasPending) {
        _applied = controller.value.tags;
        _draft = TagMap(_applied);
      }
    }
    final TagMap map = _draft;
    final String query = map.toString();
    final List<FilterConfig> filters = PostParams.tagsFilter.filters;
    final bool active = _sections.any((s) => s.activeCount(map) > 0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, section) in _sections.indexed) ...[
                if (index > 0) const SizedBox(height: 20),
                _PostsFilterSectionHeader(
                  title: section.title.tr,
                  count: section.activeCount(map),
                ),
                const SizedBox(height: 12),
                FilterList(
                  tags: map,
                  onChanged: (value) => _update(controller, TagMap.from(value)),
                  filters: filters.where(section.owns).toList(),
                ),
              ],
            ],
          ),
        ),
        const Divider(indent: 4, endIndent: 4, height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Query:'.tr,
                style: TextStyle(color: dimTextColor(context, 0.7)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  key: const Key('PostsFilterPanel/Query'),
                  query.isEmpty ? '—' : query,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const Key('PostsFilterPanel/Reset'),
              onPressed: active ? () => _reset(controller) : null,
              icon: const Icon(Icons.restart_alt, size: 18),
              label: Text('Reset filters'.tr),
            ),
          ),
        ),
      ],
    );
  }
}

class _PostsFilterSection {
  const _PostsFilterSection({required this.title, required this.tags});

  final String title;
  final Set<String> tags;

  bool owns(FilterConfig config) => switch (config) {
    FilterTag() => tags.contains(config.tag),
    _ => false,
  };

  int activeCount(TagMap map) => tags.where(map.containsKey).length;
}

class _PostsFilterSectionHeader extends StatelessWidget {
  const _PostsFilterSectionHeader({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: count > 0
                ? theme.colorScheme.primary
                : dimTextColor(context, 0.7),
          ),
        ),
        if (count > 0) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: theme.colorScheme.primary.withValues(alpha: 0.18),
            ),
            child: Text(
              '$count',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
