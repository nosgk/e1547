import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Shows an amber dot on [child] whenever any follow has unseen posts.
///
/// The color is distinct from the red dot used for available app updates so
/// both signals stay legible side by side in the drawer.
class FollowUnseenDot extends StatelessWidget {
  const FollowUnseenDot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Client? client = context.watch<Client?>();
    if (client == null) return child;
    return QueryBuilder(
      query: client.follows.useAll(),
      builder: (context, state) {
        final int unseen =
            state.data?.fold<int>(0, (a, b) => a + (b.unseen ?? 0)) ?? 0;
        return _DotBadge(
          visible: unseen > 0,
          color: Colors.amber,
          badgeKey: const Key('FollowUnseenDot/Badge'),
          child: child,
        );
      },
    );
  }
}

/// Menu icon wearing a combined news dot: red when an update is available
/// (even if there are no unseen follows), amber when follows have unseen posts.
class DrawerButtonNewsIcon extends StatelessWidget {
  const DrawerButtonNewsIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final bool beta = context.watch<Settings?>()?.showBeta.value ?? false;
    final Query<List<AppVersion>>? query = context
        .watch<AppInfoClient?>()
        ?.useNewVersions(beta: beta);
    if (query == null) {
      return const FollowUnseenDot(child: Icon(Icons.menu));
    }
    return QueryBuilder(
      query: query,
      builder: (context, state) {
        final bool hasUpdate = state.data?.isNotEmpty ?? false;
        if (hasUpdate) {
          return _DotBadge(
            visible: true,
            color: Theme.of(context).colorScheme.error,
            badgeKey: const Key('DrawerButtonNewsIcon/UpdateBadge'),
            child: const Icon(Icons.menu),
          );
        }
        return const FollowUnseenDot(child: Icon(Icons.menu));
      },
    );
  }
}

/// Drawer menu button for root tab pages, displaying the combined news dot.
class FollowUnseenDrawerButton extends StatelessWidget {
  const FollowUnseenDrawerButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (!(Scaffold.maybeOf(context)?.hasDrawer ?? false)) {
      return const SizedBox.shrink();
    }
    return IconButton(
      tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
      icon: const DrawerButtonNewsIcon(),
      onPressed: () => Scaffold.of(context).openDrawer(),
    );
  }
}

class _DotBadge extends StatelessWidget {
  const _DotBadge({
    required this.visible,
    required this.color,
    required this.child,
    this.badgeKey,
  });

  final bool visible;
  final Color color;
  final Widget child;
  final Key? badgeKey;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (visible)
          Positioned(
            top: -1,
            right: -1,
            child: Container(
              key: badgeKey,
              height: 9,
              width: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.fromBorderSide(
                  BorderSide(color: Theme.of(context).scaffoldBackgroundColor),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
