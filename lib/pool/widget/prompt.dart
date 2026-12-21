import 'package:e1547/client/client.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/translate/translate.dart';
import 'package:flutter/material.dart';

Future<void> showPoolPrompt({
  required BuildContext context,
  required Pool pool,
}) => showPrompt<void>(
  context,
  dialogWidth: 800,
  pinnedHeader: true,
  header: (context) => PromptHeader(
    title: TranslatableHost(
      text: tagToName(pool.name),
      builder: (context, translation) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            tagToName(pool.name),
            style: Theme.of(context).textTheme.titleLarge,
            softWrap: true,
          ),
          TranslationDisplay(entry: translation, compact: true),
          TranslationButton(entry: translation, compact: true),
        ],
      ),
    ),
    actions: PoolActions(pool: pool),
  ),
  body: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: pool.description.isNotEmpty
            ? TranslatableHost(
                text: pool.description,
                builder: (context, translation) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TranslationOriginal(
                      category: TranslationCategory.pool,
                      entry: translation,
                      original: DText(pool.description),
                    ),
                    TranslationDisplay(
                      entry: translation,
                      category: TranslationCategory.pool,
                    ),
                    TranslationButton(
                      entry: translation,
                      category: TranslationCategory.pool,
                    ),
                  ],
                ),
              )
            : Text(
                'no description'.tr,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
      ),
      const Divider(),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: PoolInfo(pool: pool),
      ),
    ],
  ),
);

class PoolActions extends StatelessWidget {
  const PoolActions({super.key, required this.pool});

  final Pool pool;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final String poolEntry = 'pool:${pool.id}';
    return SingleChildScrollView(
      primary: false,
      scrollDirection: Axis.horizontal,
      child: ValueListenableBuilder(
        valueListenable: client.traits,
        builder: (context, traits, _) {
          final bool blocked = traits.denylist.any(
            (e) => e.trim().toLowerCase() == poolEntry,
          );
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ActionButton(
                icon: const Icon(Icons.share),
                label: Text('share'.tr),
                onTap: () async =>
                    Share.text(context, client.withHost(pool.link)),
              ),
              ActionButton(
                icon: Icon(blocked ? Icons.visibility : Icons.block),
                label: Text(blocked ? 'Unblock pool'.tr : 'Block pool'.tr),
                onTap: () async {
                  final next = blocked
                      ? traits.denylist
                            .where((e) => e.trim().toLowerCase() != poolEntry)
                            .toList()
                      : [...traits.denylist, poolEntry];
                  try {
                    await client.accounts.push(
                      traits: traits.copyWith(denylist: next),
                    );
                  } on ClientException {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 2),
                        content: Text('Failed to update blacklist!'.tr),
                      ),
                    );
                  }
                },
              ),
              TagListActions(tag: poolEntry),
            ],
          );
        },
      ),
    );
  }
}
