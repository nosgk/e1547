import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart'
    show SecretBoxAuthenticationError;
import 'package:e1547/app/app.dart';
import 'package:e1547/app/widget/initialize.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:file_picker/file_picker.dart';
import 'package:filesize/filesize.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:path/path.dart';

typedef DatabaseInfo = ({String name, String size});

final _logger = Logger('DbManagement');

class DatabaseManagementPage extends StatelessWidget {
  const DatabaseManagementPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(leading: CloseButton()),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ListView(
          padding: defaultActionListPadding.add(
            LimitedWidthLayout.of(context).padding,
          ),
          children: const [
            DatabaseInfoDisplay(),
            SizedBox(height: 64),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Card(
                child: Column(
                  children: [DatabaseExportTile(), DatabaseImportTile()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DatabaseInfoDisplay extends StatelessWidget {
  const DatabaseInfoDisplay({super.key});

  Future<DatabaseInfo> _loadDatabaseInfo() async {
    final dbPath = await getAppDatabasePath();
    final dbFile = File(dbPath);

    final name = dbPath.split(Platform.pathSeparator).last;
    final size = dbFile.existsSync()
        ? filesize(dbFile.lengthSync())
        : 'Unknown'.tr;

    return (name: name, size: size);
  }

  @override
  Widget build(BuildContext context) {
    return SubFuture<DatabaseInfo>(
      create: _loadDatabaseInfo,
      builder: (context, snapshot) {
        final dbInfo =
            snapshot.data ??
            (snapshot.error != null
                ? (name: 'Error loading database'.tr, size: 'N/A'.tr)
                : (name: 'Loading...'.tr, size: '...'));

        return Center(
          child: Column(
            children: [
              const SizedBox(height: 32),
              CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.surface,
                foregroundColor: Theme.of(context).colorScheme.primary,
                radius: 64,
                child: const Icon(Icons.storage, size: 64),
              ),
              const SizedBox(height: 16),
              Text(dbInfo.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Dimmed(
                child: Text(
                  dbInfo.size,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        );
      },
    );
  }
}

class DatabaseExportTile extends StatelessWidget {
  const DatabaseExportTile({super.key});

  Future<(ExportSelection, String)?> _showExportDialog(BuildContext context) {
    bool logins = false;
    bool history = true;
    bool follows = true;
    bool includeTranslation = true;
    bool obscure = true;
    String password = '';

    return showDialog<(ExportSelection, String)>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final bool passwordTooShort =
              password.isNotEmpty && password.length < 4;
          final bool needsPassword =
              (logins && password.isEmpty) || passwordTooShort;
          return AlertDialog(
            title: Text('Export Database'.tr),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Choose what to include in the backup copy. Set a password to encrypt the file with AES-256-GCM.'
                          .tr,
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('Include logins & secrets'.tr),
                      subtitle: Text('Requires an encryption password'.tr),
                      value: logins,
                      onChanged: (value) =>
                          setState(() => logins = value ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('Include browsing history'.tr),
                      value: history,
                      onChanged: (value) =>
                          setState(() => history = value ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('Include follows'.tr),
                      value: follows,
                      onChanged: (value) =>
                          setState(() => follows = value ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('Include translation service settings'.tr),
                      subtitle: Text(
                        'Unchecked exports default translation settings'.tr,
                      ),
                      value: includeTranslation,
                      onChanged: (value) =>
                          setState(() => includeTranslation = value ?? true),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      obscureText: obscure,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: 'Encryption password (optional)'.tr,
                        helperText: 'Leave empty for an unencrypted backup'.tr,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscure
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                          onPressed: () => setState(() => obscure = !obscure),
                        ),
                      ),
                      onChanged: (value) => setState(() => password = value),
                    ),
                    if (passwordTooShort)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Password must be at least 4 characters'.tr,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      )
                    else if (needsPassword)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Set a password to include account logins'.tr,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text('CANCEL'.tr),
              ),
              FilledButton(
                onPressed: needsPassword
                    ? null
                    : () => Navigator.of(context).pop((
                        ExportSelection(
                          logins: logins,
                          history: history,
                          follows: follows,
                          translationSettings: includeTranslation,
                        ),
                        password,
                      )),
                child: Text('EXPORT'.tr),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportDatabase(BuildContext context) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final AppDatabase sqlite = context.read<AppStorage>().sqlite;

    final choice = await _showExportDialog(context);
    if (choice == null) return;
    final (ExportSelection selection, String password) = choice;
    if (!context.mounted) return;

    File? tempFile;
    bool progressOpen = false;
    try {
      _showBlockingProgressDialog(context, 'Exporting database...'.tr);
      progressOpen = true;

      final dbPath = await getAppDatabasePath();
      final tempDir = await getTemporaryAppDirectory();
      final tempPath = join(tempDir, 'e1547_export.db');
      await snapshotDatabase(sqlite, dbPath, tempPath);
      tempFile = File(tempPath);

      final bool encrypted = password.isNotEmpty;
      await withIsolatedDatabase('export-sanitize', tempPath, (db) async {
        await writePreferencesBackup(
          db,
          includeTranslationSettings: selection.translationSettings,
          includeSensitiveKeys: encrypted && selection.logins,
        );
        await sanitizeDatabase(db, keep: selection);
      });

      final bool desktop =
          Platform.isLinux || Platform.isWindows || Platform.isMacOS;
      Uint8List? outputBytes;
      String? outputFile;

      if (desktop && encrypted) {
        outputFile = await FilePicker.platform.saveFile(
          dialogTitle: 'Export Database'.tr,
          fileName: 'e1547_database_backup.db',
          type: FileType.custom,
          allowedExtensions: ['db'],
        );
        if (outputFile != null) {
          final target = File(outputFile);
          try {
            await writeEncryptedDatabaseExport(
              input: tempFile,
              output: target,
              password: password,
            );
          } on Object {
            if (target.existsSync()) {
              await target.delete();
            }
            rethrow;
          }
        }
        await tempFile.delete();
        tempFile = null;
      } else if (encrypted) {
        final encryptedTemp = File(join(tempDir, 'e1547_export.db.enc'));
        try {
          await writeEncryptedDatabaseExport(
            input: tempFile,
            output: encryptedTemp,
            password: password,
          );
          await tempFile.delete();
          tempFile = null;
          outputBytes = await encryptedTemp.readAsBytes();
        } finally {
          if (encryptedTemp.existsSync()) {
            await encryptedTemp.delete();
          }
        }
      } else if (!desktop) {
        outputBytes = await tempFile.readAsBytes();
        await tempFile.delete();
        tempFile = null;
      }

      if (!encrypted || !desktop) {
        outputFile = await FilePicker.platform.saveFile(
          dialogTitle: 'Export Database'.tr,
          fileName: 'e1547_database_backup.db',
          type: FileType.custom,
          allowedExtensions: ['db'],
          bytes: outputBytes,
        );
        if (outputFile != null && outputBytes == null && tempFile != null) {
          try {
            await tempFile.copy(outputFile);
          } on Object {
            final target = File(outputFile);
            if (target.existsSync()) await target.delete();
            rethrow;
          }
        }
      }

      if (progressOpen) {
        navigator.pop();
        progressOpen = false;
      }
      if (outputFile != null) {
        messenger.showSnackBar(
          SnackBar(content: Text('Database exported successfully'.tr)),
        );
      }
    } on Exception catch (e) {
      if (progressOpen) navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('Export failed'.tr)));
      _logger.warn('Database export failed', null, e);
    } finally {
      if (tempFile != null && tempFile.existsSync()) {
        try {
          await tempFile.delete();
        } on FileSystemException {
          // Ignore cleanup race.
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.file_upload),
      title: Text('Export'.tr),
      subtitle: Text(
        'Save a backup copy of your database and settings'.tr,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _exportDatabase(context),
    );
  }
}

class DatabaseImportTile extends StatelessWidget {
  const DatabaseImportTile({super.key});

  static const int _maxDecryptAttempts = 5;

  Future<void> _importDatabase(BuildContext context) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await _showImportWarning(context);
    if (!confirmed) return;

    File? decryptedFile;
    bool progressOpen = false;
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Import Database'.tr,
        type: Platform.isIOS ? FileType.any : FileType.custom,
        allowedExtensions: Platform.isIOS ? null : ['db'],
      );

      final path = result?.files.single.path;
      if (path == null) return;
      if (!context.mounted) return;

      String sourcePath = path;
      bool wasEncrypted = false;
      if (await isEncryptedExport(path)) {
        wasEncrypted = true;
        if (await File(path).length() > maxImportBytes) {
          messenger.showSnackBar(
            SnackBar(content: Text('Backup file is too large to import'.tr)),
          );
          return;
        }
        bool wrongPassword = false;
        int attempts = 0;
        while (true) {
          if (!context.mounted) return;
          final password = await _showPasswordPrompt(
            context,
            title: 'Encrypted Backup'.tr,
            label: 'Backup password'.tr,
            confirm: 'Unlock'.tr,
            warning: wrongPassword
                ? 'Wrong password, please try again'.tr
                : null,
          );
          if (password == null) return;
          try {
            final plain = await decryptDatabaseExport(
              await File(path).readAsBytes(),
              password,
            );
            final tempPath = join(
              await getTemporaryAppDirectory(),
              'e1547_import.db',
            );
            await Directory(dirname(tempPath)).create(recursive: true);
            decryptedFile = File(tempPath);
            if (decryptedFile.existsSync()) await decryptedFile.delete();
            await decryptedFile.writeAsBytes(plain);
            sourcePath = tempPath;
            break;
          } on SecretBoxAuthenticationError {
            attempts++;
            if (attempts >= _maxDecryptAttempts) {
              messenger.showSnackBar(
                SnackBar(content: Text('Too many wrong password attempts'.tr)),
              );
              return;
            }
            wrongPassword = true;
          }
        }
        if (!context.mounted) return;
      }

      if (await File(sourcePath).length() > maxImportBytes) {
        messenger.showSnackBar(
          SnackBar(content: Text('Backup file is too large to import'.tr)),
        );
        return;
      }

      final int? version = await readSqliteUserVersion(sourcePath);
      switch (classifyImportSchemaVersion(version)) {
        case ImportSchemaGate.tooNew:
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'This backup was created by a newer app version'.tr,
              ),
            ),
          );
          return;
        case ImportSchemaGate.empty:
          messenger.showSnackBar(
            SnackBar(content: Text('Not a valid e1547 database backup'.tr)),
          );
          return;
        case ImportSchemaGate.ok:
          break;
      }
      if (!context.mounted) return;

      _showBlockingProgressDialog(context, 'Importing database...'.tr);
      progressOpen = true;
      try {
        final StagedImportResult staged = await stageImportCandidate(
          sourcePath,
          keepLogins: wasEncrypted,
        );
        if (progressOpen) {
          navigator.pop();
          progressOpen = false;
        }
        if (context.mounted) {
          await _showRestartDialog(
            context,
            hosts: staged.hosts,
            preferences: staged.preferences,
            keptLogins: wasEncrypted,
          );
        }
      } on Exception catch (e) {
        await discardStagedImport();
        if (progressOpen) {
          navigator.pop();
          progressOpen = false;
        }
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Invalid database file: {error}'.trArgs({'error': '$e'}),
            ),
          ),
        );
        _logger.warn('Database validation failed', null, e);
      }
    } on Exception catch (e) {
      if (progressOpen) navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Import failed: {error}'.trArgs({'error': '$e'})),
        ),
      );
      _logger.warn('Database import failed', null, e);
    } finally {
      if (decryptedFile != null && decryptedFile.existsSync()) {
        try {
          await decryptedFile.delete();
        } on FileSystemException {
          // Ignore cleanup race.
        }
      }
    }
  }

  Future<bool> _showImportWarning(BuildContext context) => showDialog<bool>(
    context: context,
    builder: (context) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: AlertDialog(
          title: Text('Import Database'.tr),
          content: Text(
            'This will replace your current database. \n'
                    'All data will be lost. This cannot be undone!'
                .tr,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('CANCEL'.tr),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: Text('IMPORT'.tr),
            ),
          ],
        ),
      ),
    ),
  ).then((value) => value ?? false);

  Future<void> _showRestartDialog(
    BuildContext context, {
    required Set<String> hosts,
    required Map<String, String>? preferences,
    required bool keptLogins,
  }) async {
    bool restarting = false;
    final Set<String> foreignHosts = hosts.difference(knownSiteUrls);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: AlertDialog(
            title: Text('Restart Required'.tr),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('The app needs to restart to apply changes.'.tr),
                if (!keptLogins) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Account credentials were stripped from this unencrypted backup.'
                        .tr,
                  ),
                ],
                if (foreignHosts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'This backup contains custom hosts: {hosts}'.trArgs({
                      'hosts': foreignHosts.join(', '),
                    }),
                    style: TextStyle(
                      color: Theme.of(dialogContext).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(dialogContext);
                  await discardStagedImport();
                  if (!dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  messenger.showSnackBar(
                    SnackBar(content: Text('Database import cancelled'.tr)),
                  );
                },
                child: Text('CANCEL'.tr),
              ),
              FilledButton(
                onPressed: () async {
                  restarting = true;
                  await confirmStagedImport(
                    await pendingImportPath(),
                    await pendingImportConfirmPath(),
                  );
                  if (preferences != null) {
                    await applyPreferencesBackup(preferences);
                  }
                  if (!dialogContext.mounted) return;
                  AppInit.of(dialogContext).reinitialize();
                },
                child: Text('RESTART NOW'.tr),
              ),
            ],
          ),
        ),
      ),
    );
    if (!restarting) {
      await discardStagedImport();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.file_download),
      title: Text('Import'.tr),
      subtitle: Text(
        'Replace current database with imported one'.tr,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _importDatabase(context),
    );
  }
}

void _showBlockingProgressDialog(BuildContext context, String message) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(4),
              child: SizedBox(
                height: 28,
                width: 28,
                child: HexagonalLoadingIndicator(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(message),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<String?> _showPasswordPrompt(
  BuildContext context, {
  required String title,
  required String label,
  required String confirm,
  String? warning,
}) {
  final TextEditingController controller = TextEditingController();
  bool obscure = true;
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (warning != null) ...[
              Row(
                children: [
                  Icon(
                    Icons.warning_amber,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      warning,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: controller,
              obscureText: obscure,
              autocorrect: false,
              enableSuggestions: false,
              autofocus: true,
              onSubmitted: (_) => Navigator.of(context).pop(controller.text),
              decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(
                    obscure
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(() => obscure = !obscure),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('CANCEL'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(confirm),
          ),
        ],
      ),
    ),
  ).whenComplete(controller.dispose);
}
