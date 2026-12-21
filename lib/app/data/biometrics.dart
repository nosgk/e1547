import 'dart:io';

import 'package:e1547/logs/logs.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';

/// The state of the device's biometric hardware.
enum BiometricAvailability { none, unenrolled, ready }

const int _biometricSuccess = 0;

/// Probes device biometric availability, cross-checking `local_auth` with the
/// native Android `e1547/biometrics` fallback for Android 7–9 compatibility.
Future<BiometricAvailability> biometricAvailability({bool? android}) async {
  final Logger log = Logger('biometrics');
  final bool onAndroid = android ?? Platform.isAndroid;
  bool hardware = false;
  bool enrolled = false;
  try {
    final LocalAuthentication localAuth = LocalAuthentication();
    hardware = await localAuth.canCheckBiometrics;
    enrolled = (await localAuth.getAvailableBiometrics()).isNotEmpty;
  } on Object catch (error, stackTrace) {
    log.warn(
      'local_auth probe failed',
      {'hardware': hardware, 'enrolled': enrolled},
      error,
      stackTrace,
    );
  }
  if (onAndroid) {
    try {
      final Map<Object?, Object?>? state = await const MethodChannel(
        'e1547/biometrics',
      ).invokeMethod<Map<Object?, Object?>>('fingerprintState');
      if (state != null) {
        bool? flag(Object? key) => switch (state[key]) {
          bool value => value,
          _ => null,
        };
        int? code(Object? key) => switch (state[key]) {
          int value => value,
          _ => null,
        };
        final int enrolledCount = code('enrolledCount') ?? 0;
        final int weak = code('weak') ?? -1;
        final int strong = code('strong') ?? -1;
        final bool frameworkHardware = flag('frameworkHardware') == true;
        final bool frameworkEnrolled = flag('frameworkEnrolled') == true;
        final bool nativeHardware =
            flag('hardware') == true ||
            weak == _biometricSuccess ||
            frameworkHardware;
        final bool nativeEnrolled =
            flag('enrolled') == true ||
            enrolledCount > 0 ||
            weak == _biometricSuccess ||
            strong == _biometricSuccess ||
            frameworkEnrolled;
        hardware = hardware || nativeHardware;
        enrolled = enrolled || nativeEnrolled;
      }
    } on Object catch (error, stackTrace) {
      log.warn('native fingerprint probe failed', null, error, stackTrace);
    }
  }
  return enrolled
      ? BiometricAvailability.ready
      : hardware
      ? BiometricAvailability.unenrolled
      : BiometricAvailability.none;
}

/// Re-probes biometric availability when the app returns to the foreground.
class BiometricsWatcher extends ValueNotifier<BiometricAvailability?>
    with WidgetsBindingObserver {
  BiometricsWatcher({Future<BiometricAvailability> Function()? probe})
    : _probe = probe ?? biometricAvailability,
      super(null) {
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  final Future<BiometricAvailability> Function() _probe;
  int _pending = 0;

  Future<void> refresh() async {
    final int stamp = ++_pending;
    final BiometricAvailability availability = await _probe();
    if (stamp == _pending) value = availability;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
