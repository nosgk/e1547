import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/topic/topic.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

/// Centers a FontAwesome glyph inside a fixed 24dp column so every about row's
/// title aligns cleanly.
Widget aboutIcon(FaIconData icon, {bool compact = false}) => SizedBox(
  width: 24,
  child: Center(child: FaIcon(icon, size: compact ? 20 : 22)),
);

const int _changelogPreviewLimit = 600;

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<AppInfoClient?>();
    final bool beta = context.watch<Settings?>()?.showBeta.value ?? false;
    final versions = client?.useNewVersions(beta: beta);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const TransparentAppBar(
        child: DefaultAppBar(leading: CloseButton()),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => PullToRefresh(
          onRefresh: () async {
            await Future.wait([?versions?.invalidate()]);
          },
          child: ListView(
            padding: LimitedWidthLayout.of(context).padding,
            children: [
              const SizedBox(height: 88),
              const DevOptionEnabler(child: AboutLogo()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      if (PlatformCapabilities.isExperimental)
                        const AboutExperimental(),
                      AboutVersion(newVersions: versions),
                      const AboutLinks(),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: AboutCredits(),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class DevOptionEnabler extends StatefulWidget {
  const DevOptionEnabler({super.key, required this.child});

  final Widget child;

  @override
  State<DevOptionEnabler> createState() => _DevOptionEnablerState();
}

class _DevOptionEnablerState extends State<DevOptionEnabler> {
  int taps = 0;
  Timer? reset;

  @override
  void dispose() {
    reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        final messenger = ScaffoldMessenger.of(context);
        reset?.cancel();
        setState(() => taps++);
        if (taps == 7) {
          messenger.clearSnackBars();
          messenger.showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text('You are now a developer!'.tr),
            ),
          );
          context.read<Settings>().showDev.value = true;
          taps = 0;
        }
        reset = Timer(const Duration(seconds: 2), () {
          if (!mounted) return;
          setState(() => taps = 0);
        });
      },
      child: widget.child,
    );
  }
}

class AboutLogo extends StatelessWidget {
  const AboutLogo({super.key});

  @override
  Widget build(BuildContext context) {
    final AppInfo appInfo = AppInfo.instance;
    final ThemeData theme = Theme.of(context);
    final String fullVersion = appInfo.buildNumber.isNotEmpty
        ? '${appInfo.version}+${appInfo.buildNumber}'
        : appInfo.version;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const AppIcon(radius: 60),
          Padding(
            padding: const EdgeInsets.only(top: 20, bottom: 10),
            child: Text(
              appInfo.appName,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Tooltip(
            message: 'Copy version'.tr,
            child: Material(
              color: theme.cardColor,
              shape: StadiumBorder(
                side: BorderSide(
                  color: theme.dividerColor.withValues(alpha: 0.6),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Share.clipboard(context, fullVersion),
                onLongPress: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const DiagnosticsPage(),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(fullVersion, style: theme.textTheme.bodyMedium),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.copy,
                        size: 14,
                        color: dimTextColor(context, 0.65),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AboutExperimental extends StatelessWidget {
  const AboutExperimental({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: SizedBox(
            width: 24,
            child: Center(
              child: FaIcon(
                FontAwesomeIcons.triangleExclamation,
                size: 22,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
          title: Text('Experimental platform'.tr),
          subtitle: Text(
            'This platform is not supported. Expect bugs and missing features.'
                .tr,
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

class AboutVersion extends StatelessWidget {
  const AboutVersion({super.key, required this.newVersions});

  final Query<List<AppVersion>>? newVersions;

  @override
  Widget build(BuildContext context) {
    void openGithub() {
      final AppInfoClient? updater = context.read<AppInfoClient?>();
      if (updater == null) return;
      launch(updater.latestReleaseUrl());
    }

    Widget changesDialog(
      BuildContext dialogContext,
      List<AppVersion> versions,
    ) {
      return AlertDialog(
        title: Text(AppInfo.instance.appName),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'A newer version is available:'.tr,
                  style: TextStyle(color: dimTextColor(dialogContext, 0.6)),
                ),
                for (final release in versions) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '${release.name} (${release.version})',
                      style: Theme.of(dialogContext).textTheme.titleMedium,
                    ),
                  ),
                  ..._releaseNotes(dialogContext, release, openGithub),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: Navigator.of(dialogContext).maybePop,
            child: Text('CANCEL'.tr),
          ),
          TextButton(onPressed: openGithub, child: Text('DOWNLOAD'.tr)),
        ],
      );
    }

    Widget tile(QueryState<List<AppVersion>>? state) {
      final List<AppVersion>? data = state?.data;
      final ThemeData theme = Theme.of(context);
      String message;
      Widget icon;
      VoidCallback? onTap;
      if (data == null && (state?.isLoading ?? true)) {
        message = 'Fetching updates...'.tr;
        icon = aboutIcon(FontAwesomeIcons.clockRotateLeft);
      } else if (data == null) {
        message = 'Failed to check for updates'.tr;
        onTap = newVersions != null
            ? () => unawaited(newVersions!.invalidate())
            : null;
        icon = aboutIcon(FontAwesomeIcons.circleExclamation);
      } else if (data.isEmpty) {
        message = 'You have the newest version'.tr;
        onTap = newVersions != null
            ? () => unawaited(newVersions!.invalidate())
            : null;
        icon = aboutIcon(FontAwesomeIcons.clockRotateLeft);
      } else {
        message = 'A newer version is available: {version}'.trArgs({
          'version': data.first.version,
        });
        onTap = () => showDialog(
          context: context,
          builder: (dialogContext) => changesDialog(dialogContext, data),
        );
        icon = aboutIcon(FontAwesomeIcons.download);
      }

      return Column(
        children: [
          ListTile(
            leading: icon,
            title: Text('Version'.tr),
            subtitle: Text(message),
            trailing: (data?.isNotEmpty ?? false)
                ? Container(
                    height: 10,
                    width: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: theme.colorScheme.error,
                    ),
                  )
                : null,
            onTap: onTap,
          ),
          const Divider(height: 1),
        ],
      );
    }

    final query = newVersions;
    if (query == null) return tile(null);
    return QueryBuilder(query: query, builder: (context, state) => tile(state));
  }

  List<Widget> _releaseNotes(
    BuildContext context,
    AppVersion release,
    VoidCallback openGithub,
  ) {
    final String body = (release.description ?? '').trim();
    if (body.isEmpty) return const [];
    if (body.length <= _changelogPreviewLimit) return [Text(body)];
    return [
      Text('${body.substring(0, _changelogPreviewLimit).trimRight()}…'),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: InkWell(
          onTap: openGithub,
          child: Text(
            'View full release notes'.tr,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      ),
    ];
  }
}

class AboutLinks extends StatelessWidget {
  const AboutLinks({super.key});

  @override
  Widget build(BuildContext context) {
    final AppInfo appInfo = AppInfo.instance;

    Widget linkListTile({
      Widget? leading,
      required Widget title,
      required String link,
      String? extra,
      Widget? subtitle,
    }) {
      return ListTile(
        leading: leading,
        title: title,
        subtitle: subtitle ?? Text(extra ?? link),
        onTap: () => launch(link + (extra ?? '')),
      );
    }

    return Column(
      children: [
        if (appInfo.github != null) ...[
          linkListTile(
            leading: aboutIcon(FontAwesomeIcons.github, compact: true),
            title: const Text('GitHub'),
            link: 'https://github.com/',
            extra: appInfo.github,
          ),
          linkListTile(
            leading: aboutIcon(FontAwesomeIcons.bug, compact: true),
            title: Text('Issues'.tr),
            link: 'https://github.com/',
            extra: '${appInfo.github}/issues',
          ),
        ],
        linkListTile(
          leading: aboutIcon(FontAwesomeIcons.codeFork, compact: true),
          title: Text('Upstream'.tr),
          subtitle: Text('Original project by clynamic (clynamic/e1547)'.tr),
          link: 'https://github.com/',
          extra: 'clynamic/e1547',
        ),
        if (appInfo.discord != null)
          linkListTile(
            leading: aboutIcon(FontAwesomeIcons.discord, compact: true),
            title: const Text('Discord'),
            link: 'https://discord.gg/',
            extra: appInfo.discord,
          ),
        if (appInfo.forumTopicId != null)
          ListTile(
            leading: aboutIcon(FontAwesomeIcons.comments),
            title: const Text('Forum'),
            subtitle: Text(
              'e621 thread #{id}'.trArgs({'id': appInfo.forumTopicId}),
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => TopicLoadingPage(appInfo.forumTopicId!),
              ),
            ),
          ),
        if (appInfo.website != null)
          linkListTile(
            leading: aboutIcon(FontAwesomeIcons.house),
            title: Text('Website'.tr),
            link: 'https://',
            extra: appInfo.website,
          ),
        if (appInfo.email != null)
          linkListTile(
            leading: aboutIcon(FontAwesomeIcons.solidEnvelope, compact: true),
            title: Text('Email'.tr),
            link: 'mailto:',
            extra: appInfo.email,
          ),
      ],
    );
  }
}

class AboutCredits extends StatelessWidget {
  const AboutCredits({super.key});

  @override
  Widget build(BuildContext context) {
    final AppInfo appInfo = AppInfo.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: aboutIcon(FontAwesomeIcons.heart, compact: true),
          title: Text('Acknowledgements'.tr),
          subtitle: Text('Community forks and open-source projects'.tr),
        ),
        const Divider(height: 1),
        ListTile(
          leading: aboutIcon(FontAwesomeIcons.codeBranch, compact: true),
          title: const Text('e1547_plus'),
          subtitle: Text('UI & feature inspirations (GPL-3.0)'.tr),
          onTap: () =>
              launch('https://github.com/purrfecto114-lgtm/e1547_plus'),
        ),
        ListTile(
          leading: aboutIcon(FontAwesomeIcons.book, compact: true),
          title: Text('Chinese tag dictionary'.tr),
          subtitle: const Text('e621 标签汉化&中文搜索 · jcjyids (GPL-3.0-or-later)'),
          onTap: () => launch('https://sleazyfork.org/en/scripts/554343'),
        ),
        const Divider(height: 1),
        ListTile(
          leading: aboutIcon(FontAwesomeIcons.stethoscope, compact: true),
          title: Text('Diagnostics'.tr),
          subtitle: Text('App, device, and preference summary'.tr),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (context) => const DiagnosticsPage()),
          ),
        ),
        ListTile(
          leading: aboutIcon(FontAwesomeIcons.scaleBalanced, compact: true),
          title: Text('Open-source licenses'.tr),
          onTap: () => showLicensePage(
            context: context,
            applicationName: appInfo.appName,
            applicationVersion: appInfo.version,
            applicationIcon: const Padding(
              padding: EdgeInsets.all(8),
              child: AppIcon(radius: 32),
            ),
          ),
        ),
      ],
    );
  }
}

class DrawerUpdateIcon extends StatelessWidget {
  const DrawerUpdateIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final bool beta = context.watch<Settings?>()?.showBeta.value ?? false;
    final query = context.watch<AppInfoClient?>()?.useNewVersions(beta: beta);
    if (query == null) return const Icon(Icons.info);
    return QueryBuilder(
      query: query,
      builder: (context, state) {
        if (state.data?.isNotEmpty ?? false) {
          return Stack(
            children: [
              const Icon(Icons.update),
              Positioned(
                bottom: 0,
                left: 0,
                child: Container(
                  height: 10,
                  width: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            ],
          );
        } else {
          return const Icon(Icons.info);
        }
      },
    );
  }
}
