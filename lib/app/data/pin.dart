import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

/// Whether the lock screen currently covers the app.
///
/// The lock screen is not a route, so shortcuts, deep links, and notifications
/// read this flag to stay inert while the lock is up.
final ValueNotifier<bool> appLocked = ValueNotifier(false);

const String pinHashPrefix = 'e1547pin1';
const int pinHashIterations = 30000;
const int _saltLength = 16;

const int _minIterations = 1000;
const int _maxIterations = 300000;
const int _minSaltLength = 8;
const int _minHashLength = 32;

Pbkdf2 _kdfFor(int iterations, int bits) =>
    Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: bits);

class _SessionVerification {
  const _SessionVerification(
    this.pin,
    this.iterations,
    this.salt,
    this.derivation,
  );

  final String pin;
  final int iterations;
  final Uint8List salt;
  final Uint8List derivation;
}

_SessionVerification? _session;

/// Drops the session verification cache (e.g. when the PIN is removed).
void clearSessionVerification() {
  _session = null;
}

/// Whether [stored] is a hashed PIN rather than a legacy plaintext one.
bool isPinHash(String stored) => stored.startsWith('$pinHashPrefix\$');

/// Hashes [pin] into `e1547pin1$<iterations>$<salt>$<hash>` on a background
/// isolate using PBKDF2-HMAC-SHA256.
Future<String> hashPin(String pin) async {
  final salt = _randomBytes(_saltLength);
  final bytes = await Isolate.run(() async {
    final kdf = _kdfFor(pinHashIterations, 256);
    final key = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: salt,
    );
    return key.extractBytes();
  });
  _session = _SessionVerification(
    pin,
    pinHashIterations,
    salt,
    Uint8List.fromList(bytes),
  );
  return [
    pinHashPrefix,
    '$pinHashIterations',
    base64Encode(salt),
    base64Encode(bytes),
  ].join(r'$');
}

/// The iteration count recorded in a hashed PIN, or null for legacy plaintext.
int? pinHashIterationsOf(String stored) {
  if (!isPinHash(stored)) return null;
  final parts = stored.split(r'$');
  if (parts.length < 2) return null;
  return int.tryParse(parts[1]);
}

/// Whether a stored PIN should be rehashed once verified.
bool needsRehash(String stored) =>
    pinHashIterationsOf(stored) != pinHashIterations;

/// Verifies [pin] against [stored] (salted PBKDF2 hash or legacy plaintext).
Future<bool> verifyPin(String pin, String stored) async {
  if (!isPinHash(stored)) {
    return pin == stored;
  }
  final parts = stored.split(r'$');
  if (parts.length != 4) return false;
  final int? iterations = int.tryParse(parts[1]);
  if (iterations == null ||
      iterations < _minIterations ||
      iterations > _maxIterations) {
    return false;
  }
  final Uint8List salt;
  final Uint8List expected;
  try {
    salt = base64Decode(parts[2]);
    expected = base64Decode(parts[3]);
  } on FormatException {
    return false;
  }
  if (salt.length < _minSaltLength || expected.length < _minHashLength) {
    return false;
  }
  final _SessionVerification? cached = _session;
  if (cached != null &&
      cached.pin == pin &&
      cached.iterations == iterations &&
      _constantTimeEquals(cached.salt, salt) &&
      _constantTimeEquals(cached.derivation, expected)) {
    return true;
  }
  final actual = await Isolate.run(() async {
    final kdf = _kdfFor(iterations, expected.length * 8);
    final key = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: salt,
    );
    return key.extractBytes();
  });
  final bool match = _constantTimeEquals(actual, expected);
  if (match) {
    _session = _SessionVerification(
      pin,
      iterations,
      salt,
      Uint8List.fromList(actual),
    );
  }
  return match;
}

/// Lockout backoff policy for consecutive failed PIN attempts.
abstract final class PinBackoff {
  static const int freeAttempts = 2;
  static const int _baseSeconds = 4;
  static const int _capSeconds = 60;
  static const Duration maxDelay = Duration(seconds: _capSeconds);

  static Duration delayFor(int failures) {
    if (failures <= freeAttempts) return Duration.zero;
    final int exponent = min(failures - freeAttempts, 8);
    final seconds = _baseSeconds * (1 << (exponent - 1));
    return Duration(seconds: min(_capSeconds, seconds));
  }

  static int nextUntil(int? previous, int failures, DateTime now) {
    final fresh = now.add(delayFor(failures)).millisecondsSinceEpoch;
    if (previous == null || previous <= 0) return fresh;
    return previous > fresh ? previous : fresh;
  }
}

Uint8List _randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}

bool _constantTimeEquals(List<int> a, List<int> b) {
  if (a.isEmpty || b.isEmpty) return false;
  int diff = a.length ^ b.length;
  for (int i = 0; i < a.length && i < b.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
