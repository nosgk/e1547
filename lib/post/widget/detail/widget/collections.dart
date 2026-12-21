import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

Future<String?> _promptCollectionName(
  BuildContext context, {
  required String title,
  String initialValue = '',
}) async {
  final result = await showDialog<String?>(
    context: context,
    builder: (dialogContext) =>
        _CollectionNameDialog(title: title, initialValue: initialValue),
  );
  if (result == null || result.isEmpty) return null;
  return result;
}

class _CollectionNameDialog extends StatefulWidget {
  const _CollectionNameDialog({
    required this.title,
    required this.initialValue,
  });

  final String title;
  final String initialValue;

  @override
  State<_CollectionNameDialog> createState() => _CollectionNameDialogState();
}

class _CollectionNameDialogState extends State<_CollectionNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: 'Collection name'.tr,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('CANCEL'.tr),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text('OK'.tr),
        ),
      ],
    );
  }
}

/// Dialog allowing the user to assign [postIds] to one or more local collections.
Future<void> showPostCollectionsDialog(
  BuildContext context,
  List<int> postIds,
) async {
  if (postIds.isEmpty) return;
  final settings = context.read<Settings?>();
  if (settings == null) return;
  final store = PostCollectionStore.forPreferences(settings.preferences);
  final messenger = ScaffoldMessenger.maybeOf(context);
  var changed = false;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => ListenableBuilder(
      listenable: store,
      builder: (context, child) {
        final collections = store.all;
        return AlertDialog(
          title: Text('Add to collection'.tr),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final col in collections)
                    CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(col.name),
                      subtitle: Text(
                        '{count} posts'.trArgs({'count': col.postIds.length}),
                      ),
                      value: postIds.every(col.postIds.contains),
                      onChanged: (checked) async {
                        if (checked == true) {
                          await store.addPosts(col.id, postIds);
                        } else {
                          for (final id in postIds) {
                            await store.removePost(col.id, id);
                          }
                        }
                        changed = true;
                      },
                    ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.add),
                    title: Text('New collection'.tr),
                    onTap: () async {
                      final name = await _promptCollectionName(
                        context,
                        title: 'New collection'.tr,
                      );
                      if (name == null) return;
                      final created = await store.createCollection(name);
                      await store.addPosts(created.id, postIds);
                      changed = true;
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text('OK'.tr),
            ),
          ],
        );
      },
    ),
  );
  if (!changed) return;
  messenger?.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 2),
      content: Text('Collections updated'.tr),
    ),
  );
}

/// Lists and manages all local post collections.
class PostCollectionsPage extends StatelessWidget {
  const PostCollectionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final store = PostCollectionStore.forPreferences(settings.preferences);
    return Scaffold(
      appBar: DefaultAppBar(title: Text('Local collections'.tr)),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New collection'.tr,
        onPressed: () async {
          final name = await _promptCollectionName(
            context,
            title: 'New collection'.tr,
          );
          if (name == null) return;
          await store.createCollection(name);
        },
        child: const Icon(Icons.create_new_folder_outlined),
      ),
      body: LimitedWidthLayout(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, child) {
            final collections = store.all;
            if (collections.isEmpty) {
              return IconMessage(
                icon: const Icon(Icons.collections_bookmark_outlined),
                title: Text('No local collections yet'.tr),
              );
            }
            return ListView.separated(
              padding: defaultActionListPadding,
              itemCount: collections.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final col = collections[index];
                return ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(col.name),
                  subtitle: Text(
                    '{count} posts'.trArgs({'count': col.postIds.length}),
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) async {
                      if (action == 'rename') {
                        final name = await _promptCollectionName(
                          context,
                          title: 'Rename collection'.tr,
                          initialValue: col.name,
                        );
                        if (name != null) {
                          await store.renameCollection(col.id, name);
                        }
                      } else if (action == 'delete') {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: Text('Delete collection'.tr),
                            content: Text(
                              'Delete collection "{name}"?'.trArgs({
                                'name': col.name,
                              }),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(false),
                                child: Text('CANCEL'.tr),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(true),
                                child: Text('Delete'.tr),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          await store.deleteCollection(col.id);
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(value: 'rename', child: Text('Rename'.tr)),
                      PopupMenuItem(value: 'delete', child: Text('Delete'.tr)),
                    ],
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          PostCollectionDetailPage(collectionId: col.id),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Displays the posts saved in a specific local [PostCollection].
class PostCollectionDetailPage extends StatelessWidget {
  const PostCollectionDetailPage({super.key, required this.collectionId});

  final String collectionId;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final store = PostCollectionStore.forPreferences(settings.preferences);
    return ListenableBuilder(
      listenable: store,
      builder: (context, child) {
        final col = store.byId(collectionId);
        if (col == null) {
          return Scaffold(
            appBar: DefaultAppBar(title: Text('Local collections'.tr)),
            body: IconMessage(
              icon: const Icon(Icons.folder_off_outlined),
              title: Text('This collection is empty'.tr),
            ),
          );
        }
        return Scaffold(
          appBar: DefaultAppBar(
            title: Text(col.name),
            actions: [
              if (col.postIds.isNotEmpty)
                IconButton(
                  tooltip: 'Browse as gallery'.tr,
                  icon: const Icon(Icons.grid_view),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => PostsPage(
                        params: PostParams(
                          tags: 'id:${col.postIds.take(100).join(',')}',
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          body: LimitedWidthLayout(
            child: col.postIds.isEmpty
                ? IconMessage(
                    icon: const Icon(Icons.collections_bookmark_outlined),
                    title: Text('This collection is empty'.tr),
                  )
                : ListView.separated(
                    padding: defaultActionListPadding,
                    itemCount: col.postIds.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final postId = col.postIds[index];
                      final note = PostNoteStore.forPreferences(
                        settings.preferences,
                      ).noteFor(postId);
                      return ListTile(
                        leading: const Icon(Icons.image_outlined),
                        title: Text('#$postId'),
                        subtitle: note != null && note.isNotEmpty
                            ? Text(
                                note,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: IconButton(
                          tooltip: 'Remove from collection'.tr,
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => store.removePost(col.id, postId),
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => PostLoadingPage(postId),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        );
      },
    );
  }
}
