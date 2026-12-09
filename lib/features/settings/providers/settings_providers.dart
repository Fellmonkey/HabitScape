import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import '../../../core/settings/shared_prefs.dart';
import '../../../core/settings/today.dart';
import '../../../core/utils/date_helpers.dart';
import '../../../data/repository_providers.dart';
import '../../../data/services/backup_io.dart';
import '../../../data/services/external_link_launcher.dart';
import '../../../domain/models/backup_status.dart';
import '../../../domain/use_cases/backup_flow.dart';

/// Platform seam for opening external links. Screens never call the plugin.
final externalLinkLauncherProvider = Provider<ExternalLinkLauncher>((ref) {
  return const ExternalLinkLauncher();
});

// ── Backup flow ────────────────────────────────────────────────

final backupStatusStoreProvider = FutureProvider<BackupStatusStore>((
  ref,
) async {
  final prefs = await ref.watch(sharedPrefsProvider.future);
  return PrefsBackupStatusStore(prefs);
});

/// Last export + freshness, read from the single status store.
final backupStatusProvider = FutureProvider<BackupStatus>((ref) async {
  final store = await ref.watch(backupStatusStoreProvider.future);
  return store.read();
});

/// Creation date of the pre-import snapshot, or null when none exists.
/// Drives the "restore snapshot" tile, which only appears when there is
/// something to restore.
final preImportSnapshotProvider = FutureProvider<DateTime?>((ref) async {
  final backup = ref.watch(repositoriesProvider).backup;
  return backup.latestSnapshotAt();
});

/// The screen's only entry point for export/import.
final backupFlowProvider = FutureProvider<BackupFlow>((ref) async {
  final store = await ref.watch(backupStatusStoreProvider.future);
  return BackupFlow(
    service: ref.watch(repositoriesProvider).backup,
    picker: const PlatformBackupFilePicker(),
    sharer: const PlatformBackupSharer(),
    statusStore: store,
    clock: () => dateFromUnix(ref.read(todayProvider)),
  );
});

/// Command surface around the flow. It owns cache invalidation after a
/// successful export, so screens only map the outcome to a message.
final backupActionsProvider = NotifierProvider<BackupActions, void>(
  BackupActions.new,
);

class BackupActions extends Notifier<void> {
  @override
  void build() {}

  Future<BackupExportOutcome> export({String? passphrase}) async {
    final flow = await ref.read(backupFlowProvider.future);
    final outcome = await flow.exportBackup(passphrase: passphrase);
    if (outcome is BackupExported) ref.invalidate(backupStatusProvider);
    return outcome;
  }

  Future<BackupExportOutcome> exportCsv() async {
    final flow = await ref.read(backupFlowProvider.future);
    return flow.exportCsv();
  }

  Future<BackupPick> pickBackup() async {
    final flow = await ref.read(backupFlowProvider.future);
    return flow.pickBackup();
  }

  Future<BackupImportOutcome> importPicked(
    Uint8List bytes, {
    String? passphrase,
  }) async {
    final flow = await ref.read(backupFlowProvider.future);
    final outcome = await flow.importPicked(bytes, passphrase: passphrase);
    if (outcome is BackupImported) {
      ref.invalidate(preImportSnapshotProvider);
    }
    return outcome;
  }

  Future<BackupImportOutcome> restoreSnapshot() async {
    final flow = await ref.read(backupFlowProvider.future);
    return flow.restoreLatestSnapshot();
  }

  /// Wipes all data (including the snapshot) and the last-export marker,
  /// then drops the cached database/status/snapshot so reads never go stale.
  Future<void> eraseAllData() async {
    final flow = await ref.read(backupFlowProvider.future);
    await flow.eraseAllData();
    final prefs = await ref.read(sharedPrefsProvider.future);
    await prefs.remove(lastBackupKey);
    ref.invalidate(databaseProvider);
    ref.invalidate(backupStatusProvider);
    ref.invalidate(preImportSnapshotProvider);
  }

  /// Pick-and-import in one call, kept for callers that do not need the
  /// passphrase detour.
  Future<BackupImportOutcome> importBackup() async {
    final flow = await ref.read(backupFlowProvider.future);
    final outcome = await flow.importBackup();
    if (outcome is BackupImported) {
      ref.invalidate(preImportSnapshotProvider);
    }
    return outcome;
  }
}
