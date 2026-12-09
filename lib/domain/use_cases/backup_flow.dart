import 'dart:convert';
import 'dart:typed_data';

import '../models/backup_decrypt_exception.dart';
import '../models/backup_status.dart';

export '../models/backup_decrypt_exception.dart' show BackupDecryptException;

/// Whether [bytes] look like an encrypted backup envelope, by peeking at
/// the JSON header only. Any parse failure reads as "not encrypted".
bool isEncryptedBackup(Uint8List bytes) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    return decoded is Map && decoded['encrypted'] == true;
  } catch (_) {
    return false;
  }
}

/// What the platform file picker returned.
sealed class BackupPick {
  const BackupPick();
}

class BackupPickCancelled extends BackupPick {
  const BackupPickCancelled();
}

class BackupPickUnreadable extends BackupPick {
  const BackupPickUnreadable();
}

class BackupPickReady extends BackupPick {
  const BackupPickReady(this.bytes);

  final Uint8List bytes;
}

/// Platform seam for choosing a backup file.
abstract interface class BackupFilePicker {
  Future<BackupPick> pick();
}

/// Platform seam for opening the system share sheet.
abstract interface class BackupSharer {
  Future<void> share(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
  });
}

/// Persistence seam for the backup payload — the domain never imports the
/// concrete repository or database.
abstract interface class BackupPort {
  /// Exports the whole database. A null/empty [passphrase] keeps the
  /// plaintext payload; otherwise an encrypted envelope is returned.
  Future<Uint8List> exportBackup({String? passphrase});

  /// Replaces all data with the backup in [bytes]. Encrypted bytes need
  /// their [passphrase] or they fail with a decrypt error.
  Future<int> importBackup(Uint8List bytes, {String? passphrase});

  /// Replaces all data with the pre-import snapshot. Returns the habit
  /// count; throws when no snapshot exists.
  Future<int> restoreLatestSnapshot();

  /// Creation date of the pre-import snapshot, or null when none exists.
  Future<DateTime?> latestSnapshotAt();

  /// The habit journal as CSV bytes (with BOM) for spreadsheet imports.
  Future<Uint8List> exportHabitLogsCsv();

  /// Deletes all user data including the pre-import snapshot.
  Future<void> eraseAllData();
}

/// Persistence seam for the last-export marker.
abstract interface class BackupStatusStore {
  Future<BackupStatus> read();

  Future<void> markExported(DateTime date);
}

/// The result of an export attempt.
sealed class BackupExportOutcome {
  const BackupExportOutcome();
}

class BackupExported extends BackupExportOutcome {
  const BackupExported();
}

class BackupExportFailed extends BackupExportOutcome {
  const BackupExportFailed(this.error);

  final Object error;
}

/// The result of an import attempt.
sealed class BackupImportOutcome {
  const BackupImportOutcome();
}

class BackupImported extends BackupImportOutcome {
  const BackupImported(this.habitCount);

  final int habitCount;
}

class BackupImportCancelled extends BackupImportOutcome {
  const BackupImportCancelled();
}

class BackupImportUnreadable extends BackupImportOutcome {
  const BackupImportUnreadable();
}

/// The file was encrypted and the passphrase was missing or wrong.
class BackupImportWrongPassphrase extends BackupImportOutcome {
  const BackupImportWrongPassphrase();
}

class BackupImportFailed extends BackupImportOutcome {
  const BackupImportFailed(this.error);

  final Object error;
}

/// Orchestrates everything around the bytes: pick a file, open the share
/// sheet, and record when a backup was last made.
///
/// [BackupPort] stays the owner of the database payload; this module owns
/// the flow, so the settings screen only starts it and maps the outcome to a
/// message.
class BackupFlow {
  BackupFlow({
    required this._service,
    required this._picker,
    required this._sharer,
    required this._statusStore,
    required this._clock,
  });

  final BackupPort _service;
  final BackupFilePicker _picker;
  final BackupSharer _sharer;
  final BackupStatusStore _statusStore;
  final DateTime Function() _clock;

  Future<BackupExportOutcome> exportBackup({String? passphrase}) async {
    try {
      final bytes = await _service.exportBackup(passphrase: passphrase);
      final encrypted = passphrase != null && passphrase.isNotEmpty;
      await _sharer.share(
        bytes,
        fileName: encrypted
            ? 'habitscape_backup_encrypted.json'
            : 'habitscape_backup.json',
        mimeType: 'application/json',
      );
      await _statusStore.markExported(_clock());
      return const BackupExported();
    } catch (error) {
      return BackupExportFailed(error);
    }
  }

  /// Shares the habit journal as CSV. Unlike a backup export this does not
  /// move the last-backup marker — a CSV is a reading copy, not a backup.
  Future<BackupExportOutcome> exportCsv() async {
    try {
      final bytes = await _service.exportHabitLogsCsv();
      await _sharer.share(
        bytes,
        fileName: 'habit_logs.csv',
        mimeType: 'text/csv',
      );
      return const BackupExported();
    } catch (error) {
      return BackupExportFailed(error);
    }
  }

  /// Step one of import: let the user choose a file. Split from
  /// [importPicked] so the screen can ask for a passphrase when the picked
  /// file turns out to be encrypted (see [isEncryptedBackup]).
  Future<BackupPick> pickBackup() async {
    try {
      return await _picker.pick();
    } catch (_) {
      return const BackupPickUnreadable();
    }
  }

  /// Step two of import: replace the database with an already-picked file.
  Future<BackupImportOutcome> importPicked(
    Uint8List bytes, {
    String? passphrase,
  }) async {
    try {
      final count = await _service.importBackup(bytes, passphrase: passphrase);
      return BackupImported(count);
    } on BackupDecryptException {
      return const BackupImportWrongPassphrase();
    } catch (error) {
      return BackupImportFailed(error);
    }
  }

  /// Restores the pre-import snapshot taken before the last import.
  Future<BackupImportOutcome> restoreLatestSnapshot() async {
    try {
      final count = await _service.restoreLatestSnapshot();
      return BackupImported(count);
    } on BackupDecryptException {
      return const BackupImportWrongPassphrase();
    } catch (error) {
      return BackupImportFailed(error);
    }
  }

  Future<DateTime?> latestSnapshotAt() => _service.latestSnapshotAt();

  Future<void> eraseAllData() => _service.eraseAllData();

  /// Pick-and-import in one call, kept for callers that do not need the
  /// passphrase detour.
  Future<BackupImportOutcome> importBackup() async {
    final pick = await pickBackup();
    return switch (pick) {
      BackupPickCancelled() => const BackupImportCancelled(),
      BackupPickUnreadable() => const BackupImportUnreadable(),
      BackupPickReady(:final bytes) => importPicked(bytes),
    };
  }
}
