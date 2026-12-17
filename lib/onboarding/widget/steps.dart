import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// A centered scroll view with its own controller so nested onboarding pages
/// never compete for the primary scroll controller.
class OnboardingScroll extends StatefulWidget {
  const OnboardingScroll({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  State<OnboardingScroll> createState() => _OnboardingScrollState();
}

class _OnboardingScrollState extends State<OnboardingScroll> {
  final ScrollController scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Scrollbar(
        controller: scroll,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: scroll,
          padding: widget.padding,
          child: widget.child,
        ),
      ),
    );
  }
}

class _EntranceAnimation extends StatelessWidget {
  const _EntranceAnimation({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      builder: (context, value, child) => Opacity(
        opacity: value.clamp(0, 1),
        child: Transform.scale(scale: 0.72 + 0.28 * value, child: child),
      ),
      child: child,
    );
  }
}

/// Introduces the app and lets the user choose a display language in place.
class WelcomeLanguageStep extends StatelessWidget {
  const WelcomeLanguageStep({super.key});

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    final ThemeData theme = Theme.of(context);
    final List<({bool? value, String label})> choices = [
      (value: null, label: 'follow system'.tr),
      (value: true, label: '中文'),
      (value: false, label: 'English'),
    ];
    return OnboardingScroll(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _EntranceAnimation(child: AppIcon(radius: 48)),
          const SizedBox(height: 24),
          AnimatedSwitcher(
            duration: defaultAnimationDuration,
            child: Column(
              key: ValueKey(I18n.instance.revision.value),
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Welcome to {app}'.trArgs({'app': AppInfo.instance.appName}),
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  'A sophisticated booru browser.'.tr,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: dimTextColor(context, 0.72),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: Divider(color: theme.dividerColor, endIndent: 10),
              ),
              Text(
                'Language'.tr,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: dimTextColor(context, 0.65),
                ),
              ),
              Expanded(child: Divider(color: theme.dividerColor, indent: 10)),
            ],
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<bool?>(
            valueListenable: settings.language,
            builder: (context, current, child) => Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final choice in choices)
                  ChoiceChip(
                    label: Text(choice.label),
                    selected: choice.value == current,
                    onSelected: (_) {
                      settings.language.value = choice.value;
                      unawaited(
                        I18n.instance.load(overrideZh: choice.value).then((_) {
                          if (I18n.instance.enabled &&
                              settings.tagDictionaryEnabled.value) {
                            unawaited(TagDictionary.instance.ensureLoaded());
                          }
                        }),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ThemeStep extends StatelessWidget {
  const ThemeStep({super.key});

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return OnboardingScroll(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Pick a look'.tr,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            'Try one on. You can always change your mind later.'.tr,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: dimTextColor(context, 0.72)),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
          ValueListenableBuilder<AppTheme>(
            valueListenable: settings.theme,
            builder: (context, current, child) => Wrap(
              spacing: 16,
              runSpacing: 16,
              alignment: WrapAlignment.center,
              children: AppTheme.values
                  .map(
                    (theme) => _ThemeSwatch(
                      theme: theme,
                      selected: theme == current,
                      onTap: () => settings.theme.value = theme,
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    required this.theme,
    required this.selected,
    required this.onTap,
  });

  final AppTheme theme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color border = selected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).dividerColor;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 56,
              width: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.data.cardColor,
                border: Border.all(color: border, width: selected ? 3 : 1),
              ),
              child: selected
                  ? Icon(
                      Icons.check,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
            ),
            const SizedBox(height: 8),
            Text(theme.title),
          ],
        ),
      ),
    );
  }
}

/// Picks the default video playback resolution and grid quilt layout.
class QualityStep extends StatelessWidget {
  const QualityStep({super.key});

  static const List<VideoResolution> _resolutions = [
    VideoResolution.standard,
    VideoResolution.high,
    VideoResolution.full,
    VideoResolution.source,
  ];

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    final ThemeData theme = Theme.of(context);
    return OnboardingScroll(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.video_settings, size: 44),
            const SizedBox(height: 16),
            Text(
              'Playback & layout'.tr,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              'Pick defaults that fit your connection and screen. You can change them later in settings.'
                  .tr,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: dimTextColor(context, 0.72),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ValueListenableBuilder<VideoResolution>(
              valueListenable: settings.videoResolution,
              builder: (context, current, child) =>
                  _OptionGroup<VideoResolution>(
                    label: 'Video resolution'.tr,
                    selected: current,
                    onSelect: (value) => settings.videoResolution.value = value,
                    options: [
                      for (final resolution in _resolutions)
                        (
                          value: resolution,
                          label: resolution.title,
                          icon: null,
                        ),
                    ],
                  ),
            ),
            const SizedBox(height: 20),
            ValueListenableBuilder<GridQuilt>(
              valueListenable: settings.quilt,
              builder: (context, current, child) => _OptionGroup<GridQuilt>(
                label: 'Quilt'.tr,
                selected: current,
                onSelect: (value) => settings.quilt.value = value,
                options: [
                  for (final quilt in GridQuilt.values)
                    (value: quilt, label: quilt.description, icon: quilt.icon),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionGroup<T> extends StatelessWidget {
  const _OptionGroup({
    required this.label,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final String label;
  final List<({T value, String label, IconData? icon})> options;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              color: dimTextColor(context, 0.65),
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final int columns = options.length <= 2 ? options.length : 2;
            const double spacing = 8;
            final double tileWidth =
                (constraints.maxWidth - spacing * (columns - 1)) / columns;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final option in options)
                  SizedBox(
                    width: tileWidth,
                    child: Material(
                      color: option.value == selected
                          ? theme.colorScheme.primary.withValues(alpha: 0.14)
                          : theme.cardColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: option.value == selected
                              ? theme.colorScheme.primary
                              : theme.dividerColor,
                          width: option.value == selected ? 1.5 : 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onSelect(option.value),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (option.icon != null) ...[
                                Icon(option.icon, size: 18),
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: Text(
                                  option.label,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class LoginStep extends StatelessWidget {
  const LoginStep({
    super.key,
    required this.initialHost,
    required this.onComplete,
  });

  final String initialHost;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    return OnboardingScroll(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Connect an account'.tr,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          AccountForm(initialHost: initialHost, onSubmitted: onComplete),
        ],
      ),
    );
  }
}
