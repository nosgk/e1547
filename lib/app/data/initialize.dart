import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_flutter/drift_flutter.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

export 'package:e1547/logs/logs.dart' show LogErrors, Logs;
export 'package:e1547/settings/settings.dart' show AppInfo;
export 'package:window_manager/window_manager.dart' show WindowManager;

/// Initializes an AppInfo with default production values.
Future<void> initializeAppInfo() => AppInfo.initializePlatform(
  developer: 'nosgk',
  github: 'nosgk/e1547',
  discord: null,
  website: null,
  kofi: null,
  email: null,
  forumTopicId: null,
);

Future<String> getTemporaryAppDirectory() => getTemporaryDirectory().then(
  (dir) => join(dir.path, AppInfo.instance.appName),
);

Future<String> getAppDatabasePath() =>
    getApplicationSupportDirectory().then((dir) => join(dir.path, 'app.db'));

/// Initializes the logger used by the app with default production values.
Future<Logs> initializeLogger({
  String? path,
  String? postfix,
  List<LogPrinter>? printers,
  LogLevel? level,
}) async {
  setLogLevel(level ?? verboseLogLevel(verbose: false));
  path ??= await getTemporaryAppDirectory();

  final logFile = createLogFile(path, postfix);
  final logs = Logs(
    printers: [
      ...?printers,
      JsonLogPrinter(logFile),
      // Console output is debug-only: each debugPrint is a platform channel
      // call that competes with frame callbacks in release builds.
      if (kDebugMode) const ConsoleLogPrinter(),
    ],
  );

  logs.connect();

  registerFlutterErrorHandler(
    (error, trace) =>
        Logger('Flutter').error('Uncaught framework error', null, error, trace),
  );
  return logs;
}

LogLevel verboseLogLevel({required bool verbose}) {
  if (verbose) return LogLevel.trace;
  return kDebugMode ? LogLevel.debug : LogLevel.info;
}

File createLogFile(String directoryPath, String? postfix) {
  File logFile = File(
    join(
      directoryPath,
      '${logFileDateFormat.format(DateTime.now())}${postfix != null ? '.$postfix' : ''}$logFileExtension',
    ),
  );

  Directory dir = Directory(directoryPath);
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }
  List<({File file, DateTime date})> logFiles = [];
  for (final entity in dir.listSync().whereType<File>()) {
    if (!entity.path.endsWith(logFileExtension)) continue;
    try {
      logFiles.add((file: entity, date: LogFileInfo.parse(entity.path).date));
    } on FormatException {
      continue;
    }
  }

  logFiles.sort((a, b) => b.date.compareTo(a.date));

  if (logFiles.length > 50) {
    for (final old in logFiles.sublist(10)) {
      try {
        old.file.deleteSync();
      } on FileSystemException {
        continue;
      }
    }
  }

  return logFile;
}

/// Registers an error callback for uncaught exceptions and flutter errors.
void registerFlutterErrorHandler(
  void Function(Object error, StackTrace? trace) handler,
) {
  WidgetsFlutterBinding.ensureInitialized();
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    handler(error, stack);
    return false;
  };
  FlutterError.onError = (details) => handler(details.exception, details.stack);
}

/// Initializes the storages used by the app with default production values.
Future<AppStorage> initializeAppStorage() async {
  final String temporaryFiles = await getTemporaryAppDirectory();
  await completeDbImport();
  await loadTrustedRoots();
  await resolveSystemProxy();
  final AppDatabase sqlite = AppDatabase(
    driftDatabase(
      name: 'app',
      native: const DriftNativeOptions(
        shareAcrossIsolates: true,
        databasePath: getAppDatabasePath,
      ),
    ),
  );
  await discardLegacyFileCache();
  final preferences = await SharedPreferences.getInstance();
  final Stream<ConnectionStatus> connections = apiHostConnectionStream(
    resolveProxy: () async {
      await resolveSystemProxy();
      return systemProxy.value;
    },
    activeHost: () async {
      final IdentityRepository identities = IdentityRepository(sqlite);
      final int id = preferences.getInt('identity') ?? 1;
      final Identity? identity = await (identities.select(
        identities.identitiesTable,
      )..where((tbl) => tbl.id.equals(id))).getSingleOrNull();
      if (identity != null) {
        return normalizeHostUrl(identity.host);
      }
      final Identity? fallback = (await identities.page(
        page: 1,
        limit: 1,
      )).singleOrNull;
      return fallback == null ? null : normalizeHostUrl(fallback.host);
    },
  );
  final CachedQuery queryCache = CachedQuery.asNewInstance()
    ..configFlutter(
      config: const GlobalQueryConfig(
        staleDuration: Duration(minutes: 5),
        refetchOnResume: false,
        retryConfig: RetryConfig(
          maxRetries: 3,
          whenError: retryConnectionErrors,
        ),
      ),
      connectionStream: connections,
    );
  final ConnectionErrorSweeper sweeper = ConnectionErrorSweeper(
    cache: queryCache,
  )..attach(connections);
  return AppStorage(
    preferences: preferences,
    temporaryFiles: temporaryFiles,
    // TODO: query storage is disabled because a page of writes costs a frame
    queryCache: queryCache,
    sqlite: sqlite,
    connectionSweeper: sweeper,
  );
}

/// Predicate for [RetryConfig.whenError]: retries transport errors only.
FutureOr<bool> retryConnectionErrors(Object error, int attempt) =>
    isConnectionError(error);

Future<void> backfillOnboardingSeen(AppStorage storage) async {
  if (storage.preferences.getBool('onboardingSeen') ?? false) return;
  final identities = await IdentityRepository(storage.sqlite).all();
  final defaultHost = ClientFactory().createDefaultIdentity().host;
  final existing =
      identities.length > 1 ||
      identities.any((identity) => identity.host != defaultHost);
  if (existing) {
    await storage.preferences.setBool('onboardingSeen', true);
  }
}

class DatabaseImportException implements Exception {
  DatabaseImportException.from(this.inner);

  final Object inner;

  @override
  String toString() => '$runtimeType: $inner';
}

Future<void> stageDbImport(String source, String target) async {
  final File copy = await File(source).copy('$target.tmp');
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final AppDatabase staged = AppDatabase(
    driftDatabase(
      name: 'import',
      native: DriftNativeOptions(databasePath: () async => copy.path),
    ),
  );
  try {
    await staged.customSelect('SELECT 1').get();
  } on Exception catch (e) {
    await staged.close();
    await copy.delete();
    throw DatabaseImportException.from(e);
  } finally {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = false;
  }
  await staged.close();
  await copy.rename(target);
}

Future<void> completeDbImport() async {
  // Sweep leftover temporary export/import databases from interrupted runs.
  final String tempDir = await getTemporaryAppDirectory();
  for (final String name in [
    'e1547_import.db',
    'e1547_export.db',
    'e1547_export.db.enc',
  ]) {
    final String path = join(tempDir, name);
    for (final String suffix in ['', '-wal', '-shm', '-journal']) {
      final File leftover = File('$path$suffix');
      if (leftover.existsSync()) {
        try {
          await leftover.delete();
        } on FileSystemException {
          // Ignore races with other cleanup paths.
        }
      }
    }
  }
  final dbPath = await getAppDatabasePath();
  final newDbPath = await pendingImportPath();
  final markerPath = await pendingImportMarkerPath();
  final confirmPath = await pendingImportConfirmPath();
  final newDbFile = File(newDbPath);

  if (newDbFile.existsSync()) {
    if (!await stagedImportConfirmed(newDbPath, markerPath, confirmPath)) {
      Logger('Storage').warn('Discarded an unconfirmed staged import');
      await discardStagedImport();
      return;
    }
    await swapDatabase(newDbFile, dbPath);
    await discardStagedImport();
  }
}

/// Installs [newDbFile] over [dbPath], preserving the previous database as
/// `app.db.bak` with automatic rollback if the swap fails midway.
Future<void> swapDatabase(File newDbFile, String dbPath) async {
  final logger = Logger('Storage');
  const companions = ['-wal', '-shm', '-journal'];
  final oldDbFile = File(dbPath);
  final backupPath = '$dbPath.bak';
  final backupFile = File(backupPath);
  final interrupted = !oldDbFile.existsSync() && backupFile.existsSync();
  try {
    if (!interrupted) {
      if (backupFile.existsSync()) await backupFile.delete();
      for (final suffix in companions) {
        final stale = File('$backupPath$suffix');
        if (stale.existsSync()) await stale.delete();
      }
      if (oldDbFile.existsSync()) {
        await oldDbFile.rename(backupPath);
        for (final suffix in companions) {
          final companion = File('$dbPath$suffix');
          if (!companion.existsSync()) continue;
          try {
            await companion.rename('$backupPath$suffix');
          } on FileSystemException {
            await companion.delete();
          }
        }
      }
    }
    for (final suffix in companions) {
      final stale = File('$dbPath$suffix');
      if (stale.existsSync()) await stale.delete();
    }
    try {
      await newDbFile.rename(dbPath);
    } on Exception {
      await newDbFile.copy(dbPath);
      await newDbFile.delete();
    }
  } on Exception catch (e, s) {
    if (!oldDbFile.existsSync() && backupFile.existsSync()) {
      try {
        await backupFile.rename(dbPath);
        for (final suffix in companions) {
          final companion = File('$backupPath$suffix');
          if (companion.existsSync()) {
            try {
              await companion.rename('$dbPath$suffix');
            } on FileSystemException {
              await companion.delete();
            }
          }
        }
      } on FileSystemException {
        // Nothing left to restore.
      }
    }
    logger.warn('Failed to install staged import', null, e, s);
  }
}

/// Reads `PRAGMA user_version` (header offset 60, big endian) without opening
/// the database. Returns null if [path] is not a SQLite 3 file.
Future<int?> readSqliteUserVersion(String path) async {
  final file = File(path);
  if (!file.existsSync()) return null;
  final handle = await file.open();
  try {
    final header = await handle.read(64);
    if (header.length < 64) return null;
    if (String.fromCharCodes(header.take(15)) != 'SQLite format 3') return null;
    return ByteData.sublistView(header, 60, 64).getUint32(0);
  } finally {
    await handle.close();
  }
}

/// Returns an initialized WindowManager or null the current Platform is unsupported.
Future<WindowManager?> initializeWindowManager() async {
  if ([Platform.isWindows, Platform.isLinux, Platform.isMacOS].any((e) => e)) {
    WindowManager manager = WindowManager.instance;
    await manager.ensureInitialized();
    return manager;
  }
  return null;
}
