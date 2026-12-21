import 'dart:async';

import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';

// TODO: This was built with narrow assumptions that we now pay for.
// The autocomplete should be more configurable, with better defaults.
// Cutout should be applied externally, etc.
class AutocompleteTextField<T> extends StatelessWidget {
  const AutocompleteTextField({
    super.key,
    required this.onSelected,
    required this.suggestionsCallback,
    required this.itemBuilder,
    this.submit,
    this.controller,
    this.direction,
    this.readOnly = false,
    this.autofocus = true,
    this.private = false,
    this.labelText,
    this.decoration,
    this.textInputAction,
    this.focusNode,
    this.inputFormatters,
    this.style,
    this.maxLines = 1,
    this.cutoutForFab = true,
  });

  final SubmitString? submit;
  final TextEditingController? controller;
  final VerticalDirection? direction;
  final bool readOnly;
  final String? labelText;
  final InputDecoration? decoration;
  final TextInputAction? textInputAction;
  final FocusNode? focusNode;
  final List<TextInputFormatter>? inputFormatters;
  final TextStyle? style;
  final int? maxLines;
  final ValueSetter<T> onSelected;
  final Widget Function(BuildContext context, T value) itemBuilder;
  final FutureOr<List<T>?> Function(String search) suggestionsCallback;
  final bool autofocus;
  final bool private;
  final bool cutoutForFab;

  @override
  Widget build(BuildContext context) {
    bool hasFab = Scaffold.maybeOf(context)?.hasFloatingActionButton ?? false;
    return TypeAheadField<T>(
      controller: controller,
      focusNode: focusNode,
      direction: direction,
      debounceDuration: const Duration(milliseconds: 220),
      constraints: const BoxConstraints(maxHeight: 280),
      hideOnEmpty: true,
      hideOnSelect: false,
      builder: (context, controller, focusNode) => TextField(
        controller: controller,
        autofocus: autofocus,
        focusNode: focusNode,
        inputFormatters: inputFormatters,
        style: style,
        decoration:
            decoration?.copyWith(labelText: labelText) ??
            InputDecoration(labelText: labelText),
        onSubmitted: submit,
        textInputAction: textInputAction ?? TextInputAction.search,
        readOnly: readOnly,
        enableIMEPersonalizedLearning: !private,
        keyboardType: private && PrivateTextFields.strictOf(context)
            ? TextInputType.visiblePassword
            : null,
        maxLines: maxLines,
      ),
      decorationBuilder: (context, child) {
        final ThemeData theme = Theme.of(context);
        Widget result = Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          elevation: 4,
          color: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.5)),
          ),
          child: child,
        );

        if (cutoutForFab && hasFab) {
          return ClipPath.shape(
            shape: AutocompleteCutout(
              right: Handedness.of(context) != Handedness.left,
            ),
            child: result,
          );
        }
        return result;
      },
      loadingBuilder: (context) => const ListTile(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [HexagonalLoadingIndicator(size: 24)],
        ),
      ),
      errorBuilder: (context, error) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconMessage(
            icon: const Icon(Icons.error),
            title: Text('Failed to load suggestions'.tr),
          ),
        ],
      ),
      onSelected: onSelected,
      itemBuilder: itemBuilder,
      suggestionsCallback: suggestionsCallback,
    );
  }
}

/// A [ShapeBorder] that cuts out a half circle at the top right corner.
///
/// This is used to make space for a [FloatingActionButton].
/// This is a crude implementation and does not respect different [FloatingActionButton] positions or sizes.
class AutocompleteCutout extends ShapeBorder {
  const AutocompleteCutout({this.right = true});

  final bool right;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    double edgeDistance = 16;
    double padding = 2;
    double offset = 4;
    double width = 56;
    double radius = width / 2 + padding;

    final rectPath = Path()..addRect(rect);
    final double centerX = right
        ? rect.right - radius - edgeDistance + padding
        : rect.left + radius + edgeDistance - padding;
    final notchPath = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(centerX, rect.bottom + offset),
          radius: radius,
        ),
      );

    return Path.combine(PathOperation.difference, rectPath, notchPath);
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}
