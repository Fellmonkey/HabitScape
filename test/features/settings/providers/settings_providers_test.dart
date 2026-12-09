import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/database/app_database.dart';
import 'package:habitscape/core/database/database_provider.dart';
import 'package:habitscape/core/settings/shared_prefs.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/data/repositories/backup_repository.dart';
import 'package:habitscape/domain/use_cases/backup_flow.dart';
import 'package:habitscape/features/settings/providers/settings_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../fixtures/test_db.dart';
import '../../../fixtures/test_factories.dart';

const _lastBackupKey = 'last_backup_date';

void main() {
  late SharedPreferences prefs;
  late ProviderContainer container;
  late AppDatabase db;
  final today = DateTime.utc(2026, 11, 20);

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWith((_) async => prefs),
        databaseProvider.overrideWithValue(db),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test(
    'backupStatusProvider reports "no backup yet" on a fresh install',
    () async {
      final status = await container.read(backupStatusProvider.future);
      expect(status.hasBackup, isFalse);
      expect(status.isStale(today), isFalse);
    },
  );

  test('backupStatusProvider surfaces a stale backup after 30 days', () async {
    final old = today.subtract(const Duration(days: 40)).unixSeconds;
    await prefs.setInt(_lastBackupKey, old);

    final status = await container.read(backupStatusProvider.future);
    expect(status.hasBackup, isTrue);
    expect(status.isStale(today), isTrue);
  });

  test('eraseAllData removes the marker, the data and the snapshot', () async {
    await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Бег'));
    await db.backupSnapshotsDao.replaceLatest(
      createdAt: today.unixSeconds,
      payload: Uint8List.fromList([1, 2, 3]),
    );
    await prefs.setInt(_lastBackupKey, today.unixSeconds);
    expect(
      await container.read(preImportSnapshotProvider.future),
      today.toMidnight,
    );

    await container.read(backupActionsProvider.notifier).eraseAllData();

    expect(prefs.getInt(_lastBackupKey), isNull);
    expect(await db.habitsDao.getAllHabits(), isEmpty);
    expect(await db.backupSnapshotsDao.getLatest(), isNull);
    expect(
      (await container.read(backupStatusProvider.future)).hasBackup,
      isFalse,
    );
    expect(await container.read(preImportSnapshotProvider.future), isNull);
  });

  test('importPicked invalidates the snapshot provider', () async {
    await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Before'));
    final actions = container.read(backupActionsProvider.notifier);
    expect(await container.read(preImportSnapshotProvider.future), isNull);

    final other = createTestDatabase();
    await other.habitsDao.insertHabit(makeHabitCompanion(name: 'After'));
    final bytes = await BackupRepository(other).exportBackup();
    await other.close();

    final outcome = await actions.importPicked(bytes);

    expect(outcome, isA<BackupImported>());
    // The provider was invalidated, so re-reading sees the new snapshot
    // (stamped with the current day by the default clock).
    final snapshotAt = await container.read(preImportSnapshotProvider.future);
    expect(snapshotAt, DateTime.now().toMidnight);
    expect((await db.habitsDao.getAllHabits()).single.name, 'After');
  });
}
