import 'package:collection/collection.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class RouterDrawerDestination {
  const RouterDrawerDestination({
    required this.path,
    required this.builder,
    this.unique = false,
    this.tab = false,
  });

  final String path;
  final WidgetBuilder builder;
  final bool unique;
  final bool tab;
}

/// Names of the drawer destination groups, in display order.
const String kDrawerSearchGroup = 'search';
const String kDrawerFollowsGroup = 'follows';
const String kDrawerCollectionsGroup = 'collections';
const String kDrawerSettingsGroup = 'settings';

typedef RouterDrawerSettingCallback = bool Function(BuildContext context);

class NamedRouterDrawerDestination<T extends Widget>
    extends RouterDrawerDestination {
  const NamedRouterDrawerDestination({
    required this.name,
    this.icon,
    this.group,
    this.visible,
    this.enabled,
    required super.path,
    required T Function(BuildContext context) builder,
    super.unique,
    super.tab,
  }) : super(builder: builder);

  final String name;
  final RouterDrawerSettingCallback? visible;
  final RouterDrawerSettingCallback? enabled;
  final Widget? icon;
  final String? group;
}

class RouterDrawerController extends ChangeNotifier {
  RouterDrawerController({required this.destinations, this.drawerHeader}) {
    routes = {for (final e in destinations) e.path: e.builder};
  }

  final List<RouterDrawerDestination> destinations;
  late final Map<String, WidgetBuilder> routes;

  final WidgetBuilder? drawerHeader;

  String? _drawerSelection;

  String? get drawerSelection => _drawerSelection;

  void setDrawerSelection<T extends Widget>({String? routeName}) {
    final targets = destinations.whereType<NamedRouterDrawerDestination<T>>();
    final NamedRouterDrawerDestination? target =
        targets.firstWhereOrNull((e) => e.unique) ?? targets.firstOrNull;
    if (target == null || routeName != target.path) return;
    if (_drawerSelection != target.path) {
      _drawerSelection = target.path;
      WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
    }
  }
}

class NavigationProvider
    extends ChangeNotifierProvider<RouterDrawerController> {
  NavigationProvider({
    super.key,
    required List<RouterDrawerDestination> destinations,
    WidgetBuilder? drawerHeader,
    super.child,
    super.builder,
  }) : super(
         create: (context) => RouterDrawerController(
           destinations: destinations,
           drawerHeader: drawerHeader,
         ),
       );
}

class RouterDrawer extends StatefulWidget {
  const RouterDrawer({super.key});

  /// Display labels of the drawer sections, keyed by the destination
  /// group name.
  static const Map<String, String> groupLabels = {
    kDrawerSearchGroup: 'Browse',
    kDrawerFollowsGroup: 'Follows',
    kDrawerCollectionsGroup: 'Collections',
    kDrawerSettingsGroup: 'Manage',
  };

  @override
  State<RouterDrawer> createState() => _RouterDrawerState();
}

class _RouterDrawerState extends State<RouterDrawer> {
  final ScrollController scrollController = ScrollController();

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  List<NamedRouterDrawerDestination> getDrawerDestinations(
    List<RouterDrawerDestination> destinations,
  ) {
    return destinations
        .whereType<NamedRouterDrawerDestination>()
        .toList()
        .cast<NamedRouterDrawerDestination>();
  }

  @override
  Widget build(BuildContext context) {
    final RouterDrawerController controller = context
        .watch<RouterDrawerController>();
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    List<Widget> children = [];
    if (controller.drawerHeader != null) {
      children.add(controller.drawerHeader!(context));
    }

    List<NamedRouterDrawerDestination> destinations = getDrawerDestinations(
      controller.destinations,
    );

    String? currentGroup;
    bool hasRenderedItem = false;

    for (final destination in destinations) {
      if (!(destination.visible?.call(context) ?? true)) {
        continue;
      }
      if (destination.group != currentGroup) {
        currentGroup = destination.group;
        final label = RouterDrawer.groupLabels[currentGroup];
        if (hasRenderedItem) {
          children.add(
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Divider(height: 1),
            ),
          );
        }
        if (label != null) {
          children.add(_DrawerGroupLabel(title: label.tr));
        }
      }
      hasRenderedItem = true;
      final bool isSelected =
          destination.unique && destination.path == controller.drawerSelection;
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: ListTile(
            enabled: destination.enabled?.call(context) ?? true,
            selected: isSelected,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            horizontalTitleGap: 14,
            title: Text(
              destination.name.tr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: isSelected
                  ? const TextStyle(fontWeight: FontWeight.w600)
                  : null,
            ),
            leading: destination.icon,
            onTap: () {
              final String? currentRoute = ModalRoute.of(
                context,
              )?.settings.name;
              if (currentRoute == destination.path) {
                Scaffold.maybeOf(context)?.closeDrawer();
                return;
              }
              if (destination.tab || destination.unique) {
                Scaffold.maybeOf(context)?.closeDrawer();
                Navigator.of(
                  context,
                ).pushNamedAndRemoveUntil(destination.path, (_) => false);
              } else {
                Scaffold.maybeOf(context)?.closeDrawer();
                Navigator.of(context).pushNamed(destination.path);
              }
            },
          ),
        ),
      );
    }
    children.add(const SizedBox(height: 12));

    return Drawer(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(20)),
      ),
      child: PrimaryScrollController(
        controller: scrollController,
        child: SafeArea(
          child: ListTileTheme(
            data: ListTileThemeData(
              shape: const StadiumBorder(),
              selectedTileColor: colorScheme.secondaryContainer,
              selectedColor: colorScheme.onSecondaryContainer,
              iconColor: dimTextColor(context, 0.8),
            ),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

/// Small dimmed label above a drawer section.
class _DrawerGroupLabel extends StatelessWidget {
  const _DrawerGroupLabel({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 18, top: 12, bottom: 4),
      child: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.labelMedium?.copyWith(color: dimTextColor(context)),
      ),
    );
  }
}

mixin RouterDrawerEntryWidget<T extends StatefulWidget> on State<T> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // isCurrent (not isFirst): pages of non-unique destinations are pushed
    // on top of the stack and must still light up their drawer entry.
    if (ModalRoute.of(context)!.isCurrent) {
      context.watch<RouterDrawerController?>()?.setDrawerSelection<T>(
        routeName: ModalRoute.of(context)?.settings.name,
      );
    }
  }
}

class RouterDrawerEntry<T extends Widget> extends StatefulWidget {
  const RouterDrawerEntry({super.key, required this.child});

  final Widget child;

  @override
  State<RouterDrawerEntry<T>> createState() => _RouterDrawerEntryState<T>();
}

class _RouterDrawerEntryState<T extends Widget>
    extends State<RouterDrawerEntry<T>> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)!.isCurrent) {
      context.watch<RouterDrawerController?>()?.setDrawerSelection<T>(
        routeName: ModalRoute.of(context)?.settings.name,
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class AnyRouteObserver extends RouteObserver<Route<Object?>> {}

class DefaultRouteObserver extends Provider<AnyRouteObserver> {
  DefaultRouteObserver({super.key, super.child})
    : super(create: (context) => AnyRouteObserver());
}

mixin DefaultRouteAware<T extends StatefulWidget> on State<T>
    implements RouteAware {
  AnyRouteObserver? _routeObserver;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeObserver?.unsubscribe(this);
    _routeObserver = context.watch<AnyRouteObserver>();
    _routeObserver!.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void reassemble() {
    super.reassemble();
    _routeObserver?.unsubscribe(this);
    _routeObserver = context.read<AnyRouteObserver>();
    _routeObserver!.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void dispose() {
    _routeObserver?.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPopNext() {}

  @override
  void didPush() {}

  @override
  void didPop() {}

  @override
  void didPushNext() {}
}
