import 'dart:async';

import 'package:collection/collection.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/translate/translate.dart';
import 'package:e1547/wiki/wiki.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

Future<void> showTagSearchPrompt({
  required BuildContext context,
  required String tag,
}) {
  final controller = context.read<PostParamsController?>();
  return showPrompt<void>(
    context,
    pinnedHeader: true,
    dialogWidth: 800,
    // A prompt opens in its own route, so the page's controller is out of
    // scope.
    parentBuilder: (context, child) => controller == null
        ? child
        : ChangeNotifierProvider<PostParamsController>.value(
            value: controller,
            child: child,
          ),
    header: (context) {
      final canSearch =
          context.read<PostParamsController?>()?.canSearch ?? false;
      return PromptHeader(
        title: InkWell(
          onTap: () {
            Navigator.of(context).maybePop();
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => PostsPage(params: PostParams(tags: tag)),
              ),
            );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tagToName(tag),
                style: Theme.of(context).textTheme.titleLarge,
                softWrap: true,
              ),
              _TagDictionaryLabel(tag: tag),
              TagPostCountLine(tag: tag),
            ],
          ),
        ),
        actions: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canSearch) TagSearchActions(tag: tag),
              AddTagPresetAction(tag: tag),
              TagListActions(tag: tag),
            ],
          ),
        ),
      );
    },
    body: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          // Keeps the dialog from jumping as each tag resolves.
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: TagSearchInfo(tag: tag),
          ),
        ),
      ],
    ),
  );
}

class TagSearchInfo extends StatelessWidget {
  const TagSearchInfo({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    List<String> tags = TagMap(tag).toString().split(' ');

    if (tags.length > 1) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: tags.map((e) => TagSearchInfoChild(tag: e)).toList(),
      );
    }
    return SearchTagDisplay(tag: tag);
  }
}

class TagSearchInfoChild extends StatelessWidget {
  const TagSearchInfoChild({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final canSearch = context.read<PostParamsController?>()?.canSearch ?? false;
    Widget actions(String tag, bool alignRight) {
      return SingleChildScrollView(
        reverse: alignRight,
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisAlignment: alignRight
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canSearch) TagSearchActions(tag: tag),
            AddTagPresetAction(tag: tag),
            TagListActions(tag: tag),
          ],
        ),
      );
    }

    final bool onDesktop = Theme.of(context).isDesktop;
    return ExpandableNotifier(
      child: ExpandableTheme(
        data: ExpandableThemeData(
          headerAlignment: ExpandablePanelHeaderAlignment.center,
          iconColor: Theme.of(context).iconTheme.color,
          iconPlacement: onDesktop ? ExpandablePanelIconPlacement.left : null,
        ),
        child: ExpandablePanel(
          header: Builder(
            builder: (context) {
              bool expanded = ExpandableController.of(context)!.expanded;
              return Row(
                children: [
                  Expanded(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: expanded
                          ? Theme.of(context).textTheme.titleLarge!
                          : Theme.of(context).textTheme.titleMedium!,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(tagToName(tag)),
                      ),
                    ),
                  ),
                  if (expanded && onDesktop) actions(tag, onDesktop),
                ],
              );
            },
          ),
          collapsed: const SizedBox.shrink(),
          expanded: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!onDesktop) actions(tag, onDesktop),
              const SizedBox(height: 8),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: SearchTagDisplay(tag: tag),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SearchTagDisplay extends StatefulWidget {
  const SearchTagDisplay({super.key, required this.tag});

  final String tag;

  @override
  State<SearchTagDisplay> createState() => _SearchTagDisplayState();
}

class _SearchTagDisplayState extends State<SearchTagDisplay> {
  late Future<Wiki?> wiki = retrieveWiki();

  Future<Wiki?> retrieveWiki() async {
    final client = context.read<Client>();
    List<Wiki> results = await client.wikis.page(
      query: {'search[title]': tagToRaw(widget.tag)},
    );
    return results.firstWhereOrNull((e) => e.title == tagToRaw(widget.tag));
  }

  @override
  void initState() {
    super.initState();
    // TODO: history connector?
    final client = context.read<Client>();
    wiki.then((value) {
      if (value != null) {
        client.histories.add(WikiHistoryRequest.item(wiki: value));
      } else {
        client.histories.add(
          WikiHistoryRequest.search(
            query: {'search[title]': tagToRaw(widget.tag)},
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TagDictionaryCard(tag: widget.tag),
        FutureBuilder<Wiki?>(
          future: wiki,
          builder: (context, snapshot) => CrossFade.builder(
            style: FadeAnimationStyle.stacked,
            showChild: snapshot.connectionState == ConnectionState.done,
            builder: (context) {
              if (snapshot.hasData) {
                return TranslatableHost(
                  text: snapshot.data!.body,
                  builder: (context, translation) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DText(snapshot.data!.body),
                      TranslationDisplay(entry: translation),
                      TranslationButton(entry: translation),
                    ],
                  ),
                );
              } else if (snapshot.hasError) {
                return IconMessage(
                  title: Text('unable to retrieve wiki entry'.tr),
                  icon: const Icon(Icons.warning_amber_outlined),
                  direction: Axis.horizontal,
                );
              } else {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'no wiki entry'.tr,
                        style: TextStyle(
                          color: dimTextColor(context, 0.5),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                );
              }
            },
            secondChild: Skeletonizer(child: DText(const WikiGhost().body)),
          ),
        ),
      ],
    );
  }
}

bool _tagDictActive(BuildContext context) {
  final settings = trySettingsOf(context);
  if (settings == null || !settings.tagDictionaryEnabled.value) return false;
  return I18n.instance.enabled ||
      (settings.translateEnabled.value &&
          settings.translateTargetLanguage.value.startsWith('zh'));
}

class _TagDictionaryLabel extends StatelessWidget {
  const _TagDictionaryLabel({required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final settings = trySettingsOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        TagDictionary.instance,
        if (settings != null) settings.tagDictionaryEnabled,
        if (settings != null) settings.translateTargetLanguage,
      ]),
      builder: (context, _) {
        if (!I18n.instance.enabled ||
            settings == null ||
            !settings.tagDictionaryEnabled.value) {
          return const SizedBox.shrink();
        }
        if (!TagDictionary.instance.loaded) {
          unawaited(TagDictionary.instance.ensureLoaded());
          return const SizedBox.shrink();
        }
        final String? label = TagDictionary.instance.lookup(tag);
        if (label == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        );
      },
    );
  }
}

class _TagDictionaryCard extends StatelessWidget {
  const _TagDictionaryCard({required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final settings = trySettingsOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        TagDictionary.instance,
        if (settings != null) settings.tagDictionaryEnabled,
        if (settings != null) settings.translateTargetLanguage,
      ]),
      builder: (context, _) {
        if (!_tagDictActive(context)) return const SizedBox.shrink();
        if (!TagDictionary.instance.loaded) {
          unawaited(TagDictionary.instance.ensureLoaded());
          return const SizedBox.shrink();
        }
        final String? text =
            TagDictionary.instance.description(tag) ??
            TagDictionary.instance.lookup(tag);
        if (text == null) return const SizedBox.shrink();
        final ThemeData theme = Theme.of(context);
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 8),
                child: Icon(
                  Icons.menu_book_outlined,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
              ),
              Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
            ],
          ),
        );
      },
    );
  }
}

/// The exact global post count of a tag, as reported by the API. Renders
/// nothing while loading or when the tag cannot be resolved.
class TagPostCountLine extends StatefulWidget {
  const TagPostCountLine({super.key, required this.tag});

  final String tag;

  @override
  State<TagPostCountLine> createState() => _TagPostCountLineState();
}

class _TagPostCountLineState extends State<TagPostCountLine> {
  Future<Tag?>? _tag;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tag ??= _fetch();
  }

  Future<Tag?> _fetch() async {
    final client = context.read<Client>();
    final raw = tagToRaw(widget.tag).toLowerCase();
    final results = await client.tags.page(
      query: {'search[name_matches]': raw},
      limit: 1,
    );
    return results.where((e) => e.name.toLowerCase() == raw).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Tag?>(
      future: _tag,
      builder: (context, snapshot) {
        final tag = snapshot.data;
        if (tag == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            '{count} results'.trArgs({
              'count': NumberFormat.decimalPattern().format(tag.count),
            }),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: dimTextColor(context)),
          ),
        );
      },
    );
  }
}

/// Saves this tag as a quick-search preset. The remark is the cached
/// translation when one exists, otherwise the readable tag name. Saving
/// the same tags again replaces the previous preset.
class AddTagPresetAction extends StatelessWidget {
  const AddTagPresetAction({super.key, required this.tag});

  final String tag;

  String _remark(BuildContext context) {
    final readable = tagToName(tag);
    final settings = trySettingsOf(context);
    if (settings == null) return readable;
    final cached = TranslationCache.instance.get(
      [
        settings.translateProvider.value.name,
        if (settings.translateProvider.value == TranslationProvider.openai)
          settings.translateModel.value
        else
          '',
        settings.translateTargetLanguage.value,
        readable,
      ].join('|'),
    );
    final remark = cached?.trim();
    if (remark != null && remark.isNotEmpty) return remark;
    if (settings.tagDictionaryEnabled.value) {
      final String? offline = TagDictionary.instance.lookup(tag);
      if (offline != null && offline.isNotEmpty) return offline;
    }
    return readable;
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.playlist_add),
      tooltip: 'Add to search presets'.tr,
      onPressed: () =>
          saveSearchPreset(context, name: _remark(context), tags: tag),
    );
  }
}
