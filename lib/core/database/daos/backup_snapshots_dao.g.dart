// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'backup_snapshots_dao.dart';

// ignore_for_file: type=lint
mixin _$BackupSnapshotsDaoMixin on DatabaseAccessor<AppDatabase> {
  $BackupSnapshotsTable get backupSnapshots => attachedDatabase.backupSnapshots;
  BackupSnapshotsDaoManager get managers => BackupSnapshotsDaoManager(this);
}

class BackupSnapshotsDaoManager {
  final _$BackupSnapshotsDaoMixin _db;
  BackupSnapshotsDaoManager(this._db);
  $$BackupSnapshotsTableTableManager get backupSnapshots =>
      $$BackupSnapshotsTableTableManager(
        _db.attachedDatabase,
        _db.backupSnapshots,
      );
}
