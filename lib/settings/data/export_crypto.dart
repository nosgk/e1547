import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography_flutter/cryptography_flutter.dart';
import 'package:meta/meta.dart';

/// Password-based AES-256-GCM encryption for database exports (version 1).
const String databaseExportMagic = 'E1547ENC';
const int databaseExportFormatVersion = 1;

const int _saltLength = 16;
const int _nonceLength = 12;
const int _headerLength =
    databaseExportMagic.length + 1 + _saltLength + _nonceLength;

@visibleForTesting
const int kdfIterations = 600000;
@visibleForTesting
const int legacyKdfIterations = 150000;

final AesGcm _cipher = FlutterAesGcm.with256bits();

/// Whether [bytes] starts with the encrypted database export header.
bool hasDatabaseExportMagic(List<int> bytes) {
  if (bytes.length < databaseExportMagic.length) return false;
  for (int i = 0; i < databaseExportMagic.length; i++) {
    if (bytes[i] != databaseExportMagic.codeUnitAt(i)) return false;
  }
  return true;
}

/// Encrypts [plaintext] with [password] into the version 1 export format.
Future<Uint8List> encryptDatabaseExport(
  Uint8List plaintext,
  String password,
) async {
  final salt = _randomBytes(_saltLength);
  final nonce = _cipher.newNonce();
  final key = await _deriveKey(password, salt);
  final box = await _cipher.encrypt(plaintext, secretKey: key, nonce: nonce);

  final builder = BytesBuilder();
  builder.add(ascii.encode(databaseExportMagic));
  builder.addByte(databaseExportFormatVersion);
  builder.add(salt);
  builder.add(nonce);
  builder.add(box.cipherText);
  builder.add(box.mac.bytes);
  return builder.toBytes();
}

/// Streams [input] through AES-256-GCM into the version 1 export format at
/// [output] on a background isolate without holding the entire file in memory.
Future<void> writeEncryptedDatabaseExport({
  required File input,
  required File output,
  required String password,
}) async {
  final salt = _randomBytes(_saltLength);
  final nonce = _randomBytes(_nonceLength);
  final keyBytes = await _deriveKey(password, salt);
  final key = await keyBytes.extract();
  await Isolate.run(() async {
    final header = BytesBuilder();
    header.add(ascii.encode(databaseExportMagic));
    header.addByte(databaseExportFormatVersion);
    header.add(salt);
    header.add(nonce);
    final sink = output.openWrite();
    try {
      sink.add(header.toBytes());
      List<int>? macBytes;
      final cipher = AesGcm.with256bits();
      await for (final chunk in cipher.encryptStream(
        input.openRead(),
        secretKey: key,
        nonce: nonce,
        onMac: (mac) => macBytes = mac.bytes,
      )) {
        sink.add(chunk);
      }
      final mac = macBytes;
      if (mac == null) {
        throw StateError('cipher did not produce authentication tag');
      }
      sink.add(mac);
      await sink.flush();
    } finally {
      await sink.close();
    }
  });
}

/// Decrypts an export produced by [encryptDatabaseExport] or
/// [writeEncryptedDatabaseExport].
Future<Uint8List> decryptDatabaseExport(
  Uint8List encrypted,
  String password,
) async {
  final magic = ascii.encode(databaseExportMagic);
  if (encrypted.length < _headerLength || !hasDatabaseExportMagic(encrypted)) {
    throw const FormatException('Not an encrypted database export');
  }
  if (encrypted[magic.length] != databaseExportFormatVersion) {
    throw FormatException(
      'Unsupported export format version ${encrypted[magic.length]}',
    );
  }

  final salt = encrypted.sublist(
    magic.length + 1,
    magic.length + 1 + _saltLength,
  );
  final nonceStart = magic.length + 1 + _saltLength;
  final nonce = encrypted.sublist(nonceStart, nonceStart + _nonceLength);
  final data = encrypted.sublist(_headerLength);
  if (data.length < 16) {
    throw const FormatException('Encrypted database export is truncated');
  }
  final cipherText = data.sublist(0, data.length - 16);
  final mac = Mac(data.sublist(data.length - 16));

  try {
    final key = await _deriveKey(password, salt);
    final plain = await _cipher.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: key,
    );
    return Uint8List.fromList(plain);
  } on SecretBoxAuthenticationError {
    final key = await _deriveKey(password, salt, legacyKdfIterations);
    final plain = await _cipher.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: key,
    );
    return Uint8List.fromList(plain);
  }
}

Future<SecretKey> _deriveKey(
  String password,
  List<int> salt, [
  int iterations = kdfIterations,
]) async {
  final bytes = await Isolate.run(() async {
    final kdf = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    final key = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
    return key.extractBytes();
  });
  return SecretKeyData(bytes);
}

Uint8List _randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}
