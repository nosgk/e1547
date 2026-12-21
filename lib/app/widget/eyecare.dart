import 'dart:async';
import 'dart:math' as math;

import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Periodically blinks a dark mask over the whole app to remind the user
/// to rest their eyes.
///
/// A reminder, not a wall: the mask passes every touch through, holds
/// for a blink's length, and always opens on its own. Time the app
/// spends hidden freezes the countdown instead of restarting it.
class EyeCareOverlay extends StatefulWidget {
  const EyeCareOverlay({super.key, required this.child, this.interval});

  final Widget child;

  /// The time of continuous use between two blinks.
  final Duration? interval;

  @override
  State<EyeCareOverlay> createState() => _EyeCareOverlayState();
}

class _EyeCareOverlayState extends State<EyeCareOverlay>
    with WidgetsBindingObserver {
  static const Duration defaultInterval = Duration(minutes: 20);

  Timer? _timer;
  bool _blinking = false;
  bool _showingCard = false;
  final GlobalKey _countdownKey = GlobalKey();
  Offset? _countdownOffset;
  bool _draggingCountdown = false;
  Settings? _settings;

  late Duration _remaining;
  late final ValueNotifier<Duration> _remainingNotifier = ValueNotifier(
    widget.interval ?? defaultInterval,
  );
  late Duration _beat;
  DateTime? _lastTickAt;
  bool _periodicActive = false;

  Duration _effectiveInterval() {
    if (widget.interval != null) return widget.interval!;
    final Settings? settings = _settings;
    if (settings == null) return defaultInterval;
    final int minutes = Settings.clampEyeCareInterval(
      settings.eyeCareIntervalMinutes.value,
    );
    return Duration(minutes: minutes);
  }

  Duration _deriveBeat() {
    final Duration total = _effectiveInterval();
    if (total >= const Duration(seconds: 2)) {
      return const Duration(seconds: 1);
    }
    final Duration beat = Duration(microseconds: total.inMicroseconds ~/ 20);
    return beat <= Duration.zero ? const Duration(microseconds: 1) : beat;
  }

  void _onEyeCareChanged() {
    if (!mounted || widget.interval != null) return;
    if (_settings?.eyeCare.value ?? false) {
      _beat = _deriveBeat();
      _remaining = _effectiveInterval();
      _remainingNotifier.value = _remaining;
      if (!_blinking && !_showingCard) {
        _arm();
      }
    } else {
      _timer?.cancel();
      _timer = null;
      _lastTickAt = null;
      _periodicActive = false;
      if (_showingCard) {
        setState(() => _showingCard = false);
      }
    }
  }

  void _onIntervalChanged() {
    if (!mounted || widget.interval != null) return;
    _beat = _deriveBeat();
    _remaining = _effectiveInterval();
    _remainingNotifier.value = _remaining;
    if (!_blinking && !_showingCard) {
      _arm();
    }
  }

  void _onCountdownVisibilityChanged() {
    if (!mounted || _blinking || _showingCard) return;
    _flushPartialTick();
    _arm();
  }

  bool _needsPeriodicTick() {
    if (widget.interval != null) return true;
    final Settings? settings = _settings;
    if (settings == null) return true;
    return settings.eyeCare.value && settings.eyeCareCountdown.value;
  }

  @override
  void initState() {
    super.initState();
    _settings = context.read<Settings?>();
    _settings?.eyeCare.addListener(_onEyeCareChanged);
    _settings?.eyeCareIntervalMinutes.addListener(_onIntervalChanged);
    _settings?.eyeCareCountdown.addListener(_onCountdownVisibilityChanged);
    _beat = _deriveBeat();
    _remaining = _effectiveInterval();
    _remainingNotifier.value = _remaining;
    WidgetsBinding.instance.addObserver(this);
    _arm();
  }

  @override
  void dispose() {
    _settings?.eyeCare.removeListener(_onEyeCareChanged);
    _settings?.eyeCareIntervalMinutes.removeListener(_onIntervalChanged);
    _settings?.eyeCareCountdown.removeListener(_onCountdownVisibilityChanged);
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _remainingNotifier.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(EyeCareOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.interval != oldWidget.interval) {
      _beat = _deriveBeat();
      _remaining = _effectiveInterval();
      _remainingNotifier.value = _remaining;
      _arm();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_showingCard && !_blinking) {
        _arm();
      }
    } else {
      _flushPartialTick();
      _timer?.cancel();
      _timer = null;
      if (_blinking) setState(() => _blinking = false);
    }
  }

  void _flushPartialTick() {
    final DateTime? last = _lastTickAt;
    _lastTickAt = null;
    if (last == null || _blinking || _showingCard) return;
    final Duration elapsed = DateTime.now().difference(last);
    if (elapsed > Duration.zero) {
      final Duration cap = _periodicActive ? _beat : _remaining;
      final Duration clamped = elapsed < cap ? elapsed : cap;
      _remaining = _remaining > clamped ? _remaining - clamped : Duration.zero;
      _remainingNotifier.value = _remaining;
    }
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    if (widget.interval == null && !(_settings?.eyeCare.value ?? false)) {
      _periodicActive = false;
      _lastTickAt = null;
      return;
    }
    if (_remaining <= Duration.zero) {
      _periodicActive = false;
      _remainingNotifier.value = Duration.zero;
      _blink();
      return;
    }
    _lastTickAt = DateTime.now();
    _remainingNotifier.value = _remaining;
    if (_needsPeriodicTick()) {
      _periodicActive = true;
      _timer = Timer.periodic(_beat, _tick);
    } else {
      _periodicActive = false;
      _timer = Timer(_remaining, () {
        _timer = null;
        _lastTickAt = null;
        _remaining = Duration.zero;
        _remainingNotifier.value = Duration.zero;
        _blink();
      });
    }
  }

  void _tick(Timer timer) {
    _lastTickAt = DateTime.now();
    if (_remaining <= _beat) {
      timer.cancel();
      _timer = null;
      _lastTickAt = null;
      _remaining = Duration.zero;
      _remainingNotifier.value = Duration.zero;
      _blink();
      return;
    }
    _remaining -= _beat;
    _remainingNotifier.value = _remaining;
  }

  void _blink() {
    if (!mounted) return;
    if (!context.read<Settings>().eyeCare.value) {
      _remaining = _effectiveInterval();
      _arm();
      return;
    }
    setState(() => _blinking = true);
  }

  void _onBlinkDone() {
    if (widget.interval == null) {
      setState(() {
        _blinking = false;
        _showingCard = true;
      });
      return;
    }
    if (widget.interval! <= Duration.zero) {
      setState(() => _blinking = false);
      return;
    }
    _remaining = _effectiveInterval();
    setState(() => _blinking = false);
    _arm();
  }

  void _dismissCard({Duration? nextDelay}) {
    _remaining = nextDelay ?? _effectiveInterval();
    _beat = _deriveBeat();
    _remainingNotifier.value = _remaining;
    setState(() => _showingCard = false);
    _arm();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.read<Settings>();
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!_blinking && !_showingCard)
          ValueListenableBuilder<bool>(
            valueListenable: settings.eyeCare,
            builder: (context, eyeCareOn, child) {
              if (!eyeCareOn) return const SizedBox.shrink();
              return ValueListenableBuilder<bool>(
                valueListenable: settings.eyeCareCountdown,
                builder: (context, showCountdown, child) {
                  if (!showCountdown) return const SizedBox.shrink();
                  final media = MediaQuery.of(context);
                  final pill = GestureDetector(
                    onPanStart: (_) {
                      final box =
                          _countdownKey.currentContext?.findRenderObject()
                              as RenderBox?;
                      final stackBox = context
                          .findAncestorRenderObjectOfType<RenderStack>();
                      if (box != null && stackBox != null) {
                        final topLeft = box.localToGlobal(
                          Offset.zero,
                          ancestor: stackBox,
                        );
                        setState(() {
                          _countdownOffset ??= topLeft;
                          _draggingCountdown = true;
                        });
                      } else {
                        setState(() => _draggingCountdown = true);
                      }
                    },
                    onPanUpdate: (details) {
                      final stackBox = context
                          .findAncestorRenderObjectOfType<RenderStack>();
                      final pillBox =
                          _countdownKey.currentContext?.findRenderObject()
                              as RenderBox?;
                      final stackSize = stackBox?.size ?? media.size;
                      final pillSize = pillBox?.size ?? const Size(72, 24);
                      final minX = media.padding.left + 8.0;
                      final minY = media.padding.top + 8.0;
                      final maxX = math.max(
                        minX,
                        stackSize.width -
                            media.padding.right -
                            pillSize.width -
                            8.0,
                      );
                      final maxY = math.max(
                        minY,
                        stackSize.height -
                            media.padding.bottom -
                            pillSize.height -
                            8.0,
                      );
                      final defaultY = math.min(
                        maxY,
                        media.padding.top + kToolbarHeight + 8.0,
                      );
                      final base = _countdownOffset ?? Offset(maxX, defaultY);
                      final next = base + details.delta;
                      setState(() {
                        _countdownOffset = Offset(
                          next.dx.clamp(minX, maxX),
                          next.dy.clamp(minY, maxY),
                        );
                      });
                    },
                    onPanEnd: (_) => setState(() => _draggingCountdown = false),
                    onPanCancel: () =>
                        setState(() => _draggingCountdown = false),
                    child: Material(
                      type: MaterialType.transparency,
                      child: DecoratedBox(
                        key: const ValueKey('eyecare-countdown'),
                        decoration: BoxDecoration(
                          color: _draggingCountdown
                              ? Colors.black87
                              : Colors.black54,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          key: _countdownKey,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.visibility_outlined,
                                size: 12,
                                color: Colors.white70,
                              ),
                              const SizedBox(width: 4),
                              ValueListenableBuilder<Duration>(
                                valueListenable: _remainingNotifier,
                                builder: (context, remaining, child) {
                                  final totalSeconds = remaining.inSeconds
                                      .clamp(0, 360000);
                                  final mins = (totalSeconds ~/ 60)
                                      .toString()
                                      .padLeft(2, '0');
                                  final secs = (totalSeconds % 60)
                                      .toString()
                                      .padLeft(2, '0');
                                  return Text(
                                    '$mins:$secs',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                      decoration: TextDecoration.none,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                  if (_countdownOffset != null) {
                    return Positioned(
                      left: _countdownOffset!.dx,
                      top: _countdownOffset!.dy,
                      child: pill,
                    );
                  }
                  return Positioned(
                    top: media.padding.top + kToolbarHeight + 8,
                    right: media.padding.right + 8,
                    child: pill,
                  );
                },
              );
            },
          ),
        if (_blinking) _EyelidBlink(onDone: _onBlinkDone),
        if (_showingCard)
          _EyeCareReminderCard(
            intervalMinutes: _effectiveInterval().inMinutes,
            onDismiss: () => _dismissCard(),
            onSnooze: () => _dismissCard(nextDelay: const Duration(minutes: 5)),
          ),
      ],
    );
  }
}

class _EyeCareReminderCard extends StatelessWidget {
  const _EyeCareReminderCard({
    required this.intervalMinutes,
    required this.onDismiss,
    required this.onSnooze,
  });

  final int intervalMinutes;
  final VoidCallback onDismiss;
  final VoidCallback onSnooze;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String title = 'Time to rest your eyes'.tr;
    final String body =
        "You've been browsing for {minutes} min. Look 20 feet away for 20 seconds and blink gently."
            .trArgs({'minutes': '$intervalMinutes'});
    final String snoozeLabel = 'Snooze 5 min'.tr;
    final String doneLabel = 'Got it'.tr;

    return Positioned.fill(
      key: const ValueKey('eyecare-card'),
      child: GestureDetector(
        onTap: onDismiss,
        child: ColoredBox(
          color: Colors.black54,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: GestureDetector(
                onTap: () {},
                child: Card(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  elevation: 8,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Icon(
                            Icons.remove_red_eye_outlined,
                            size: 28,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          title,
                          style: theme.textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          body,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.textTheme.bodySmall?.color,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 18),
                        OverflowBar(
                          alignment: MainAxisAlignment.end,
                          overflowAlignment: OverflowBarAlignment.end,
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: onSnooze,
                              child: Text(snoozeLabel),
                            ),
                            FilledButton(
                              onPressed: onDismiss,
                              child: Text(doneLabel),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EyelidBlink extends StatefulWidget {
  const _EyelidBlink({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_EyelidBlink> createState() => _EyelidBlinkState();
}

class _EyelidBlinkState extends State<_EyelidBlink>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) widget.onDone();
      });

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _lidProgress(double t) {
    const double closeEnd = 0.4;
    const double holdEnd = 0.6;
    if (t < closeEnd) {
      return Curves.easeIn.transform(t / closeEnd);
    } else if (t < holdEnd) {
      return 1;
    }
    return 1 - Curves.easeOut.transform((t - holdEnd) / (1 - holdEnd));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final double closed = _lidProgress(_controller.value);
        return IgnorePointer(
          key: const ValueKey('eyecare-lid'),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: FractionallySizedBox(
                  widthFactor: 1,
                  heightFactor: closed,
                  child: const ColoredBox(color: Color(0xF2000000)),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  widthFactor: 1,
                  heightFactor: closed,
                  child: const ColoredBox(color: Color(0xF2000000)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
