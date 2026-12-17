import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class ContextDrawer extends StatelessWidget {
  const ContextDrawer({super.key, this.title, required this.children});

  final Widget? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Drawer(
      // Unifies the interactive rows with the navigation drawer: rounded
      // press feedback, one highlight color, one motion.
      child: ListTileTheme(
        data: ListTileThemeData(
          style: ListTileStyle.list,
          shape: const StadiumBorder(),
          selectedTileColor: colorScheme.secondaryContainer,
          selectedColor: colorScheme.onSecondaryContainer,
        ),
        child: SafeArea(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
            ).copyWith(bottom: defaultActionListPadding.bottom),
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 18,
                  ),
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.titleLarge!,
                    child: title!,
                  ),
                ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class ContextDrawerButton extends StatelessWidget {
  const ContextDrawerButton({super.key, this.icon, this.tooltip, this.count});

  static String get defaultTooltip => 'Filter'.tr;

  final IconData? icon;
  final String? tooltip;

  /// Optional count of noteworthy items inside the drawer (e.g. blacklisted
  /// posts on the current page). When above zero, the icon highlights and
  /// displays a small dot badge.
  final int? count;

  @override
  Widget build(BuildContext context) {
    if (!Scaffold.of(context).hasEndDrawer) return const SizedBox();
    final bool active = (count ?? 0) > 0;
    return IconButton(
      tooltip: tooltip ?? defaultTooltip,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(
            icon ?? Icons.tune,
            color: active ? Theme.of(context).colorScheme.primary : null,
          ),
          if (active)
            Positioned(
              top: -1,
              right: -1,
              child: Container(
                key: const Key('ContextDrawerButton/Badge'),
                height: 9,
                width: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Theme.of(context).colorScheme.error,
                  border: Border.fromBorderSide(
                    BorderSide(
                      color: Theme.of(context).scaffoldBackgroundColor,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      onPressed: () => Scaffold.of(context).openEndDrawer(),
    );
  }
}
