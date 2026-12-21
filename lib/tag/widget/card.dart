import 'dart:async';

import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/translate/translate.dart';
import 'package:flutter/material.dart';

class TagCard extends StatelessWidget {
  const TagCard({super.key, required this.tag, this.category, this.icon});

  final String tag;
  final String? category;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return ColoredCard(
      color:
          (category != null
              ? TagCategory.byName(
                  category!,
                )?.colorFor(Theme.of(context).brightness)
              : null) ??
          Colors.grey,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => PostsPage(params: PostParams(tags: tag)),
        ),
      ),
      onLongPress: () => showTagSearchPrompt(context: context, tag: tag),
      onSecondaryTap: () => showTagSearchPrompt(context: context, tag: tag),
      icon: icon,
      child: TranslatedTagText(tag: tag, category: category),
    );
  }
}

class TagCounterCard extends StatelessWidget {
  const TagCounterCard({
    super.key,
    required this.tag,
    required this.count,
    this.category,
  });

  final String tag;
  final int count;
  final String? category;

  @override
  Widget build(BuildContext context) {
    return ColoredCard(
      onTap: () => showTagSearchPrompt(context: context, tag: tag),
      onLongPress: () => showTagSearchPrompt(context: context, tag: tag),
      onSecondaryTap: () => showTagSearchPrompt(context: context, tag: tag),
      color: (category != null
          ? TagCategory.byName(
              category!,
            )?.colorFor(Theme.of(context).brightness)
          : null),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 2,
            height: 18,
            color: Theme.of(context).dividerColor,
          ),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text(count.toString()),
            ),
          ),
        ],
      ),
      child: TranslatedTagText(tag: tag, category: category),
    );
  }
}

class DenyListTagCard extends StatelessWidget {
  const DenyListTagCard(this.tag, {super.key});

  final String tag;

  Color? getTagColor(String tag) {
    String prefix = tag[0];
    switch (prefix) {
      case '-':
        return Colors.green[300];
      case '~':
        return Colors.orange[300];
      case '#':
        return Colors.blue[300];
      default:
        return Colors.red[300];
    }
  }

  @override
  Widget build(BuildContext context) {
    return ColoredCard(
      color: getTagColor(tag),
      onTap: () => showTagSearchPrompt(context: context, tag: tag),
      onLongPress: () => showTagSearchPrompt(context: context, tag: tag),
      onSecondaryTap: () => showTagSearchPrompt(context: context, tag: tag),
      child: Text(tagToTitle(tag), overflow: TextOverflow.ellipsis),
    );
  }
}

/// Tag name text with its translation, when tag translation is active:
/// the surrounding [TagTranslationScope] toggle is authoritative where one
/// exists (gallery and post detail page toolbars — it fully controls this
/// page, on and off), otherwise the global tag auto-translate setting
/// applies. Each tag is translated with a single request. While loading a
/// micro spinner shows next to the name (repeat requests are dropped);
/// failures show the error message below the name and tapping it retries;
/// success shows the translation below the original text.
class TranslatedTagText extends StatelessWidget {
  const TranslatedTagText({super.key, required this.tag, this.category});

  final String tag;
  final String? category;

  @override
  Widget build(BuildContext context) {
    final settings = trySettingsOf(context);
    if (settings == null) return _plain(context);
    final scope = TagTranslationScope.maybeOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        settings.translateEnabled,
        settings.translateTagsAuto,
        settings.translateDisplayModes,
        settings.translateTargetLanguage,
        settings.tagDictionaryEnabled,
        TagDictionary.instance,
        if (scope != null) scope,
      ]),
      builder: (context, _) {
        if (isSkeleton(context)) return _plain(context);
        final bool wantsOffline =
            settings.tagDictionaryEnabled.value &&
            (I18n.instance.enabled ||
                (settings.translateEnabled.value &&
                    (scope?.value ?? settings.translateTagsAuto.value) &&
                    settings.translateTargetLanguage.value.startsWith('zh')));
        if (wantsOffline) {
          if (!TagDictionary.instance.loaded) {
            unawaited(TagDictionary.instance.ensureLoaded());
          } else {
            final String? offline = TagDictionary.instance.lookup(tag);
            if (offline != null) {
              return _translated(context, settings, offline);
            }
          }
        }
        // The scope toggle, when present, overrides the global setting so
        // switching it off always hides (and stops) the page's tag
        // translations. Skeleton placeholder pages carry random ghost tags;
        // translating them would fire requests for noise.
        // Skip online machine translation for artist handles (proper names),
        // while still allowing curated offline dictionary entries above.
        if (category != null &&
            TagCategory.byName(category!) == TagCategory.artist) {
          return _plain(context);
        }
        final active =
            settings.translateEnabled.value &&
            (scope?.value ?? settings.translateTagsAuto.value);
        if (!active) return _plain(context);
        return TranslatableHost(
          text: tagToName(tag),
          auto: true,
          singleRequest: true,
          builder: (context, entry) => AnimatedBuilder(
            animation: entry,
            builder: (context, _) => _content(context, entry),
          ),
        );
      },
    );
  }

  Widget _plain(BuildContext context) =>
      Text(tagToTitle(tag), maxLines: 1, overflow: TextOverflow.ellipsis);

  Widget _translated(
    BuildContext context,
    Settings settings,
    String translation,
  ) {
    if (translationDisplayModeOf(settings, TranslationCategory.tag) ==
        TranslationDisplayMode.translationOnly) {
      return Text(translation, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _plain(context),
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Text(
            translation,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: dimTextColor(context)),
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context, TranslationEntry entry) {
    final plain = _plain(context);
    if (entry.status == TranslationStatus.loading) {
      // A static ellipsis instead of a spinner: bulk tag translation can
      // have dozens of entries loading at once, and that many ticking
      // animations stutter the whole grid.
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: plain),
          const SizedBox(width: 4),
          Text(
            '…',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: dimTextColor(context)),
          ),
        ],
      );
    }
    if (entry.status == TranslationStatus.error) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          plain,
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => translateEntry(context, entry),
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 11,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      localizedTranslationError(entry.error ?? ''),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final translation = entry.translation;
    final settings = trySettingsOf(context);
    if (entry.status != TranslationStatus.success ||
        translation == null ||
        !entry.expanded ||
        settings == null) {
      return plain;
    }
    return _translated(context, settings, translation);
  }
}
