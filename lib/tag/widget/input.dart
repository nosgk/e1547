import 'package:collection/collection.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:intl/intl.dart';

class TagInput extends StatelessWidget {
  const TagInput({
    super.key,
    required this.controller,
    this.submit,
    this.multiInput = true,
    this.category,
    this.direction,
    this.readOnly = false,
    this.autofocus,
    this.labelText,
    this.decoration,
    this.textInputAction,
    this.focusNode,
    this.maxLines = 1,
    this.cutoutForFab,
  });

  final SubmitString? submit;
  final TextEditingController? controller;
  final bool multiInput;
  final int? category;
  final VerticalDirection? direction;
  final bool readOnly;
  final bool? autofocus;
  final String? labelText;
  final InputDecoration? decoration;
  final TextInputAction? textInputAction;
  final FocusNode? focusNode;
  final int? maxLines;
  final bool? cutoutForFab;

  int findTag(List<String> tags, int offset) {
    List<String> before = [];
    for (final (index, tag) in tags.indexed) {
      before.add(tag);
      if (before.join(' ').length >= offset) {
        return index;
      }
    }
    return tags.length - 1;
  }

  @override
  Widget build(BuildContext context) {
    return SubDefault<TextEditingController>(
      value: controller,
      create: TextEditingController.new,
      builder: (context, controller) => SubValue(
        create: () {
          if (controller.text.isNotEmpty) {
            controller.text = controller.text.trimRight();
            controller.text += ' ';
          }
          return controller;
        },
        keys: [controller],
        builder: (context, controller) => AutocompleteTextField<TagSuggestion>(
          controller: controller,
          submit: submit,
          direction: direction,
          readOnly: readOnly,
          autofocus: autofocus ?? true,
          labelText: labelText,
          decoration: decoration,
          inputFormatters: [
            LowercaseTextInputFormatter(),
            if (!multiInput) FilteringTextInputFormatter.deny(' '),
          ],
          private: PrivateTextFields.of(context),
          textInputAction: textInputAction,
          focusNode: focusNode,
          maxLines: maxLines,
          cutoutForFab: cutoutForFab ?? true,
          onSelected: (suggestion) {
            final List<String> tags = controller.text.split(' ');
            if (tags.isEmpty) return;
            final int offset = controller.selection.isValid
                ? controller.selection.extentOffset.clamp(
                    0,
                    controller.text.length,
                  )
                : controller.text.length;
            final int selection = findTag(tags, offset);
            if (selection < 0 || selection >= tags.length) return;
            tags[selection] = suggestion.name;
            final bool isLast = selection == tags.length - 1;
            final String joined = tags.join(' ');
            final String next = suggestion.complete && isLast
                ? '$joined '
                : joined;
            int caret = 0;
            for (int i = 0; i <= selection; i++) {
              caret += tags[i].length;
              if (i < selection) caret += 1;
            }
            if (suggestion.complete &&
                caret < next.length &&
                next[caret] == ' ') {
              caret += 1;
            }
            controller.value = TextEditingValue(
              text: next,
              selection: TextSelection.collapsed(offset: caret),
            );
          },
          itemBuilder: (context, value) {
            final ThemeData theme = Theme.of(context);
            final Color? accent = TagCategory.values
                .firstWhereOrNull((e) => e.id == value.category)
                ?.colorFor(theme.brightness);
            return ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Container(
                      color: accent ?? theme.colorScheme.primary,
                      width: 4,
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              value.name,
                              style: const TextStyle(fontSize: 15),
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (value.label case final String label)
                              Text(
                                label,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: dimTextColor(context, 0.72),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (value.count case final int count)
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: Text(
                          NumberFormat.compact().format(count),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: dimTextColor(context, 0.7),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
          suggestionsCallback: (pattern) async {
            final client = context.read<Client>();
            final List<String> tags = controller.text.split(' ');
            final int offset = controller.selection.isValid
                ? controller.selection.extentOffset.clamp(
                    0,
                    controller.text.length,
                  )
                : controller.text.length;
            final int selection = findTag(tags, offset);
            final String tag = tags[selection];
            if (tag.isEmpty) return [];
            return suggestTerm(client, tag, category: category);
          },
        ),
      ),
    );
  }
}
