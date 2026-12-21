import 'dart:async';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/app/widget/initialize.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/translate/translate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

const List<double> _videoSpeedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

String _formatSpeed(double speed) {
  final String text = speed == speed.truncateToDouble()
      ? speed.toStringAsFixed(0)
      : speed.toString();
  return '${text}x';
}

String _recommendationModeLabel(String mode) => switch (mode) {
  'focused' => 'Focused'.tr,
  'explore' => 'Explore'.tr,
  _ => 'Balanced'.tr,
};

Future<void> _showRecommendationModeDialog(
  BuildContext context,
  Settings settings,
) async {
  final String current = settings.recommendationMode.value;
  final String? selected = await showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text('Recommendation mode'.tr),
      children: [
        RadioGroup<String>(
          groupValue: current,
          onChanged: (v) => Navigator.of(dialogContext).pop(v),
          child: Column(
            children: [
              RadioListTile<String>(
                value: 'focused',
                title: Text('Focused'.tr),
                subtitle: Text(
                  'Stay close to your top followed and favorite tags'.tr,
                ),
              ),
              RadioListTile<String>(
                value: 'balanced',
                title: Text('Balanced'.tr),
                subtitle: Text(
                  'Mix familiar tags with curated discovery posts'.tr,
                ),
              ),
              RadioListTile<String>(
                value: 'explore',
                title: Text('Explore'.tr),
                subtitle: Text(
                  'Surface more unfamiliar artists and trending posts'.tr,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  if (selected != null) {
    settings.recommendationMode.value = selected;
  }
}

Future<void> _showEyeCareIntervalDialog(
  BuildContext context,
  Settings settings,
) async {
  final int initial = Settings.clampEyeCareInterval(
    settings.eyeCareIntervalMinutes.value,
  );
  final int? selected = await showDialog<int>(
    context: context,
    builder: (dialogContext) => _EyeCareIntervalDialog(initialMinutes: initial),
  );
  if (selected != null) {
    settings.eyeCareIntervalMinutes.value = Settings.clampEyeCareInterval(
      selected,
    );
  }
}

Future<void> _showVideoSpeedDialog(
  BuildContext context,
  Settings settings,
) async {
  final double current = settings.videoPlaybackSpeed.value;
  final double? selected = await showDialog<double>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text('Default video speed'.tr),
      children: [
        for (final speed in _videoSpeedOptions)
          ListTile(
            title: Text(_formatSpeed(speed)),
            trailing: (speed - current).abs() < 0.01
                ? const Icon(Icons.check)
                : null,
            onTap: () => Navigator.of(dialogContext).pop(speed),
          ),
      ],
    ),
  );
  if (selected != null) {
    settings.videoPlaybackSpeed.value = selected;
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return RouterDrawerEntry<SettingsPage>(
      child: Consumer<Settings>(
        builder: (context, settings, child) => Scaffold(
          appBar: DefaultAppBar(
            title: Text('Settings'.tr),
            actions: [
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: 'Search settings'.tr,
                onPressed: () => showSearch<void>(
                  context: context,
                  delegate: _SettingsSearchDelegate(
                    settings: settings,
                    hintText: 'Search settings...'.tr,
                  ),
                ),
              ),
            ],
          ),
          body: LimitedWidthLayout.builder(
            builder: (context) => ListView(
              primary: true,
              padding: defaultActionListPadding.add(
                LimitedWidthLayout.of(context).padding,
              ),
              children: [
                SectionHeader(
                  indent: SectionHeader.listTileIndent,
                  title: 'Account'.tr,
                ),
                Consumer<IdentityClient>(
                  builder: (context, client, child) => IdentityTile(
                    identity: client.identity,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const IdentitiesPage(),
                      ),
                    ),
                    trailing: const Icon(Icons.swap_horiz),
                  ),
                ),
                const Divider(),
                SectionHeader(
                  indent: SectionHeader.listTileIndent,
                  title: 'User'.tr,
                ),
                Consumer<Client>(
                  builder: (context, client, child) => ValueListenableBuilder(
                    valueListenable: client.traits,
                    builder: (context, traits, child) => ListTile(
                      title: Text('Blacklist'.tr),
                      leading: const Icon(Icons.block),
                      subtitle: traits.denylist.isNotEmpty
                          ? Text(
                              '{count} tags blocked'.trArgs({
                                'count': traits.denylist
                                    .join(' ')
                                    .split(' ')
                                    .trim()
                                    .where((e) => e[0] != '-')
                                    .length,
                              }),
                            )
                          : null,
                      onTap: () => Navigator.pushNamed(context, '/blacklist'),
                    ),
                  ),
                ),
                Consumer<Client>(
                  builder: (context, client, child) => SubStream<int>(
                    create: () => client.follows.count().streamed,
                    keys: [client],
                    builder: (context, snapshot) => ListTile(
                      title: Text('Follows'.tr),
                      subtitle: snapshot.data != null && snapshot.data != 0
                          ? Text(
                              '{count} searches followed'.trArgs({
                                'count': snapshot.data.toString(),
                              }),
                            )
                          : null,
                      leading: const Icon(Icons.person_add),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const FollowEditor(),
                        ),
                      ),
                    ),
                  ),
                ),
                Consumer<Client>(
                  builder: (context, client, child) => SubStream<int>(
                    create: () => client.histories.count().streamed,
                    keys: [client],
                    builder: (context, countSnapshot) {
                      int? count = countSnapshot.data;
                      return ValueListenableBuilder(
                        valueListenable: client.traits,
                        builder: (context, traits, child) {
                          bool enabled = traits.writeHistory ?? true;
                          return DividerListTile(
                            title: Text('History'.tr),
                            subtitle: enabled && count != null
                                ? Text(
                                    '{count} pages visited'.trArgs({
                                      'count': count.toString(),
                                    }),
                                  )
                                : null,
                            leading: const Icon(Icons.history),
                            onTap: () =>
                                Navigator.pushNamed(context, '/history'),
                            onTapSeparated: () => client.traits.value = client
                                .traits
                                .value
                                .copyWith(writeHistory: !enabled),
                            separated: Switch(
                              value: enabled,
                              onChanged: (value) => client.traits.value = client
                                  .traits
                                  .value
                                  .copyWith(writeHistory: value),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.personalizedRecommendations,
                  builder: (context, value, child) => Column(
                    children: [
                      SwitchListTile(
                        title: Text('Personalized recommendations'.tr),
                        subtitle: Text(
                          'Recommend posts locally based on follows and history'
                              .tr,
                        ),
                        secondary: const Icon(Icons.auto_awesome),
                        value: value,
                        onChanged: (value) =>
                            settings.personalizedRecommendations.value = value,
                      ),
                      if (value) ...[
                        ValueListenableBuilder<String>(
                          valueListenable: settings.recommendationMode,
                          builder: (context, mode, child) => ListTile(
                            leading: const Icon(Icons.explore_outlined),
                            title: Text('Recommendation mode'.tr),
                            subtitle: Text(_recommendationModeLabel(mode)),
                            onTap: () => _showRecommendationModeDialog(
                              context,
                              settings,
                            ),
                          ),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: settings.recommendationFilterSeen,
                          builder: (context, filterSeen, child) =>
                              SwitchListTile(
                                secondary: const Icon(
                                  Icons.visibility_off_outlined,
                                ),
                                title: Text('Filter viewed posts'.tr),
                                subtitle: Text(
                                  filterSeen
                                      ? 'Hide posts already in local history'.tr
                                      : 'Include previously viewed posts'.tr,
                                ),
                                value: filterSeen,
                                onChanged: (v) =>
                                    settings.recommendationFilterSeen.value = v,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(),
                SectionHeader(
                  indent: SectionHeader.listTileIndent,
                  title: 'Appearance'.tr,
                ),
                ValueListenableBuilder<AppTheme>(
                  valueListenable: settings.theme,
                  builder: (context, value, child) => ListTile(
                    title: Text('Theme'.tr),
                    subtitle: Text(value.title),
                    leading: const Icon(Icons.brightness_6),
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (context) => SimpleDialog(
                          title: Text('Theme'.tr),
                          children: [
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: AppTheme.values
                                  .map(
                                    (theme) => ListTile(
                                      title: Text(theme.title),
                                      trailing: Container(
                                        height: 28,
                                        width: 28,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: theme.data.cardColor,
                                          border: Border.all(
                                            color: Theme.of(
                                              context,
                                            ).iconTheme.color!,
                                          ),
                                        ),
                                      ),
                                      onTap: () {
                                        settings.theme.value = theme;
                                        Navigator.of(context).maybePop();
                                      },
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                ValueListenableBuilder<bool?>(
                  valueListenable: settings.language,
                  builder: (context, value, child) => ListTile(
                    title: Text('Language'.tr),
                    subtitle: Text(switch (value) {
                      null => 'follow system'.tr,
                      true => '中文',
                      false => 'English',
                    }),
                    leading: const Icon(Icons.language),
                    onTap: () => showDialog(
                      context: context,
                      builder: (context) => SimpleDialog(
                        title: Text('Language'.tr),
                        children: [
                          ListTile(
                            title: Text('follow system'.tr),
                            trailing: value == null
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () {
                              settings.language.value = null;
                              I18n.instance.load();
                              AppInit.of(context).reinitialize();
                              Navigator.of(context).maybePop();
                            },
                          ),
                          ListTile(
                            title: const Text('中文'),
                            trailing: value == true
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () {
                              settings.language.value = true;
                              I18n.instance.setEnabled(true);
                              AppInit.of(context).reinitialize();
                              Navigator.of(context).maybePop();
                            },
                          ),
                          ListTile(
                            title: const Text('English'),
                            trailing: value == false
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () {
                              settings.language.value = false;
                              I18n.instance.setEnabled(false);
                              AppInit.of(context).reinitialize();
                              Navigator.of(context).maybePop();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder<double>(
                  valueListenable: settings.drawerWidth,
                  builder: (context, value, child) => SliderSettingTile(
                    title: 'Drawer width'.tr,
                    icon: Icons.menu_open,
                    // Stored in logical pixels, edited in logical pixels.
                    min: 200,
                    max: 480,
                    divisions: 28,
                    value: value.clamp(200, 480),
                    format: (value) => '${value.round()}',
                    parse: (text) => double.tryParse(text),
                    suffix: 'dp',
                    onChanged: (value) => settings.drawerWidth.value = value,
                    onReset: () => settings.drawerWidth.value = 304,
                  ),
                ),
                ValueListenableBuilder<double>(
                  valueListenable: settings.fontScale,
                  builder: (context, value, child) => SliderSettingTile(
                    title: 'Font size'.tr,
                    icon: Icons.format_size,
                    // Stored as a scale factor, edited as a percentage.
                    min: 0.7,
                    max: 1.8,
                    divisions: 22,
                    value: value.clamp(0.7, 1.8),
                    format: (value) => '${(value * 100).round()}',
                    parse: (text) => switch (double.tryParse(text)) {
                      null => null,
                      final percent => percent / 100,
                    },
                    suffix: '%',
                    onChanged: (value) => settings.fontScale.value = value,
                    onReset: () => settings.fontScale.value = 1,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.useSystemFont,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Use system font'.tr),
                    subtitle: Text(
                      value ? 'platform default font'.tr : 'custom font'.tr,
                    ),
                    secondary: const Icon(Icons.font_download),
                    value: value,
                    onChanged: (value) => settings.useSystemFont.value = value,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.useSystemFont,
                  builder: (context, useSystemFont, child) =>
                      ValueListenableBuilder<String>(
                        valueListenable: settings.customFontFamily,
                        builder: (context, family, child) => ListTile(
                          title: Text('Custom font family'.tr),
                          subtitle: Text(
                            family.trim().isEmpty ? 'default'.tr : family,
                          ),
                          leading: const SizedBox(width: 24),
                          enabled: !useSystemFont,
                          onTap: () => showDialog(
                            context: context,
                            builder: (dialogContext) => PromptActions(
                              child: Builder(
                                builder: (innerContext) {
                                  final actionController = PromptActions.of(
                                    innerContext,
                                  );
                                  return AlertDialog(
                                    content: ControlledTextField(
                                      labelText: 'Custom font family'.tr,
                                      actionController: actionController,
                                      textController: TextEditingController(
                                        text: settings.customFontFamily.value,
                                      ),
                                      submit: (value) {
                                        settings.customFontFamily.value = value
                                            .trim();
                                        Navigator.of(dialogContext).pop();
                                      },
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                ),
                ValueListenableBuilder<Handedness>(
                  valueListenable: settings.handedness,
                  builder: (context, value, child) =>
                      ValueListenableBuilder<bool>(
                        valueListenable: settings.layoutMirror,
                        builder: (context, mirror, child) =>
                            HandednessSettingsTile(
                              state: value,
                              onChange: (value) =>
                                  settings.handedness.value = value,
                              mirror: mirror,
                              onMirrorChange: (value) =>
                                  settings.layoutMirror.value = value,
                            ),
                      ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.eyeCare,
                  builder: (context, eyeCareOn, child) => Column(
                    children: [
                      SwitchListTile(
                        title: Text('Eye care reminder'.tr),
                        subtitle: Text(
                          'Periodically remind you to rest your eyes'.tr,
                        ),
                        secondary: const Icon(Icons.remove_red_eye_outlined),
                        value: eyeCareOn,
                        onChanged: (v) => settings.eyeCare.value = v,
                      ),
                      if (eyeCareOn) ...[
                        ValueListenableBuilder<int>(
                          valueListenable: settings.eyeCareIntervalMinutes,
                          builder: (context, minutes, child) {
                            final int clamped = Settings.clampEyeCareInterval(
                              minutes,
                            );
                            return ListTile(
                              leading: const Icon(Icons.schedule_outlined),
                              title: Text('Reminder interval'.tr),
                              subtitle: Text(
                                'Every {minutes} min'.trArgs({
                                  'minutes': '$clamped',
                                }),
                              ),
                              onTap: () =>
                                  _showEyeCareIntervalDialog(context, settings),
                            );
                          },
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: settings.eyeCareCountdown,
                          builder: (context, showCountdown, child) =>
                              SwitchListTile(
                                title: Text('Show countdown'.tr),
                                subtitle: Text(
                                  'Display a draggable countdown pill on screen'
                                      .tr,
                                ),
                                secondary: const Icon(Icons.timer_outlined),
                                value: showCountdown,
                                onChanged: (v) =>
                                    settings.eyeCareCountdown.value = v,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
                Column(
                  children: [
                    ValueListenableBuilder<int>(
                      valueListenable: settings.tileSize,
                      builder: (context, value, child) => ListTile(
                        title: Text('Tile size'.tr),
                        subtitle: Text(value.toString()),
                        leading: const Icon(Icons.crop),
                        onTap: () => showDialog(
                          context: context,
                          builder: (context) => RangeDialog(
                            title: Text('Tile size'.tr),
                            value: NumberRange(value),
                            initialMode: RangeDialogMode.exact,
                            canChangeMode: false,
                            division: (300 / 50).round(),
                            min: 100,
                            max: 400,
                            onSubmit: (value) {
                              if (value == null || value.value <= 0) {
                                return;
                              }
                              settings.tileSize.value = value.value;
                            },
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<GridQuilt>(
                      valueListenable: settings.quilt,
                      builder: (context, value, child) => GridSettingsTile(
                        state: value,
                        onChange: (value) => settings.quilt.value = value,
                      ),
                    ),
                    ValueListenableBuilder<int>(
                      valueListenable: settings.gridColumns,
                      builder: (context, value, child) => ListTile(
                        title: Text('Grid columns'.tr),
                        subtitle: Text(
                          value > 0
                              ? value.toString()
                              : 'follow the tile size'.tr,
                        ),
                        leading: const Icon(Icons.view_column_outlined),
                        onTap: () => showDialog(
                          context: context,
                          builder: (context) => RangeDialog(
                            title: Text('Grid columns'.tr),
                            value: NumberRange(value),
                            initialMode: RangeDialogMode.exact,
                            enforceMax: false,
                            canChangeMode: false,
                            max: 8,
                            onSubmit: (value) {
                              if (value == null || value.value < 0) {
                                return;
                              }
                              settings.gridColumns.value = value.value;
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.showPostInfo,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Post info'.tr),
                    subtitle: Text(
                      value ? 'info on post tiles'.tr : 'image tiles only'.tr,
                    ),
                    secondary: const Icon(Icons.subtitles),
                    value: value,
                    onChanged: (value) => settings.showPostInfo.value = value,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.previewAutoplayGifs,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Autoplay GIFs in previews'.tr),
                    secondary: const Icon(Icons.gif),
                    value: value,
                    onChanged: (value) =>
                        settings.previewAutoplayGifs.value = value,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.previewAutoplayVideos,
                  builder: (context, value, child) => Column(
                    children: [
                      SwitchListTile(
                        title: Text('Autoplay videos in previews'.tr),
                        subtitle: Text('muted'.tr),
                        secondary: const Icon(Icons.smart_display),
                        value: value,
                        onChanged: (value) =>
                            settings.previewAutoplayVideos.value = value,
                      ),
                      if (value)
                        ValueListenableBuilder<VideoResolution>(
                          valueListenable: settings.previewVideoQuality,
                          builder: (context, quality, child) => ListTile(
                            leading: const SizedBox(width: 24),
                            title: Text('Preview video quality'.tr),
                            subtitle: Text(quality.title),
                            onTap: () => showDialog(
                              context: context,
                              builder: (context) => SimpleDialog(
                                title: Text('Preview video quality'.tr),
                                children: [
                                  for (final resolution
                                      in VideoResolution.values)
                                    ListTile(
                                      title: Text(resolution.title),
                                      trailing: resolution == quality
                                          ? const Icon(Icons.check)
                                          : null,
                                      onTap: () {
                                        settings.previewVideoQuality.value =
                                            resolution;
                                        Navigator.of(context).maybePop();
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                SectionHeader(
                  indent: SectionHeader.listTileIndent,
                  title: 'Interactions'.tr,
                ),
                if (!Platform.isIOS)
                  ValueListenableBuilder<String?>(
                    valueListenable: settings.downloadPath,
                    builder: (context, value, child) => ListTile(
                      title: Text('Download location'.tr),
                      subtitle: value != null
                          ? Text(FileDownloader.displayPath(value))
                          : null,
                      leading: const Icon(Icons.folder),
                      onTap: () async {
                        String? result = await FileDownloader.pickDirectory(
                          initial: value,
                        );
                        if (result != null) {
                          unawaited(FileDownloader.forgetDirectory(value));
                          settings.downloadPath.value = result;
                        }
                      },
                    ),
                  ),
                ValueListenableBuilder<int>(
                  valueListenable: settings.downloadConcurrency,
                  builder: (context, value, child) => SliderSettingTile(
                    title: 'Download threads'.tr,
                    icon: Icons.speed,
                    min: 1,
                    max: 8,
                    divisions: 7,
                    value: value.clamp(1, 8).toDouble(),
                    format: (value) => '${value.round()}',
                    parse: (text) => int.tryParse(text)?.toDouble(),
                    onChanged: (value) =>
                        settings.downloadConcurrency.value = value.round(),
                    onReset: () => settings.downloadConcurrency.value = 4,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.askOnDuplicateDownload,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Ask before re-downloading'.tr),
                    subtitle: Text(
                      value
                          ? 'Confirm when a post was already downloaded'.tr
                          : 'Download again without prompting'.tr,
                    ),
                    secondary: const Icon(Icons.download_done_outlined),
                    value: value,
                    onChanged: (value) =>
                        settings.askOnDuplicateDownload.value = value,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.clipboardLinkPrompt,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Clipboard links'.tr),
                    subtitle: Text(
                      value
                          ? 'ask to open copied e621 links'.tr
                          : 'ignore copied links'.tr,
                    ),
                    secondary: const Icon(Icons.content_paste_go),
                    value: value,
                    onChanged: (value) =>
                        settings.clipboardLinkPrompt.value = value,
                  ),
                ),
                const MediaCacheTile(),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.upvoteFavs,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Upvote favorites'.tr),
                    subtitle: Text(
                      value ? 'upvote and favorite'.tr : 'favorite only'.tr,
                    ),
                    secondary: const Icon(Icons.arrow_upward),
                    value: value,
                    onChanged: (value) => settings.upvoteFavs.value = value,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.swipeToClose,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Swipe to close'.tr),
                    subtitle: Text(
                      value
                          ? 'drag down to close'.tr
                          : 'buttons and back gesture'.tr,
                    ),
                    secondary: const Icon(Icons.swipe_down),
                    value: value,
                    onChanged: (value) => settings.swipeToClose.value = value,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.muteVideos,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Video volume'.tr),
                    subtitle: Text(value ? 'muted'.tr : 'with sound'.tr),
                    secondary: Icon(value ? Icons.volume_off : Icons.volume_up),
                    value: value,
                    onChanged: (value) => settings.muteVideos.value = value,
                  ),
                ),
                ValueListenableBuilder<VideoResolution>(
                  valueListenable: settings.videoResolution,
                  builder: (context, value, child) => ListTile(
                    title: Text('Video resolution'.tr),
                    subtitle: Text(value.title),
                    leading: const Icon(Icons.video_settings),
                    onTap: () => showDialog(
                      context: context,
                      builder: (context) => SimpleDialog(
                        title: Text('Video resolution'.tr),
                        children: VideoResolution.values
                            .map(
                              (resolution) => ListTile(
                                title: Text(resolution.title),
                                onTap: () {
                                  settings.videoResolution.value = resolution;
                                  Navigator.of(context).maybePop();
                                },
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder<double>(
                  valueListenable: settings.videoPlaybackSpeed,
                  builder: (context, speed, child) => ListTile(
                    title: Text('Default video speed'.tr),
                    subtitle: Text(_formatSpeed(speed)),
                    leading: const Icon(Icons.slow_motion_video),
                    onTap: () => _showVideoSpeedDialog(context, settings),
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.resumeVideoPlayback,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Resume video playback'.tr),
                    subtitle: Text(
                      value
                          ? 'Continue from last watched position'.tr
                          : 'Always start videos from the beginning'.tr,
                    ),
                    secondary: const Icon(Icons.restore),
                    value: value,
                    onChanged: (value) =>
                        settings.resumeVideoPlayback.value = value,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.rotateVideosToAspect,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Rotate fullscreen videos'.tr),
                    subtitle: Text(
                      value
                          ? 'Match orientation to video aspect ratio'.tr
                          : 'Keep current screen orientation'.tr,
                    ),
                    secondary: const Icon(Icons.screen_rotation),
                    value: value,
                    onChanged: (value) =>
                        settings.rotateVideosToAspect.value = value,
                  ),
                ),
                const Divider(),
                SectionHeader(
                  indent: SectionHeader.listTileIndent,
                  title: 'Translation'.tr,
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.tagDictionaryEnabled,
                  builder: (context, value, child) => AnimatedBuilder(
                    animation: TagDictionary.instance,
                    builder: (context, child) {
                      final int count = TagDictionary.instance.count;
                      return SwitchListTile(
                        title: Text('Offline tag dictionary'.tr),
                        subtitle: Text(
                          count > 0
                              ? 'Built-in Chinese tag meanings ({count} entries)'
                                    .trArgs({'count': '$count'})
                              : 'Built-in Chinese tag meanings and search'.tr,
                        ),
                        secondary: const Icon(Icons.menu_book_outlined),
                        value: value,
                        onChanged: (enabled) {
                          settings.tagDictionaryEnabled.value = enabled;
                          if (enabled) {
                            unawaited(TagDictionary.instance.ensureLoaded());
                          }
                        },
                      );
                    },
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.translateEnabled,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Online translation'.tr),
                    subtitle: Text('Translate posts and comments'.tr),
                    secondary: const Icon(Icons.translate),
                    value: value,
                    onChanged: (value) =>
                        settings.translateEnabled.value = value,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.translateEnabled,
                  builder: (context, value, child) => ListTile(
                    title: Text('Translation Settings'.tr),
                    subtitle: Text(
                      '${settings.translateProvider.value.label.tr}'
                      ' · '
                      '${kTranslationLanguages[settings.translateTargetLanguage.value] ?? settings.translateTargetLanguage.value}',
                    ),
                    leading: const Icon(Icons.settings_suggest),
                    enabled: value,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const TranslationSettingsPage(),
                      ),
                    ),
                  ),
                ),
                const Divider(),
                SectionHeader(
                  indent: SectionHeader.listTileIndent,
                  title: 'Security'.tr,
                ),
                if (PlatformCapabilities.hasSecureDisplay)
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.secureDisplay,
                    builder: (context, value, child) => SwitchListTile(
                      title: Text('Secure display'.tr),
                      subtitle: Text(
                        value ? 'screen protected'.tr : 'screen visible'.tr,
                      ),
                      secondary: const Icon(Icons.stop_screen_share_outlined),
                      value: value,
                      onChanged: (value) =>
                          settings.secureDisplay.value = value,
                    ),
                  ),
                if (Platform.isAndroid)
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.incognitoKeyboard,
                    builder: (context, value, child) => Column(
                      children: [
                        SwitchListTile(
                          title: Text('Incognito keyboard'.tr),
                          subtitle: Text(value ? 'enabled'.tr : 'disabled'.tr),
                          secondary: const Icon(Icons.keyboard),
                          value: value,
                          onChanged: (value) =>
                              settings.incognitoKeyboard.value = value,
                        ),
                        if (value)
                          ValueListenableBuilder<bool>(
                            valueListenable: settings.incognitoKeyboardStrict,
                            builder: (context, strict, child) => SwitchListTile(
                              title: Text('Strict incognito keyboard'.tr),
                              subtitle: Text(
                                'Force password-style keyboard for older IMEs'
                                    .tr,
                              ),
                              secondary: const Icon(Icons.password),
                              value: strict,
                              onChanged: (v) =>
                                  settings.incognitoKeyboardStrict.value = v,
                            ),
                          ),
                      ],
                    ),
                  ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.hideNotificationContent,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('Hide notification content'.tr),
                    subtitle: Text(
                      'Hide title, preview, and thumbnail in notifications'.tr,
                    ),
                    secondary: Icon(
                      value
                          ? Icons.notifications_off_outlined
                          : Icons.notifications_outlined,
                    ),
                    value: value,
                    onChanged: (v) =>
                        settings.hideNotificationContent.value = v,
                  ),
                ),
                ValueListenableBuilder<String?>(
                  valueListenable: settings.appPin,
                  builder: (context, value, child) => SwitchListTile(
                    title: Text('PIN lock'.tr),
                    subtitle: Text(
                      value != null ? 'PIN enabled'.tr : 'PIN disabled'.tr,
                    ),
                    secondary: const Icon(Icons.pin),
                    value: value != null,
                    onChanged: (value) async {
                      if (value) {
                        String? pin = await choosePin(context);
                        if (pin != null) {
                          settings.appPin.value = await hashPin(pin);
                        }
                      } else {
                        settings.appPin.value = null;
                        settings.appPinFailures.value = 0;
                        settings.appPinLockedUntil.value = 0;
                        clearSessionVerification();
                        settings.biometricAuth.value = false;
                      }
                    },
                  ),
                ),
                Builder(
                  builder: (context) {
                    final BiometricAvailability? availability = context
                        .watch<BiometricsWatcher?>()
                        ?.value;
                    final bool ready =
                        availability == BiometricAvailability.ready;
                    return ValueListenableBuilder<bool>(
                      valueListenable: settings.biometricAuth,
                      builder: (context, value, child) => SwitchListTile(
                        title: Text('Biometric lock'.tr),
                        subtitle: Text(switch (availability) {
                          BiometricAvailability.ready =>
                            value
                                ? 'biometrics enabled'.tr
                                : 'biometrics disabled'.tr,
                          BiometricAvailability.unenrolled =>
                            'No biometrics enrolled on this device'.tr,
                          BiometricAvailability.none =>
                            'Biometric hardware unavailable'.tr,
                          null =>
                            value
                                ? 'biometrics enabled'.tr
                                : 'biometrics disabled'.tr,
                        }),
                        secondary: const Icon(Icons.fingerprint),
                        value: value,
                        onChanged: ready
                            ? (v) {
                                if (v && settings.appPin.value == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Set a PIN first before enabling biometric lock'
                                            .tr,
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                settings.biometricAuth.value = v;
                              }
                            : null,
                      ),
                    );
                  },
                ),
                const Divider(),
                SectionHeader(
                  indent: SectionHeader.listTileIndent,
                  title: 'Development'.tr,
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: settings.showDev,
                  builder: (context, value, child) {
                    if (!value) return const SizedBox();
                    return SwitchListTile(
                      title: Text('Developer mode'.tr),
                      subtitle: Text(
                        value ? 'options shown'.tr : 'options hidden'.tr,
                      ),
                      secondary: const Icon(Icons.bug_report),
                      value: value,
                      onChanged: (value) => settings.showDev.value = value,
                    );
                  },
                ),
                if (context.watch<Logs?>() != null) ...[
                  Consumer<LogErrors>(
                    builder: (context, errors, child) => ListTile(
                      leading: const Icon(Icons.format_list_numbered),
                      title: Text('Logs'.tr),
                      subtitle: errors.isEmpty
                          ? null
                          : Text(
                              '{count} errors logged'.trArgs({
                                'count': errors.length,
                              }),
                            ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const LogsPage(),
                        ),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.storage),
                    title: Text('Database'.tr),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const DatabaseManagementPage(),
                      ),
                    ),
                  ),
                ],
                ListTile(
                  leading: const Icon(Icons.monitor_heart_outlined),
                  title: Text('Diagnostics'.tr),
                  subtitle: Text('App, device, and preference summary'.tr),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const DiagnosticsPage(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EyeCareIntervalDialog extends StatefulWidget {
  const _EyeCareIntervalDialog({required this.initialMinutes});

  final int initialMinutes;

  @override
  State<_EyeCareIntervalDialog> createState() => _EyeCareIntervalDialogState();
}

class _EyeCareIntervalDialogState extends State<_EyeCareIntervalDialog> {
  static const List<int> _presets = [10, 20, 30, 45, 60, 90, 120];
  late int _minutes = widget.initialMinutes;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Reminder interval'.tr),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Every {minutes} min'.trArgs({'minutes': '$_minutes'}),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Slider(
            value: _minutes.toDouble(),
            min: Settings.minEyeCareIntervalMinutes.toDouble(),
            max: Settings.maxEyeCareIntervalMinutes.toDouble(),
            divisions:
                (Settings.maxEyeCareIntervalMinutes -
                    Settings.minEyeCareIntervalMinutes) ~/
                5,
            label: '$_minutes',
            onChanged: (v) => setState(() => _minutes = v.round()),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in _presets)
                ChoiceChip(
                  label: Text('$preset'),
                  selected: _minutes == preset,
                  onSelected: (_) => setState(() => _minutes = preset),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('CANCEL'.tr),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_minutes),
          child: Text('OK'.tr),
        ),
      ],
    );
  }
}

class _SettingsSearchEntry {
  const _SettingsSearchEntry({
    required this.title,
    required this.section,
    required this.keywords,
    required this.builder,
  });

  final String title;
  final String section;
  final List<String> keywords;
  final Widget Function(BuildContext context, Settings settings) builder;

  bool matches(String rawQuery) {
    final String query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    final haystack = [title, section, ...keywords].join(' ').toLowerCase();
    return query.split(RegExp(r'\s+')).every(haystack.contains);
  }
}

List<_SettingsSearchEntry> _buildSearchEntries(BuildContext context) {
  return [
    _SettingsSearchEntry(
      title: 'Account'.tr,
      section: 'Account'.tr,
      keywords: const ['account', 'identity', 'login', '账号', '登录', '切换'],
      builder: (context, settings) => ListTile(
        leading: const Icon(Icons.switch_account),
        title: Text('Account'.tr),
        subtitle: Text('Account'.tr),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const IdentitiesPage()),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Blacklist'.tr,
      section: 'User'.tr,
      keywords: const ['blacklist', 'denylist', 'block', 'ai', '黑名单', '屏蔽'],
      builder: (context, settings) => ListTile(
        leading: const Icon(Icons.block),
        title: Text('Blacklist'.tr),
        subtitle: Text('User'.tr),
        onTap: () => Navigator.pushNamed(context, '/blacklist'),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Follows'.tr,
      section: 'User'.tr,
      keywords: const ['follows', 'artist', 'subscribe', '关注', '订阅', '画师'],
      builder: (context, settings) => ListTile(
        leading: const Icon(Icons.person_add),
        title: Text('Follows'.tr),
        subtitle: Text('User'.tr),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const FollowEditor()),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'History'.tr,
      section: 'User'.tr,
      keywords: const ['history', 'visited', '历史', '浏览'],
      builder: (context, settings) => ListTile(
        leading: const Icon(Icons.history),
        title: Text('History'.tr),
        subtitle: Text('User'.tr),
        onTap: () => Navigator.pushNamed(context, '/history'),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Personalized recommendations'.tr,
      section: 'User'.tr,
      keywords: const ['recommend', 'for you', '个性', '推荐'],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.personalizedRecommendations,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.auto_awesome),
          title: Text('Personalized recommendations'.tr),
          subtitle: Text('User'.tr),
          value: value,
          onChanged: (v) => settings.personalizedRecommendations.value = v,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Recommendation mode'.tr,
      section: 'User'.tr,
      keywords: const [
        'recommend',
        'discovery',
        'explore',
        'balanced',
        'focused',
        '推荐',
        '模式',
        '策略',
        '探索',
        '均衡',
        '精准',
      ],
      builder: (context, settings) => ValueListenableBuilder<String>(
        valueListenable: settings.recommendationMode,
        builder: (context, mode, child) => ListTile(
          leading: const Icon(Icons.explore_outlined),
          title: Text('Recommendation mode'.tr),
          subtitle: Text('${'User'.tr} · ${_recommendationModeLabel(mode)}'),
          onTap: () => _showRecommendationModeDialog(context, settings),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Filter viewed posts'.tr,
      section: 'User'.tr,
      keywords: const [
        'seen',
        'history',
        'filter',
        'recommend',
        '过滤',
        '看过',
        '推荐',
      ],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.recommendationFilterSeen,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.visibility_off_outlined),
          title: Text('Filter viewed posts'.tr),
          subtitle: Text('User'.tr),
          value: value,
          onChanged: (v) => settings.recommendationFilterSeen.value = v,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Theme'.tr,
      section: 'Appearance'.tr,
      keywords: const ['theme', 'dark', 'light', 'color', '主题', '暗色', '浅色'],
      builder: (context, settings) => ValueListenableBuilder<AppTheme>(
        valueListenable: settings.theme,
        builder: (context, value, child) => ListTile(
          leading: const Icon(Icons.brightness_6),
          title: Text('Theme'.tr),
          subtitle: Text('${'Appearance'.tr} · ${value.title}'),
          onTap: () => showDialog(
            context: context,
            builder: (dialogContext) => SimpleDialog(
              title: Text('Theme'.tr),
              children: [
                for (final theme in AppTheme.values)
                  ListTile(
                    title: Text(theme.title),
                    onTap: () {
                      settings.theme.value = theme;
                      Navigator.of(dialogContext).maybePop();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Language'.tr,
      section: 'Appearance'.tr,
      keywords: const [
        'language',
        'locale',
        'chinese',
        'english',
        '语言',
        '中文',
        '英文',
      ],
      builder: (context, settings) => ValueListenableBuilder<bool?>(
        valueListenable: settings.language,
        builder: (context, value, child) => ListTile(
          leading: const Icon(Icons.language),
          title: Text('Language'.tr),
          subtitle: Text(switch (value) {
            null => 'follow system'.tr,
            true => '中文',
            false => 'English',
          }),
          onTap: () => showDialog(
            context: context,
            builder: (dialogContext) => SimpleDialog(
              title: Text('Language'.tr),
              children: [
                ListTile(
                  title: Text('follow system'.tr),
                  onTap: () {
                    settings.language.value = null;
                    I18n.instance.load();
                    AppInit.of(context).reinitialize();
                    Navigator.of(dialogContext).maybePop();
                  },
                ),
                ListTile(
                  title: const Text('中文'),
                  onTap: () {
                    settings.language.value = true;
                    I18n.instance.setEnabled(true);
                    AppInit.of(context).reinitialize();
                    Navigator.of(dialogContext).maybePop();
                  },
                ),
                ListTile(
                  title: const Text('English'),
                  onTap: () {
                    settings.language.value = false;
                    I18n.instance.setEnabled(false);
                    AppInit.of(context).reinitialize();
                    Navigator.of(dialogContext).maybePop();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Drawer width'.tr,
      section: 'Appearance'.tr,
      keywords: const ['drawer', 'width', 'sidebar', '抽屉', '侧边栏', '宽度'],
      builder: (context, settings) => ValueListenableBuilder<double>(
        valueListenable: settings.drawerWidth,
        builder: (context, value, child) => SliderSettingTile(
          title: 'Drawer width'.tr,
          icon: Icons.menu_open,
          min: 200,
          max: 480,
          divisions: 28,
          value: value.clamp(200, 480),
          format: (value) => '${value.round()}',
          parse: (text) => double.tryParse(text),
          suffix: 'dp',
          onChanged: (value) => settings.drawerWidth.value = value,
          onReset: () => settings.drawerWidth.value = 304,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Font size'.tr,
      section: 'Appearance'.tr,
      keywords: const ['font', 'size', 'scale', 'text', '字体', '字号', '大小'],
      builder: (context, settings) => ValueListenableBuilder<double>(
        valueListenable: settings.fontScale,
        builder: (context, value, child) => SliderSettingTile(
          title: 'Font size'.tr,
          icon: Icons.format_size,
          min: 0.7,
          max: 1.8,
          divisions: 22,
          value: value.clamp(0.7, 1.8),
          format: (value) => '${(value * 100).round()}',
          parse: (text) => switch (double.tryParse(text)) {
            null => null,
            final percent => percent / 100,
          },
          suffix: '%',
          onChanged: (value) => settings.fontScale.value = value,
          onReset: () => settings.fontScale.value = 1,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Preferred hand'.tr,
      section: 'Appearance'.tr,
      keywords: const [
        'handedness',
        'left',
        'right',
        'mirror',
        'layout',
        '利手',
        '左撇',
        '镜像',
        '布局',
      ],
      builder: (context, settings) => ValueListenableBuilder<Handedness>(
        valueListenable: settings.handedness,
        builder: (context, value, child) => ValueListenableBuilder<bool>(
          valueListenable: settings.layoutMirror,
          builder: (context, mirror, child) => HandednessSettingsTile(
            state: value,
            onChange: (value) => settings.handedness.value = value,
            mirror: mirror,
            onMirrorChange: (value) => settings.layoutMirror.value = value,
          ),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Eye care reminder'.tr,
      section: 'Appearance'.tr,
      keywords: const [
        'eye',
        'care',
        'reminder',
        'rest',
        'countdown',
        '护眼',
        '提醒',
        '休息',
        '倒计时',
      ],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.eyeCare,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.remove_red_eye_outlined),
          title: Text('Eye care reminder'.tr),
          subtitle: Text('Appearance'.tr),
          value: value,
          onChanged: (v) => settings.eyeCare.value = v,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Reminder interval'.tr,
      section: 'Appearance'.tr,
      keywords: const ['eye', 'interval', 'minute', 'timer', '护眼', '间隔', '分钟'],
      builder: (context, settings) => ValueListenableBuilder<int>(
        valueListenable: settings.eyeCareIntervalMinutes,
        builder: (context, minutes, child) => ListTile(
          leading: const Icon(Icons.schedule_outlined),
          title: Text('Reminder interval'.tr),
          subtitle: Text(
            'Every {minutes} min'.trArgs({
              'minutes': '${Settings.clampEyeCareInterval(minutes)}',
            }),
          ),
          onTap: () => _showEyeCareIntervalDialog(context, settings),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Grid columns'.tr,
      section: 'Appearance'.tr,
      keywords: const [
        'grid',
        'column',
        'tile',
        'size',
        'quilt',
        '网格',
        '列数',
        '缩略图',
      ],
      builder: (context, settings) => ValueListenableBuilder<int>(
        valueListenable: settings.gridColumns,
        builder: (context, value, child) => ListTile(
          leading: const Icon(Icons.view_column_outlined),
          title: Text('Grid columns'.tr),
          subtitle: Text(
            value > 0 ? value.toString() : 'follow the tile size'.tr,
          ),
          onTap: () => showDialog(
            context: context,
            builder: (dialogContext) => RangeDialog(
              title: Text('Grid columns'.tr),
              value: NumberRange(value),
              initialMode: RangeDialogMode.exact,
              enforceMax: false,
              canChangeMode: false,
              max: 8,
              onSubmit: (v) {
                if (v == null || v.value < 0) return;
                settings.gridColumns.value = v.value;
              },
            ),
          ),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Post info'.tr,
      section: 'Appearance'.tr,
      keywords: const ['post', 'info', 'badge', 'tile', '作品信息', '角标'],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.showPostInfo,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.subtitles),
          title: Text('Post info'.tr),
          subtitle: Text('Appearance'.tr),
          value: value,
          onChanged: (v) => settings.showPostInfo.value = v,
        ),
      ),
    ),
    if (!Platform.isIOS)
      _SettingsSearchEntry(
        title: 'Download location'.tr,
        section: 'Interactions'.tr,
        keywords: const [
          'download',
          'path',
          'folder',
          'save',
          '下载',
          '路径',
          '目录',
          '保存',
        ],
        builder: (context, settings) => ValueListenableBuilder<String?>(
          valueListenable: settings.downloadPath,
          builder: (context, value, child) => ListTile(
            leading: const Icon(Icons.folder),
            title: Text('Download location'.tr),
            subtitle: value != null
                ? Text(FileDownloader.displayPath(value))
                : null,
            onTap: () async {
              final String? result = await FileDownloader.pickDirectory(
                initial: value,
              );
              if (result != null) {
                unawaited(FileDownloader.forgetDirectory(value));
                settings.downloadPath.value = result;
              }
            },
          ),
        ),
      ),
    _SettingsSearchEntry(
      title: 'Download threads'.tr,
      section: 'Interactions'.tr,
      keywords: const [
        'download',
        'thread',
        'concurrency',
        'speed',
        '下载',
        '并发',
        '线程',
      ],
      builder: (context, settings) => ValueListenableBuilder<int>(
        valueListenable: settings.downloadConcurrency,
        builder: (context, value, child) => SliderSettingTile(
          title: 'Download threads'.tr,
          icon: Icons.speed,
          min: 1,
          max: 8,
          divisions: 7,
          value: value.clamp(1, 8).toDouble(),
          format: (value) => '${value.round()}',
          parse: (text) => int.tryParse(text)?.toDouble(),
          onChanged: (value) =>
              settings.downloadConcurrency.value = value.round(),
          onReset: () => settings.downloadConcurrency.value = 4,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Ask before re-downloading'.tr,
      section: 'Interactions'.tr,
      keywords: const [
        'duplicate',
        'download',
        'ask',
        'confirm',
        '重复',
        '下载',
        '提示',
      ],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.askOnDuplicateDownload,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.download_done_outlined),
          title: Text('Ask before re-downloading'.tr),
          subtitle: Text('Interactions'.tr),
          value: value,
          onChanged: (v) => settings.askOnDuplicateDownload.value = v,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Media cache'.tr,
      section: 'Interactions'.tr,
      keywords: const ['cache', 'clear', 'storage', 'media', '缓存', '清理', '存储'],
      builder: (context, settings) => const MediaCacheTile(),
    ),
    _SettingsSearchEntry(
      title: 'Video resolution'.tr,
      section: 'Interactions'.tr,
      keywords: const ['video', 'quality', 'resolution', '视频', '画质', '分辨率'],
      builder: (context, settings) => ValueListenableBuilder<VideoResolution>(
        valueListenable: settings.videoResolution,
        builder: (context, value, child) => ListTile(
          leading: const Icon(Icons.video_settings),
          title: Text('Video resolution'.tr),
          subtitle: Text('${'Interactions'.tr} · ${value.title}'),
          onTap: () => showDialog(
            context: context,
            builder: (dialogContext) => SimpleDialog(
              title: Text('Video resolution'.tr),
              children: [
                for (final resolution in VideoResolution.values)
                  ListTile(
                    title: Text(resolution.title),
                    onTap: () {
                      settings.videoResolution.value = resolution;
                      Navigator.of(dialogContext).maybePop();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Default video speed'.tr,
      section: 'Interactions'.tr,
      keywords: const [
        'video',
        'speed',
        'rate',
        'playback',
        '倍速',
        '播放速度',
        '视频',
      ],
      builder: (context, settings) => ValueListenableBuilder<double>(
        valueListenable: settings.videoPlaybackSpeed,
        builder: (context, speed, child) => ListTile(
          leading: const Icon(Icons.slow_motion_video),
          title: Text('Default video speed'.tr),
          subtitle: Text('${'Interactions'.tr} · ${_formatSpeed(speed)}'),
          onTap: () => _showVideoSpeedDialog(context, settings),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Resume video playback'.tr,
      section: 'Interactions'.tr,
      keywords: const [
        'video',
        'resume',
        'progress',
        'remember',
        '续播',
        '记忆进度',
        '视频',
      ],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.resumeVideoPlayback,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.restore),
          title: Text('Resume video playback'.tr),
          subtitle: Text('Interactions'.tr),
          value: value,
          onChanged: (v) => settings.resumeVideoPlayback.value = v,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Rotate fullscreen videos'.tr,
      section: 'Interactions'.tr,
      keywords: const [
        'video',
        'rotate',
        'orientation',
        'fullscreen',
        '旋转',
        '横屏',
        '视频',
      ],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.rotateVideosToAspect,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.screen_rotation),
          title: Text('Rotate fullscreen videos'.tr),
          subtitle: Text('Interactions'.tr),
          value: value,
          onChanged: (v) => settings.rotateVideosToAspect.value = v,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Offline tag dictionary'.tr,
      section: 'Translation'.tr,
      keywords: const [
        'tag',
        'dictionary',
        'chinese',
        'offline',
        '标签',
        '词典',
        '汉化',
      ],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.tagDictionaryEnabled,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.menu_book_outlined),
          title: Text('Offline tag dictionary'.tr),
          subtitle: Text('Translation'.tr),
          value: value,
          onChanged: (v) => settings.tagDictionaryEnabled.value = v,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Translation Settings'.tr,
      section: 'Translation'.tr,
      keywords: const [
        'translation',
        'translate',
        'engine',
        'edge',
        'google',
        'openai',
        '翻译',
        '引擎',
      ],
      builder: (context, settings) => ListTile(
        leading: const Icon(Icons.settings_suggest),
        title: Text('Translation Settings'.tr),
        subtitle: Text('Translation'.tr),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => const TranslationSettingsPage(),
          ),
        ),
      ),
    ),
    if (PlatformCapabilities.hasSecureDisplay)
      _SettingsSearchEntry(
        title: 'Secure display'.tr,
        section: 'Security'.tr,
        keywords: const [
          'secure',
          'display',
          'screenshot',
          'privacy',
          '防截屏',
          '安全',
          '隐私',
        ],
        builder: (context, settings) => ValueListenableBuilder<bool>(
          valueListenable: settings.secureDisplay,
          builder: (context, value, child) => SwitchListTile(
            secondary: const Icon(Icons.stop_screen_share_outlined),
            title: Text('Secure display'.tr),
            subtitle: Text('Security'.tr),
            value: value,
            onChanged: (v) => settings.secureDisplay.value = v,
          ),
        ),
      ),
    if (Platform.isAndroid)
      _SettingsSearchEntry(
        title: 'Incognito keyboard'.tr,
        section: 'Security'.tr,
        keywords: const ['keyboard', 'incognito', 'strict', '无痕', '键盘'],
        builder: (context, settings) => ValueListenableBuilder<bool>(
          valueListenable: settings.incognitoKeyboard,
          builder: (context, value, child) => SwitchListTile(
            secondary: const Icon(Icons.keyboard),
            title: Text('Incognito keyboard'.tr),
            subtitle: Text('Security'.tr),
            value: value,
            onChanged: (v) => settings.incognitoKeyboard.value = v,
          ),
        ),
      ),
    _SettingsSearchEntry(
      title: 'Hide notification content'.tr,
      section: 'Security'.tr,
      keywords: const [
        'notification',
        'privacy',
        'hide',
        'lockscreen',
        '通知',
        '隐藏',
        '隐私',
      ],
      builder: (context, settings) => ValueListenableBuilder<bool>(
        valueListenable: settings.hideNotificationContent,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.notifications_off_outlined),
          title: Text('Hide notification content'.tr),
          subtitle: Text('Security'.tr),
          value: value,
          onChanged: (v) => settings.hideNotificationContent.value = v,
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'PIN lock'.tr,
      section: 'Security'.tr,
      keywords: const ['pin', 'lock', 'passcode', '密码', '锁'],
      builder: (context, settings) => ValueListenableBuilder<String?>(
        valueListenable: settings.appPin,
        builder: (context, value, child) => SwitchListTile(
          secondary: const Icon(Icons.pin),
          title: Text('PIN lock'.tr),
          subtitle: Text('Security'.tr),
          value: value != null,
          onChanged: (v) async {
            if (v) {
              final String? pin = await choosePin(context);
              if (pin != null) settings.appPin.value = await hashPin(pin);
            } else {
              settings.appPin.value = null;
              settings.appPinFailures.value = 0;
              settings.appPinLockedUntil.value = 0;
              clearSessionVerification();
              settings.biometricAuth.value = false;
            }
          },
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Logs'.tr,
      section: 'Development'.tr,
      keywords: const ['log', 'error', 'debug', '日志', '错误'],
      builder: (context, settings) => ListTile(
        leading: const Icon(Icons.format_list_numbered),
        title: Text('Logs'.tr),
        subtitle: Text('Development'.tr),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (context) => const LogsPage())),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Database'.tr,
      section: 'Development'.tr,
      keywords: const [
        'database',
        'sqlite',
        'db',
        'export',
        'import',
        'backup',
        '数据库',
        '备份',
        '导入',
        '导出',
      ],
      builder: (context, settings) => ListTile(
        leading: const Icon(Icons.storage),
        title: Text('Database'.tr),
        subtitle: Text('Development'.tr),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => const DatabaseManagementPage(),
          ),
        ),
      ),
    ),
    _SettingsSearchEntry(
      title: 'Diagnostics'.tr,
      section: 'Development'.tr,
      keywords: const [
        'diagnostics',
        'system',
        'device',
        'info',
        '诊断',
        '设备',
        '信息',
      ],
      builder: (context, settings) => ListTile(
        leading: const Icon(Icons.monitor_heart_outlined),
        title: Text('Diagnostics'.tr),
        subtitle: Text('Development'.tr),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => const DiagnosticsPage()),
        ),
      ),
    ),
  ];
}

class _SettingsSearchDelegate extends SearchDelegate<void> {
  _SettingsSearchDelegate({required this.settings, required String hintText})
    : super(searchFieldLabel: hintText);

  final Settings settings;

  @override
  List<Widget>? buildActions(BuildContext context) {
    if (query.isEmpty) return null;
    return [
      IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) => _buildMatches(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildMatches(context);

  Widget _buildMatches(BuildContext context) {
    final matches = _buildSearchEntries(
      context,
    ).where((entry) => entry.matches(query)).toList();
    if (matches.isEmpty) {
      return Center(
        child: Text(
          'No matching settings'.tr,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      );
    }
    return ListView.builder(
      itemCount: matches.length,
      itemBuilder: (context, index) =>
          matches[index].builder(context, settings),
    );
  }
}
