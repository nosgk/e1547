import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show TableInfo, driftRuntimeOptions;
import 'package:drift_flutter/drift_flutter.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:path/path.dart';
import 'package:sqlite3/sqlite3.dart';

/// Keep in sync with [AppDatabase.schemaVersion].
const int supportedSchemaVersion = 12;

enum ImportSchemaGate { ok, tooNew, empty }

ImportSchemaGate classifyImportSchemaVersion(int? userVersion) {
  if (userVersion == null || userVersion == 0) {
    return ImportSchemaGate.empty;
  }
  if (userVersion > supportedSchemaVersion) {
    return ImportSchemaGate.tooNew;
  }
  return ImportSchemaGate.ok;
}

/// The tables a complete app database must have.
const Set<String> appTables = {
  'identities_table',
  'traits_table',
  'histories_table',
  'histories_identities_table',
  'follows_table',
  'follows_identities_table',
  'tasks_table',
  'tasks_identities_table',
  'query_storage_table',
  'file_cache_table',
};

const Set<String> importedCacheTables = {'query_storage_table'};

Future<String> pendingImportPath() async => '${await getAppDatabasePath()}.new';

Future<String> pendingImportMarkerPath() async =>
    '${await getAppDatabasePath()}.new.ok';

Future<String> pendingImportConfirmPath() async =>
    '${await getAppDatabasePath()}.new.confirmed';

Future<void> confirmStagedImport(
  String candidatePath,
  String confirmPath,
) async {
  await File(
    confirmPath,
  ).writeAsString(await fileHash(candidatePath), flush: true);
}

Future<bool> stagedImportConfirmed(
  String candidatePath,
  String markerPath,
  String confirmPath,
) async {
  final marker = File(markerPath);
  final confirm = File(confirmPath);
  if (!marker.existsSync()) return false;
  if (!confirm.existsSync()) return false;
  final validated = (await marker.readAsString()).trim();
  final consented = (await confirm.readAsString()).trim();
  if (validated.isEmpty || consented != validated) return false;
  return stagedImportVerified(candidatePath, markerPath);
}

Future<String> fileHash(String path) async {
  final sink = Sha256().newHashSink();
  await for (final chunk in File(path).openRead()) {
    sink.add(chunk);
  }
  sink.close();
  final digest = await sink.hash();
  return digest.bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
}

const int maxImportBytes = 256 * 1024 * 1024;

Future<bool> isEncryptedExport(String path) async {
  final file = File(path);
  if (await file.length() < databaseExportMagic.length) return false;
  final header = await file.openRead(0, databaseExportMagic.length).first;
  return hasDatabaseExportMagic(header);
}

Future<void> stampStagedImport(String candidatePath, String markerPath) async {
  await File(
    markerPath,
  ).writeAsString(await fileHash(candidatePath), flush: true);
}

Future<bool> stagedImportVerified(
  String candidatePath,
  String markerPath,
) async {
  if (!File(candidatePath).existsSync()) return false;
  final marker = File(markerPath);
  if (!marker.existsSync()) return false;
  final expected = (await marker.readAsString()).trim();
  if (expected.isEmpty) return false;
  return await fileHash(candidatePath) == expected;
}

Future<T> withIsolatedDatabase<T>(
  String name,
  String path,
  Future<T> Function(AppDatabase db) action,
) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  try {
    final db = AppDatabase(
      driftDatabase(
        name: name,
        native: DriftNativeOptions(databasePath: () async => path),
      ),
    );
    try {
      return await action(db);
    } finally {
      await db.close();
    }
  } finally {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = false;
  }
}

/// What an export keeps beyond the always-included accounts and hosts.
class ExportSelection {
  const ExportSelection({
    this.logins = false,
    this.history = true,
    this.follows = true,
    this.translationSettings = true,
  });

  /// Keep identity credentials (requires encryption password).
  final bool logins;

  /// Keep browsing histories.
  final bool history;

  /// Keep follows.
  final bool follows;

  /// Keep online translation service settings in `app_settings`.
  final bool translationSettings;
}

/// Drops every trigger from [path] through a bare sqlite3 connection before
/// Drift opens the database and runs migrations.
void stripForeignTriggers(String path) {
  final db = sqlite3.open(path);
  try {
    final triggers = db.select(
      "SELECT name FROM sqlite_master WHERE type = 'trigger'",
    );
    for (final row in triggers) {
      final name = row['name'] as String;
      final quoted = '"${name.replaceAll('"', '""')}"';
      db.execute('DROP TRIGGER IF EXISTS $quoted');
    }
  } finally {
    db.close();
  }
}

/// Sanitizes [db] according to [keep], drops untrusted triggers and caches,
/// cancels pending tasks, rebuilds cascade triggers, and vacuums free pages.
Future<void> sanitizeDatabase(
  AppDatabase db, {
  ExportSelection keep = const ExportSelection(),
}) async {
  final triggers = await db
      .customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'")
      .get();
  for (final row in triggers) {
    final name = row.read<String>('name');
    final quoted = '"${name.replaceAll('"', '""')}"';
    await db.customStatement('DROP TRIGGER IF EXISTS $quoted');
  }
  if (!keep.logins) {
    await IdentityRepository(db).removeCredentials();
  }
  if (!keep.history) {
    await db.customStatement('DELETE FROM histories_identities_table');
    await db.customStatement('DELETE FROM histories_table');
  }
  if (!keep.follows) {
    await db.customStatement('DELETE FROM follows_identities_table');
    await db.customStatement('DELETE FROM follows_table');
  }
  await db.customStatement(identityCascadeTriggers);
  await db.customStatement('DELETE FROM file_cache_table');
  for (final table in importedCacheTables) {
    await db.customStatement('DELETE FROM $table');
  }
  await db.customStatement(
    "UPDATE tasks_table SET status = 'canceled' "
    "WHERE status IN ('pending', 'running')",
  );
  await db.customStatement('VACUUM');
}

/// Produces a consistent, compacted snapshot of the live database via
/// `VACUUM INTO`.
Future<void> snapshotDatabase(
  AppDatabase sqlite,
  String dbPath,
  String targetPath,
) async {
  final dbFile = File(dbPath);
  if (!dbFile.existsSync()) {
    throw Exception('Database file does not exist');
  }
  await Directory(dirname(targetPath)).create(recursive: true);
  final targetFile = File(targetPath);
  if (targetFile.existsSync()) await targetFile.delete();
  try {
    await sqlite.customStatement('VACUUM INTO ?', [targetPath]);
  } on Exception {
    if (targetFile.existsSync()) await targetFile.delete();
    rethrow;
  }
}

/// Returns missing expected columns across all Drift schema tables.
Future<List<String>> schemaMismatches(AppDatabase db) async {
  final problems = <String>[];
  for (final entity in db.allSchemaEntities) {
    if (entity is! TableInfo) continue;
    final rows = await db
        .customSelect('PRAGMA table_info(${entity.entityName})')
        .get();
    final expected = entity.$columns.map((column) => column.$name).toSet();
    final actual = rows.map((row) => row.read<String>('name')).toSet();
    final missing = expected.difference(actual);
    if (missing.isNotEmpty) {
      problems.add('${entity.entityName} misses ${missing.join(', ')}');
    }
  }
  return problems;
}

typedef StagedImportResult = ({
  Set<String> hosts,
  Map<String, String>? preferences,
});

/// Stages, validates, and sanitizes an import candidate from [sourcePath].
///
/// Only encrypted backups unlocked with a password may pass [keepLogins] = true;
/// unencrypted imports always strip credentials.
Future<StagedImportResult> stageImportCandidate(
  String sourcePath, {
  bool keepLogins = false,
}) async {
  final newDbPath = await pendingImportPath();
  final newDbFile = File(newDbPath);
  if (newDbFile.existsSync()) await newDbFile.delete();
  final markerFile = File(await pendingImportMarkerPath());
  if (markerFile.existsSync()) await markerFile.delete();
  await File(sourcePath).copy(newDbPath);
  try {
    stripForeignTriggers(newDbPath);
    final result = await withIsolatedDatabase('import', newDbPath, (db) async {
      await db.customSelect('SELECT 1').get();
      final tables = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get();
      final present = tables.map((row) => row.read<String>('name')).toSet();
      final missing = appTables.difference(present);
      if (missing.isNotEmpty) {
        throw Exception('Missing app tables: ${missing.join(', ')}');
      }
      final incomplete = await schemaMismatches(db);
      if (incomplete.isNotEmpty) {
        throw Exception('Incomplete app schema: ${incomplete.join(', ')}');
      }
      final Set<String> hosts = await IdentityRepository(db).hosts();
      final Map<String, String>? preferences = await readPreferencesBackup(db);
      await sanitizeDatabase(db, keep: ExportSelection(logins: keepLogins));
      return (hosts: hosts, preferences: preferences);
    });
    await stampStagedImport(newDbPath, await pendingImportMarkerPath());
    return result;
  } on Exception {
    if (newDbFile.existsSync()) await newDbFile.delete();
    if (markerFile.existsSync()) await markerFile.delete();
    rethrow;
  }
}

/// Drops any staged import candidate and its validation/consent markers.
Future<void> discardStagedImport() async {
  for (final String path in [
    await pendingImportPath(),
    await pendingImportMarkerPath(),
    await pendingImportConfirmPath(),
  ]) {
    final file = File(path);
    if (file.existsSync()) await file.delete();
  }
}
