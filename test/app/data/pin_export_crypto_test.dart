import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart'
    show SecretBoxAuthenticationError;
import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('PIN hashing and backoff', () {
    test('hashes, verifies, caches, and rejects wrong PINs', () async {
      clearSessionVerification();
      final String hashed = await hashPin('4281');
      expect(isPinHash(hashed), isTrue);
      expect(needsRehash(hashed), isFalse);
      expect(needsRehash('4281'), isTrue);

      expect(await verifyPin('4281', hashed), isTrue);
      expect(await verifyPin('0000', hashed), isFalse);
      expect(await verifyPin('4281', '4281'), isTrue);
      expect(await verifyPin('1111', '4281'), isFalse);

      clearSessionVerification();
      expect(await verifyPin('4281', hashed), isTrue);
    });

    test('computes exponential backoff with free attempts and cap', () {
      expect(PinBackoff.delayFor(1), Duration.zero);
      expect(PinBackoff.delayFor(2), Duration.zero);
      expect(PinBackoff.delayFor(3), const Duration(seconds: 4));
      expect(PinBackoff.delayFor(4), const Duration(seconds: 8));
      expect(PinBackoff.delayFor(5), const Duration(seconds: 16));
      expect(PinBackoff.delayFor(10), const Duration(seconds: 60));
      expect(PinBackoff.delayFor(100), PinBackoff.maxDelay);
    });
  });

  group('Database export encryption & schema gate', () {
    test('encrypts and decrypts both in-memory and streaming files', () async {
      final Uint8List payload = Uint8List.fromList(
        utf8.encode('SQLite format 3\x00sample database backup bytes'),
      );
      final Uint8List encrypted = await encryptDatabaseExport(
        payload,
        'secret123',
      );
      expect(hasDatabaseExportMagic(encrypted), isTrue);

      final Uint8List decrypted = await decryptDatabaseExport(
        encrypted,
        'secret123',
      );
      expect(decrypted, payload);

      await expectLater(
        decryptDatabaseExport(encrypted, 'wrongpass'),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );

      final Directory temp = await Directory.systemTemp.createTemp('e1547_enc');
      addTearDown(() => temp.delete(recursive: true));
      final File src = File(p.join(temp.path, 'plain.db'))
        ..writeAsBytesSync(payload);
      final File dst = File(p.join(temp.path, 'enc.db'));
      await writeEncryptedDatabaseExport(
        input: src,
        output: dst,
        password: 'stream-password',
      );
      expect(await isEncryptedExport(dst.path), isTrue);
      final Uint8List streamPlain = await decryptDatabaseExport(
        await dst.readAsBytes(),
        'stream-password',
      );
      expect(streamPlain, payload);
    });

    test('classifies import schema versions safely', () {
      expect(classifyImportSchemaVersion(null), ImportSchemaGate.empty);
      expect(classifyImportSchemaVersion(0), ImportSchemaGate.empty);
      expect(
        classifyImportSchemaVersion(supportedSchemaVersion),
        ImportSchemaGate.ok,
      );
      expect(
        classifyImportSchemaVersion(supportedSchemaVersion + 1),
        ImportSchemaGate.tooNew,
      );
    });
  });
}
