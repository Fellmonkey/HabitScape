import 'package:drift/drift.dart';

import '../../../domain/models/entities.dart';

import '../app_database.dart';
import '../tables.dart';

part 'backup_snapshots_dao.g.dart';

@DriftAccessor(tables: [BackupSnapshots])
class BackupSnapshotsDao extends DatabaseAccessor<AppDatabase>
    with _$BackupSnapshotsDaoMixin {
  BackupSnapshotsDao(super.db);

  /// Replaces the single snapshot slot with [payload] (delete-all + insert
  /// in one transaction), so storage stays bounded at one snapshot.
  Future<void> replaceLatest({
    required int createdAt,
    required Uint8List payload,
  }) {
    return db.transaction(() async {
      await delete(backupSnapshots).go();
      await into(backupSnapshots).insert(
        BackupSnapshotsCompanion.insert(createdAt: createdAt, payload: payload),
      );
    });
  }

  /// The latest snapshot, or null when none exists.
  Future<BackupSnapshot?> getLatest() async {
    final rows =
        await (select(backupSnapshots)
              ..orderBy([(s) => OrderingTerm.desc(s.createdAt)])
              ..limit(1))
            .get();
    return rows.isEmpty ? null : rows.first;
  }

  /// Creation stamp of the latest snapshot without loading its payload
  /// (the settings tile only needs the date).
  Future<int?> getLatestCreatedAt() async {
    final latest = backupSnapshots.createdAt.max();
    final query = selectOnly(backupSnapshots)..addColumns([latest]);
    final row = await query.getSingle();
    return row.read(latest);
  }

  /// Deletes the snapshot (erase-all-data path).
  Future<int> clear() => delete(backupSnapshots).go();
}
