import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Displays a small note indicator badge on post tiles that carry a local note.
class PostNoteBadge extends StatelessWidget {
  const PostNoteBadge({super.key, required this.postId});

  final int postId;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings?>();
    if (settings == null) return const SizedBox.shrink();
    final store = PostNoteStore.forPreferences(settings.preferences);
    return ListenableBuilder(
      listenable: store,
      builder: (context, child) {
        final note = store.noteFor(postId);
        if (note == null || note.isEmpty) return const SizedBox.shrink();
        return Tooltip(
          message: note,
          child: const ColoredBox(
            color: Colors.black45,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 2),
              child: Icon(
                Icons.sticky_note_2,
                color: Colors.tealAccent,
                size: 18,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Shows a dialog to create, edit, or delete the local note for [postId].
Future<void> showPostNoteDialog(BuildContext context, int postId) async {
  final settings = context.read<Settings?>();
  if (settings == null) return;
  final store = PostNoteStore.forPreferences(settings.preferences);
  final messenger = ScaffoldMessenger.maybeOf(context);

  final result = await showDialog<String?>(
    context: context,
    builder: (dialogContext) => _PostNoteDialog(
      initialText: store.noteFor(postId) ?? '',
      hasExisting: store.hasNote(postId),
    ),
  );
  if (result == null) return;
  final bool hadExisting = store.hasNote(postId);
  await store.setNote(postId, result);
  if (result.trim().isEmpty) {
    if (!hadExisting) return;
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text('Note deleted'.tr),
      ),
    );
    return;
  }
  messenger?.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 2),
      content: Text('Note saved'.tr),
    ),
  );
}

class _PostNoteDialog extends StatefulWidget {
  const _PostNoteDialog({required this.initialText, required this.hasExisting});

  final String initialText;
  final bool hasExisting;

  @override
  State<_PostNoteDialog> createState() => _PostNoteDialogState();
}

class _PostNoteDialogState extends State<_PostNoteDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Local note'.tr),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 4,
        minLines: 2,
        decoration: InputDecoration(
          hintText: 'Write a personal note for this post...'.tr,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        if (widget.hasExisting)
          TextButton(
            onPressed: () => Navigator.of(context).pop(''),
            child: Text('Delete'.tr),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('CANCEL'.tr),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text('Save'.tr),
        ),
      ],
    );
  }
}

/// Displays the post's local note card on the post detail page.
class PostNoteDisplay extends StatelessWidget {
  const PostNoteDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings?>();
    if (settings == null) return const SizedBox.shrink();
    final store = PostNoteStore.forPreferences(settings.preferences);
    return ListenableBuilder(
      listenable: store,
      builder: (context, child) {
        final note = store.noteFor(post.id);
        if (note == null || note.isEmpty) return const SizedBox.shrink();
        return Column(
          children: [
            Card(
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: const Icon(Icons.sticky_note_2_outlined),
                title: Text('Local note'.tr),
                subtitle: Text(note),
                trailing: IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => showPostNoteDialog(context, post.id),
                ),
                onTap: () => showPostNoteDialog(context, post.id),
              ),
            ),
            const Divider(),
          ],
        );
      },
    );
  }
}
