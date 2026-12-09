import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/entities.dart';
import 'connection/connection.dart';
import 'daos/backup_snapshots_dao.dart';
import 'daos/day_notes_dao.dart';
import 'daos/habit_logs_dao.dart';
import 'daos/habits_dao.dart';
import 'daos/letters_dao.dart';
import 'daos/monthly_goals_dao.dart';
import 'daos/weekly_intentions_dao.dart';
import 'enums.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// One named migration step: raises the schema to [to] when the database is
/// older. Steps that add a column to a table that may predate the table
/// receive the starting version ([from]) to decide whether the table already
/// existed.
class _MigrationStep {
  const _MigrationStep(this.to, this.name, this.run);

  final int to;
  final String name;
  final Future<void> Function(Migrator m, int from) run;
}

@DriftDatabase(
  tables: [
    Habits,
    HabitLogs,
    DayNotes,
    MonthlyGoals,
    Letters,
    WeeklyIntentions,
    BackupSnapshots,
  ],
  daos: [
    HabitsDao,
    HabitLogsDao,
    DayNotesDao,
    MonthlyGoalsDao,
    LettersDao,
    WeeklyIntentionsDao,
    BackupSnapshotsDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(openAppDatabase());

  /// Test constructor creating an in-memory database.
  AppDatabase.test(super.executor);

  @override
  int get schemaVersion => 13;

  /// The upgrade chain as an ordered list of named steps, one per version.
  /// `onUpgrade` just runs every step whose target is ahead of the current
  /// version.
  List<_MigrationStep> get _steps => [
    _MigrationStep(2, 'legacy fail to pending', _legacyFailToPending),
    _MigrationStep(3, 'create day notes', _createDayNotes),
    _MigrationStep(4, 'index habit logs by habit and date', _indexHabitLogs),
    _MigrationStep(
      5,
      'add monthly goals and note quality',
      _addGoalsAndQuality,
    ),
    _MigrationStep(6, 'make habit log upserts unique', _uniqueHabitLogs),
    _MigrationStep(7, 'rename garden icon column', _renameGardenIcon),
    _MigrationStep(8, 'create letters', _createLetters),
    _MigrationStep(9, 'add letters reaction', _addLettersReaction),
    _MigrationStep(10, 'add letters reply', _addLettersReply),
    _MigrationStep(11, 'create weekly intentions', _createWeeklyIntentions),
    _MigrationStep(12, 'index habit logs by date', _indexHabitLogsByDate),
    _MigrationStep(13, 'numeric habits, ordering, snapshots', _toV13),
  ];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // Each step runs in its own transaction: a step either lands completely
      // or not at all, and drift bumps user_version between steps. Without
      // this, an interrupted upgrade would re-run the same step against an
      // already-modified schema next launch.
      await customStatement('PRAGMA foreign_keys = OFF');
      await m.runMigrationSteps(
        from: from,
        to: to,
        steps: (currentVersion, database) => database.transaction(() async {
          final migrator = Migrator(database);
          final step = _steps.firstWhere((s) => s.to == currentVersion + 1);
          await step.run(migrator, from);
          // Tell runMigrationSteps which schema version this step reached; it
          // persists user_version before advancing to the next step.
          return currentVersion + 1;
        }),
      );
      if (kDebugMode) {
        final wrongForeignKeys = await customSelect('PRAGMA foreign_key_check')
            .get();
        assert(wrongForeignKeys.isEmpty, '$wrongForeignKeys');
      }
      await customStatement('PRAGMA foreign_keys = ON');
    },
    // SQLite leaves foreign keys off by default. Without this, the
    // ON DELETE CASCADE on habit_logs.habit_id is a no-op and deleting a
    // habit leaves orphaned logs. beforeOpen runs outside transactions, so
    // it also covers the backup-import transaction.
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// v1 → v2: legacy "fail" status becomes "pending".
  Future<void> _legacyFailToPending(Migrator m, int from) async {
    await m.database.customStatement(
      "UPDATE habit_logs SET status = 'pending' WHERE status = 'fail'",
    );
  }

  /// v2 → v3: new DayNotes table.
  Future<void> _createDayNotes(Migrator m, int from) => m.createTable(dayNotes);

  /// v3 → v4: index on habit_logs(habitId, date) for month queries.
  Future<void> _indexHabitLogs(Migrator m, int from) =>
      m.createIndex(idxHabitLogsHabitDate);

  /// v4 → v5: MonthlyGoals table + DayNotes.timeQuality column.
  Future<void> _addGoalsAndQuality(Migrator m, int from) async {
    await m.createTable(monthlyGoals);
    // DayNotes may already exist (v3/v4 era) without the column.
    if (from >= 3) {
      await m.addColumn(dayNotes, dayNotes.timeQuality);
    }
  }

  /// v5 → v6: unique (habitId, date) index for single upserts.
  Future<void> _uniqueHabitLogs(Migrator m, int from) async {
    // Deduplicate rows first — a unique index needs unique data.
    await m.database.customStatement(
      'DELETE FROM habit_logs WHERE id NOT IN '
      '(SELECT MIN(id) FROM habit_logs GROUP BY habit_id, date)',
    );
    await m.database.customStatement(
      'DROP INDEX IF EXISTS idx_habit_logs_habit_date',
    );
    await m.createIndex(idxHabitLogsHabitDate);
  }

  /// v6 → v7: rename garden's seed_archetype column to icon.
  Future<void> _renameGardenIcon(Migrator m, int from) async {
    await m.database.customStatement(
      'ALTER TABLE habits RENAME COLUMN seed_archetype TO icon',
    );
  }

  /// v7 → v8: new Letters table for time capsules. The table is created with
  /// the *current* schema (incl. reaction/reply), so the column migrations
  /// below must only run when the table already existed without those columns
  /// (v8 / v9 era).
  Future<void> _createLetters(Migrator m, int from) => m.createTable(letters);

  /// v8 → v9: Letters.reaction column.
  Future<void> _addLettersReaction(Migrator m, int from) async {
    if (from >= 8) {
      await m.addColumn(letters, letters.reaction);
    }
  }

  /// v9 → v10: Letters.reply column.
  Future<void> _addLettersReply(Migrator m, int from) async {
    if (from >= 8) {
      await m.addColumn(letters, letters.reply);
    }
  }

  /// v10 → v11: WeeklyIntentions — the week's intention.
  Future<void> _createWeeklyIntentions(Migrator m, int from) =>
      m.createTable(weeklyIntentions);

  /// v11 → v12: today's board and the stats heatmap filter on `date` alone.
  /// The unique (habitId, date) index cannot serve those queries. Legacy
  /// databases in the migration tests may not have the table at all.
  Future<void> _indexHabitLogsByDate(Migrator m, int from) async {
    final exists = await m.database
        .customSelect(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' "
          "AND name = 'habit_logs'",
        )
        .get();
    if (exists.isEmpty) return;
    await m.createIndex(idxHabitLogsDate);
  }

  /// v12 → v13 (one combined step so the schema tasks share a single
  /// version bump):
  /// - habits: drop the dead `category` column (every production row held
  ///   the default 'general' — the field was never editable in the UI),
  ///   add quantified-habit target/unit/step, manual `sortOrder` and the
  ///   exact reminder time (`reminderMinutes`, minutes since midnight);
  /// - habit_logs: accumulated `loggedValue` + free-form `note`;
  /// - new `backup_snapshots` table for the pre-import snapshot slot.
  ///
  /// Column presence is checked via PRAGMA so legacy/minimal databases in
  /// the migration tests (which may not have these tables at all) upgrade
  /// cleanly; a missing table is created by `createAll` on fresh installs.
  Future<void> _toV13(Migrator m, int from) async {
    await m.createTable(backupSnapshots);

    Future<Set<String>> columnsOf(String table) async {
      final rows = await m.database
          .customSelect('PRAGMA table_info($table)')
          .get();
      return {for (final r in rows) r.read<String>('name')};
    }

    final habitColumns = await columnsOf('habits');
    if (habitColumns.isNotEmpty) {
      if (habitColumns.contains('category')) {
        await m.database.customStatement(
          'ALTER TABLE habits DROP COLUMN category',
        );
      }
      if (!habitColumns.contains('target_value')) {
        await m.addColumn(habits, habits.targetValue);
      }
      if (!habitColumns.contains('target_unit')) {
        await m.addColumn(habits, habits.targetUnit);
      }
      if (!habitColumns.contains('step_value')) {
        await m.addColumn(habits, habits.stepValue);
      }
      if (!habitColumns.contains('sort_order')) {
        await m.addColumn(habits, habits.sortOrder);
      }
      if (!habitColumns.contains('reminder_minutes')) {
        await m.addColumn(habits, habits.reminderMinutes);
      }
    }

    final logColumns = await columnsOf('habit_logs');
    if (logColumns.isNotEmpty) {
      if (!logColumns.contains('logged_value')) {
        await m.addColumn(habitLogs, habitLogs.loggedValue);
      }
      if (!logColumns.contains('note')) {
        await m.addColumn(habitLogs, habitLogs.note);
      }
    }
  }
}
