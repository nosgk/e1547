import 'package:e1547/client/client.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

const List<String> _aiBlockTags = ['ai_generated', 'ai_assisted'];

class DenyListPage extends StatefulWidget {
  const DenyListPage({super.key});

  @override
  State<DenyListPage> createState() => _DenyListPageState();
}

class _DenyListPageState extends State<DenyListPage> {
  final TextEditingController _filterController = TextEditingController();
  String _filterQuery = '';

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  Future<void> _pushDenylist(
    BuildContext context,
    Client client,
    Traits traits,
    List<String> next,
  ) async {
    try {
      await client.accounts.push(traits: traits.copyWith(denylist: next));
    } on ClientException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('Failed to update blacklist!'.tr),
        ),
      );
    }
  }

  Future<void> _blockAiContent(
    BuildContext context,
    Client client,
    Traits traits,
  ) async {
    final List<String> current = traits.denylist.toList();
    final Set<String> lower = current
        .map((e) => e.trim().toLowerCase())
        .toSet();
    final List<String> missing = [
      for (final tag in _aiBlockTags)
        if (!lower.contains(tag)) tag,
    ];
    final messenger = ScaffoldMessenger.of(context);
    if (missing.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('AI content is already blocked'.tr),
        ),
      );
      return;
    }
    await _pushDenylist(context, client, traits, [...current, ...missing]);
    if (!context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text('Added AI content tags to blacklist'.tr),
      ),
    );
  }

  Future<void> _deleteEntry(
    BuildContext context,
    Client client,
    Traits traits,
    String entry,
  ) async {
    final List<String> next = List.of(traits.denylist)..remove(entry);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await client.accounts.push(traits: traits.copyWith(denylist: next));
    } on ClientException {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('Failed to update blacklist!'.tr),
        ),
      );
      return;
    }
    if (!context.mounted) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Removed "{tag}" from blacklist'.trArgs({'tag': entry})),
        action: SnackBarAction(
          label: 'Undo'.tr,
          onPressed: () {
            final current = client.traits.value;
            if (!current.denylist.contains(entry)) {
              client.accounts.push(
                traits: current.copyWith(
                  denylist: [...current.denylist, entry],
                ),
              );
            }
          },
        ),
      ),
    );
  }

  Future<void> _editTriggerTags(BuildContext context, Settings settings) async {
    final controller = TextEditingController(
      text: settings.artistTagBlockTriggers.value.join('\n'),
    );
    final result = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Trigger tags'.tr),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            hintText: 'One tag per line (e.g. ai_generated)'.tr,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('CANCEL'.tr),
          ),
          FilledButton(
            onPressed: () {
              final tags = controller.text
                  .split(RegExp(r'[\s,]+'))
                  .map((e) => e.trim().toLowerCase())
                  .where((e) => e.isNotEmpty)
                  .toSet()
                  .toList();
              Navigator.of(dialogContext).pop(tags);
            },
            child: Text('Save'.tr),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null) {
      settings.artistTagBlockTriggers.value = result;
    }
  }

  Future<void> _manageBlockedArtists(
    BuildContext context,
    Settings settings,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => ValueListenableBuilder<List<String>>(
        valueListenable: settings.artistTagBlockedArtists,
        builder: (context, artists, _) => AlertDialog(
          title: Text('Blocked artists'.tr),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: artists.isEmpty
                ? Text('No artists blocked yet'.tr)
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final artist in artists)
                          ListTile(
                            dense: true,
                            title: Text(artist),
                            trailing: IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                settings.artistTagBlockedArtists.value = artists
                                    .where((a) => a != artist)
                                    .toList();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          actions: [
            if (artists.isNotEmpty)
              TextButton(
                onPressed: () => settings.artistTagBlockedArtists.value = [],
                child: Text('Clear all'.tr),
              ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text('OK'.tr),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Settings? settings = context.watch<Settings?>();

    Widget buildEditTextField(
      BuildContext context, {
      required String title,
      required SubmitString submit,
      String? value,
    }) => Material(
      child: ControlledTextWrapper(
        textController: TextEditingController(text: value),
        submit: submit,
        builder: (context, controller, submit) => TagInput(
          controller: controller,
          decoration: const InputDecoration(suffix: PromptTextFieldSuffix()),
          textInputAction: TextInputAction.done,
          direction: VerticalDirection.up,
          labelText: title,
          submit: submit,
          readOnly: PromptActions.of(context).isLoading,
        ),
      ),
    );

    return PromptActions(
      child: LimitedWidthLayout(
        child: Consumer<Client>(
          builder: (context, client, child) => ValueListenableBuilder(
            valueListenable: client.traits,
            builder: (context, traits, child) {
              final List<String> denylist = traits.denylist.toList();
              final String query = _filterQuery.trim().toLowerCase();
              final List<String> filtered = query.isEmpty
                  ? denylist
                  : denylist
                        .where((e) => e.toLowerCase().contains(query))
                        .toList();
              return AdaptiveScaffold(
                appBar: DefaultAppBar(
                  title: Text('Blacklist'.tr),
                  actions: [
                    IconButton(
                      tooltip: 'Block AI content'.tr,
                      icon: const Icon(Icons.smart_toy_outlined),
                      onPressed: () => _blockAiContent(context, client, traits),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const DenyListEditor(),
                        ),
                      ),
                    ),
                  ],
                ),
                floatingActionButton: PromptFab(
                  builder: (context) => buildEditTextField(
                    context,
                    title: 'Add tag'.tr,
                    submit: (value) async {
                      value = value.trim();
                      if (value.isEmpty) return;
                      try {
                        await client.accounts.push(
                          traits: traits.copyWith(
                            denylist: List.of(denylist)..add(value),
                          ),
                        );
                      } on ClientException {
                        throw const ActionControllerException(
                          message: 'Failed to update blacklist!',
                        );
                      }
                    },
                  ),
                  icon: const Icon(Icons.add),
                ),
                body: PullToRefresh(
                  onRefresh: () async {
                    await client.accounts.pull();
                  },
                  child: ListView(
                    primary: true,
                    padding: defaultActionListPadding.add(
                      LimitedWidthLayout.of(context).padding,
                    ),
                    children: [
                      if (settings != null) ...[
                        ValueListenableBuilder<bool>(
                          valueListenable: settings.denylistEnabled,
                          builder: (context, enabled, _) => SwitchListTile(
                            secondary: Icon(
                              enabled ? Icons.block : Icons.visibility,
                            ),
                            title: Text('Enable blacklist'.tr),
                            subtitle: Text(
                              enabled
                                  ? 'Hiding posts matching blacklist entries'.tr
                                  : 'Blacklist paused (rules are kept)'.tr,
                            ),
                            value: enabled,
                            onChanged: (v) =>
                                settings.denylistEnabled.value = v,
                          ),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: settings.artistTagBlockEnabled,
                          builder: (context, autoBlock, _) => Column(
                            children: [
                              SwitchListTile(
                                secondary: const Icon(
                                  Icons.person_off_outlined,
                                ),
                                title: Text('Auto-block artists by tag'.tr),
                                subtitle: Text(
                                  'Block artists whose posts carry trigger tags'
                                      .tr,
                                ),
                                value: autoBlock,
                                onChanged: (v) =>
                                    settings.artistTagBlockEnabled.value = v,
                              ),
                              if (autoBlock) ...[
                                ValueListenableBuilder<List<String>>(
                                  valueListenable:
                                      settings.artistTagBlockTriggers,
                                  builder: (context, triggers, _) => ListTile(
                                    leading: const Icon(Icons.label_outline),
                                    title: Text('Trigger tags'.tr),
                                    subtitle: Text(
                                      triggers.isEmpty
                                          ? 'None'.tr
                                          : triggers.join(', '),
                                    ),
                                    onTap: () =>
                                        _editTriggerTags(context, settings),
                                  ),
                                ),
                                ValueListenableBuilder<List<String>>(
                                  valueListenable:
                                      settings.artistTagBlockedArtists,
                                  builder: (context, artists, _) => ListTile(
                                    leading: const Icon(Icons.brush_outlined),
                                    title: Text('Blocked artists'.tr),
                                    subtitle: Text(
                                      '{count} artists'.trArgs({
                                        'count': artists.length,
                                      }),
                                    ),
                                    onTap: () => _manageBlockedArtists(
                                      context,
                                      settings,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const Divider(),
                      ],
                      if (denylist.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: TextField(
                            controller: _filterController,
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search),
                              hintText: 'Filter blacklist...'.tr,
                              isDense: true,
                              border: const OutlineInputBorder(),
                              suffixIcon: _filterQuery.isEmpty
                                  ? null
                                  : IconButton(
                                      icon: const Icon(Icons.clear),
                                      onPressed: () {
                                        _filterController.clear();
                                        setState(() => _filterQuery = '');
                                      },
                                    ),
                            ),
                            onChanged: (value) =>
                                setState(() => _filterQuery = value),
                          ),
                        ),
                      if (denylist.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: IconMessage(
                            icon: const Icon(Icons.check),
                            title: Text('Your blacklist is empty'.tr),
                          ),
                        )
                      else if (filtered.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: IconMessage(
                            icon: const Icon(Icons.search_off),
                            title: Text('No matching blacklist entries'.tr),
                          ),
                        )
                      else
                        for (final String tag in filtered)
                          DenylistTile(
                            tag: tag,
                            onEdit: () {
                              PromptActions.of(context).show(
                                context,
                                buildEditTextField(
                                  context,
                                  value: tag,
                                  title: 'Edit tag'.tr,
                                  submit: (value) async {
                                    value = value.trim();
                                    try {
                                      if (value.isEmpty) {
                                        await client.accounts.push(
                                          traits: traits.copyWith(
                                            denylist: List.of(denylist)
                                              ..remove(tag),
                                          ),
                                        );
                                      } else {
                                        await client.accounts.push(
                                          traits: traits.copyWith(
                                            denylist: List.of(denylist)
                                              ..[denylist.indexOf(tag)] = value,
                                          ),
                                        );
                                      }
                                    } on ClientException {
                                      throw const ActionControllerException(
                                        message: 'Failed to update blacklist!',
                                      );
                                    }
                                  },
                                ),
                              );
                            },
                            onDelete: () =>
                                _deleteEntry(context, client, traits, tag),
                          ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
