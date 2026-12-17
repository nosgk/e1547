import 'dart:async';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

class TagSearchFilterTag extends BuilderFilterTag {
  TagSearchFilterTag({required super.tag, super.name})
    : super(builder: (context, state) => TagSearchFilter(state: state));
}

class TagSearchFilter extends StatelessWidget {
  const TagSearchFilter({super.key, required this.state});

  final FilterTagState state;

  static const List<({String label, String key, String value})> _quickFilters =
      [
        (label: 'rating:s', key: 'rating', value: 's'),
        (label: 'order:score', key: 'order', value: 'score'),
        (label: 'order:favcount', key: 'order', value: 'favcount'),
        (label: 'type:webm', key: 'type', value: 'webm'),
        (label: 'type:gif', key: 'type', value: 'gif'),
      ];

  void _togglePrefix(TextEditingController controller, String prefix) {
    final String text = controller.text;
    final List<String> parts = text.split(' ');
    final int offset = controller.selection.isValid
        ? controller.selection.extentOffset.clamp(0, text.length)
        : text.length;
    int index = 0;
    int seen = 0;
    for (int i = 0; i < parts.length; i++) {
      seen += parts[i].length;
      if (seen >= offset) {
        index = i;
        break;
      }
      seen += 1;
      index = i;
    }
    final String current = parts[index];
    if (current.startsWith(prefix)) {
      parts[index] = current.substring(prefix.length);
    } else if (current.startsWith('-') || current.startsWith('~')) {
      parts[index] = '$prefix${current.substring(1)}';
    } else {
      parts[index] = '$prefix$current';
    }
    final String next = parts.join(' ');
    int caret = 0;
    for (int i = 0; i <= index; i++) {
      caret += parts[i].length;
      if (i < index) caret += 1;
    }
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  void _removeTag(TextEditingController controller, String key) {
    final TagMap map = TagMap(controller.text)..remove(key);
    final String encoded = map.toString();
    final String next = encoded.isEmpty ? '' : '$encoded ';
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _toggleMetatag(
    TextEditingController controller,
    String key,
    String value,
  ) {
    final TagMap map = TagMap(controller.text);
    if (map[key] == value) {
      map.remove(key);
    } else {
      map[key] = value;
    }
    final String encoded = map.toString();
    final String next = encoded.isEmpty ? '' : '$encoded ';
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final FilterTagThemeData theme = FilterTagTheme.of(context);
    return SubTextValue(
      value: state.value,
      onChanged: (value) => state.onChanged(TagMap(value).toString()),
      shouldUpdate: (oldValue, newValue) =>
          TagMap(oldValue).toString() != newValue,
      builder: (context, controller) {
        if (!theme.primary) {
          return TagInput(
            textInputAction: TextInputAction.search,
            direction: VerticalDirection.up,
            labelText: state.filter.name,
            decoration: theme.decoration,
            focusNode: theme.focusNode,
            autofocus: false,
            controller: controller,
            submit: (value) => state.onSubmit?.call(value),
          );
        }
        return ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final bool hasText = value.text.trim().isNotEmpty;
            final TagMap activeMap = TagMap(value.text);
            final List<MapEntry<String, String>> entries = activeMap.entries
                .toList();
            final ThemeData materialTheme = Theme.of(context);
            final InputDecoration decoration = theme.decoration.copyWith(
              hintText: 'Search tags, Chinese, or paste link...'.tr,
              suffixIcon: mergeSuffixIcons(
                theme.decoration,
                hasText
                    ? IconButton(
                        tooltip: 'Clear'.tr,
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          controller.clear();
                          theme.focusNode?.requestFocus();
                        },
                      )
                    : null,
              ),
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TagInput(
                  textInputAction: TextInputAction.search,
                  direction: VerticalDirection.up,
                  labelText: state.filter.name,
                  decoration: decoration,
                  focusNode: theme.focusNode,
                  autofocus: true,
                  controller: controller,
                  submit: (submitted) => state.onSubmit?.call(submitted),
                ),
                if (entries.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 32,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final String raw = entry.value.isEmpty
                            ? entry.key
                            : '${entry.key}:${entry.value}';
                        final String? zh =
                            I18n.instance.enabled && entry.value.isEmpty
                            ? TagDictionary.instance.lookup(entry.key)
                            : null;
                        return InputChip(
                          label: Text(
                            zh != null ? '$raw · $zh' : raw,
                            style: materialTheme.textTheme.labelMedium,
                          ),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onDeleted: () => _removeTag(controller, entry.key),
                          onPressed: () => _removeTag(controller, entry.key),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                SizedBox(
                  height: 32,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _QuickChip(
                        label: '- ${'Exclude'.tr}',
                        onTap: () => _togglePrefix(controller, '-'),
                      ),
                      const SizedBox(width: 6),
                      _QuickChip(
                        label: '~ ${'Or'.tr}',
                        onTap: () => _togglePrefix(controller, '~'),
                      ),
                      for (final item in _quickFilters) ...[
                        const SizedBox(width: 6),
                        _QuickChip(
                          label: item.label,
                          selected: activeMap[item.key] == item.value,
                          onTap: () =>
                              _toggleMetatag(controller, item.key, item.value),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ActionChip(
      label: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: selected ? theme.colorScheme.primary : null,
        ),
      ),
      side: selected
          ? BorderSide(color: theme.colorScheme.primary)
          : BorderSide(color: theme.dividerColor.withValues(alpha: 0.5)),
      backgroundColor: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.14)
          : null,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onPressed: onTap,
    );
  }
}

class EditTagPrompt extends StatelessWidget {
  const EditTagPrompt({
    super.key,
    this.tag,
    required this.onSubmit,
    this.actionController,
    this.title,
  });

  final String? tag;
  final FutureOr<void> Function(String value) onSubmit;
  final ActionController? actionController;
  final String? title;

  @override
  Widget build(BuildContext context) {
    bool isDesktop = Theme.of(context).isDesktop;
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: isDesktop ? 600 : 0),
      child: Material(
        child: PromptFilterList(
          tags: {'tags': tag}.toQuery(),
          onSubmit: (value) => onSubmit(value['tags']!),
          submitIcon: isDesktop ? const Icon(Icons.add) : null,
          filters: [
            PrimaryFilterConfig(
              filter: TagSearchFilterTag(tag: 'tags', name: title ?? 'Tags'),
            ),
          ],
          controller: actionController,
        ),
      ),
    );
  }
}

class AddTagFab extends StatelessWidget {
  const AddTagFab({
    super.key,
    this.tag,
    required this.onSubmit,
    this.title,
    this.controller,
  });

  final String? tag;
  final ValueSetter<String> onSubmit;
  final String? title;
  final PromptActionController? controller;

  @override
  Widget build(BuildContext context) {
    PromptActionController controller =
        this.controller ?? PromptActions.of(context);

    return PromptFab(
      controller: controller,
      builder: (context) => EditTagPrompt(
        tag: tag,
        onSubmit: onSubmit,
        actionController: controller,
        title: title,
      ),
      icon: const Icon(Icons.add),
    );
  }
}
