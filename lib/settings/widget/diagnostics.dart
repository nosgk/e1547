import 'dart:io';

import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Displays non-sensitive app, runtime, display, and preference diagnostics
/// for bug reports, with a quick copy button in the top-right AppBar.
class DiagnosticsPage extends StatelessWidget {
  const DiagnosticsPage({super.key});

  String _buildMode() {
    if (kReleaseMode) return 'release';
    if (kProfileMode) return 'profile';
    return 'debug';
  }

  List<({String section, List<({String label, String value})> entries})>
  _collect(BuildContext context) {
    final AppInfo info = AppInfo.instance;
    final Settings? settings = context.read<Settings?>();
    final MediaQueryData media = MediaQuery.of(context);
    final Size size = media.size;

    final List<({String label, String value})> appEntries = [
      (label: 'App name'.tr, value: info.appName),
      (label: 'Version'.tr, value: '${info.version}+${info.buildNumber}'),
      (label: 'Package name'.tr, value: info.packageName),
      (label: 'Build mode'.tr, value: _buildMode()),
      (label: 'Install source'.tr, value: info.source.name),
      (label: 'Developer'.tr, value: info.developer),
      (label: 'User-Agent', value: info.userAgent),
    ];

    final List<({String label, String value})> systemEntries = [
      (label: 'OS'.tr, value: Platform.operatingSystem),
      (label: 'OS version'.tr, value: Platform.operatingSystemVersion),
      (label: 'Locale'.tr, value: Platform.localeName),
      (label: 'Processors'.tr, value: '${Platform.numberOfProcessors}'),
      (label: 'Dart version'.tr, value: Platform.version.split(' ').first),
    ];

    final List<({String label, String value})> displayEntries = [
      (
        label: 'Screen size'.tr,
        value: '${size.width.round()}×${size.height.round()}',
      ),
      (
        label: 'Pixel ratio'.tr,
        value: media.devicePixelRatio.toStringAsFixed(2),
      ),
      (
        label: 'Text scale'.tr,
        value: media.textScaler.scale(1).toStringAsFixed(2),
      ),
      (label: 'Platform brightness'.tr, value: media.platformBrightness.name),
    ];

    final List<({String label, String value})> prefEntries = settings == null
        ? const []
        : [
            (label: 'theme', value: settings.theme.value.name),
            (
              label: 'language',
              value: switch (settings.language.value) {
                null => 'system',
                true => 'zh-CN',
                false => 'en',
              },
            ),
            (label: 'tileSize', value: '${settings.tileSize.value}'),
            (label: 'gridColumns', value: '${settings.gridColumns.value}'),
            (
              label: 'videoResolution',
              value: settings.videoResolution.value.name,
            ),
            (
              label: 'recommendationMode',
              value: settings.recommendationMode.value,
            ),
            (
              label: 'recommendationFilterSeen',
              value: '${settings.recommendationFilterSeen.value}',
            ),
            (label: 'eyeCare', value: '${settings.eyeCare.value}'),
            (
              label: 'eyeCareIntervalMinutes',
              value:
                  '${Settings.clampEyeCareInterval(settings.eyeCareIntervalMinutes.value)}',
            ),
            (label: 'layoutMirror', value: '${settings.layoutMirror.value}'),
            (
              label: 'translateEnabled',
              value: '${settings.translateEnabled.value}',
            ),
            (
              label: 'translateProvider',
              value: settings.translateProvider.value.name,
            ),
          ];

    return [
      (section: 'Application'.tr, entries: appEntries),
      (section: 'System'.tr, entries: systemEntries),
      (section: 'Display'.tr, entries: displayEntries),
      if (prefEntries.isNotEmpty)
        (section: 'Preferences'.tr, entries: prefEntries),
    ];
  }

  /// Formats diagnostics into a copy-friendly plain-text report.
  static String formatReport(
    List<({String section, List<({String label, String value})> entries})>
    sections,
  ) {
    final buffer = StringBuffer();
    for (final group in sections) {
      buffer.writeln('[${group.section}]');
      for (final entry in group.entries) {
        buffer.writeln('${entry.label}: ${entry.value}');
      }
      buffer.writeln();
    }
    return buffer.toString().trimRight();
  }

  @override
  Widget build(BuildContext context) {
    final sections = _collect(context);
    final String report = formatReport(sections);

    return Scaffold(
      appBar: DefaultAppBar(
        title: Text('Diagnostics'.tr),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy_all_outlined),
            tooltip: 'Copy all'.tr,
            onPressed: () => Share.clipboard(context, report),
          ),
        ],
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ListView(
          padding: defaultActionListPadding.add(
            LimitedWidthLayout.of(context).padding,
          ),
          children: [
            for (final group in sections) ...[
              SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: group.section,
              ),
              for (final entry in group.entries)
                ListTile(
                  dense: true,
                  title: Text(entry.label),
                  subtitle: SelectableText(entry.value),
                  trailing: const Icon(Icons.copy, size: 16),
                  onTap: () => Share.clipboard(
                    context,
                    '${entry.label}: ${entry.value}',
                  ),
                ),
              const Divider(),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Text(
                'No account credentials, tokens, or browsing history are included.'
                    .tr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
