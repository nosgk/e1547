import 'package:e1547/identity/identity.dart';
import 'package:e1547/onboarding/onboarding.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  VoidCallback? _stepBack;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _stepBack?.call();
      },
      child: Navigator(
        // Needs its own navigator for overlay widgets.
        onGenerateRoute: (_) => MaterialPageRoute(
          builder: (context) =>
              _OnboardingPager(onBackRegistered: (back) => _stepBack = back),
        ),
      ),
    );
  }
}

class _OnboardingPager extends StatefulWidget {
  const _OnboardingPager({required this.onBackRegistered});

  final ValueChanged<VoidCallback?> onBackRegistered;

  @override
  State<_OnboardingPager> createState() => _OnboardingPagerState();
}

class _OnboardingPagerState extends State<_OnboardingPager> {
  final PageController controller = PageController();
  int page = 0;
  static const int pages = 4;

  @override
  void initState() {
    super.initState();
    widget.onBackRegistered(back);
  }

  void complete() => context.read<Settings>().onboardingSeen.value = true;

  void next() => controller.nextPage(
    duration: defaultAnimationDuration,
    curve: Curves.easeOutCubic,
  );

  void back() {
    if (page <= 0) return;
    controller.previousPage(
      duration: defaultAnimationDuration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    widget.onBackRegistered(null);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String host = context.watch<IdentityClient>().identity.host;
    final bool isLast = page == pages - 1;
    // Rebuild all onboarding labels immediately when the user switches
    // language on the first step without resetting AppInit or the pager.
    return ValueListenableBuilder<int>(
      valueListenable: I18n.instance.revision,
      builder: (context, _, _) => KeyboardDismisser(
        child: LimitedWidthLayout(
          child: Scaffold(
            body: SafeArea(
              child: Center(
                child: LimitedWidthChild(
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: TextButton(
                            onPressed: complete,
                            child: Text('Skip'.tr),
                          ),
                        ),
                      ),
                      Expanded(
                        child: PageView(
                          controller: controller,
                          onPageChanged: (value) =>
                              setState(() => page = value),
                          children: [
                            const WelcomeLanguageStep(),
                            const ThemeStep(),
                            const QualityStep(),
                            LoginStep(initialHost: host, onComplete: complete),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            bottomNavigationBar: SafeArea(
              child: LimitedWidthChild(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PageDots(count: pages, active: page),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          if (page > 0)
                            TextButton(onPressed: back, child: Text('Back'.tr)),
                          const Spacer(),
                          if (!isLast)
                            FilledButton(
                              onPressed: next,
                              child: Text('Next'.tr),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.active});

  final int count;
  final int active;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(count, (index) {
        final bool selected = index == active;
        return AnimatedContainer(
          duration: defaultAnimationDuration,
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          height: 8,
          width: selected ? 24 : 8,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            color: selected ? theme.colorScheme.primary : theme.dividerColor,
          ),
        );
      }),
    );
  }
}
