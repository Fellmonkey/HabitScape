import 'package:drift/drift.dart';

import '../../../domain/models/entities.dart';

import '../app_database.dart';
import '../enums.dart';
import '../tables.dart';

part 'habit_logs_dao.g.dart';

@DriftAccessor(tables: [HabitLogs])
class HabitLogsDao extends DatabaseAccessor<AppDatabase>
    with _$HabitLogsDaoMixin {
  HabitLogsDao(super.db);

  /// Watches logs for a specific date (unix midnight timestamp).
  Stream<List<HabitLog>> watchLogsForDate(int dateTimestamp) {
    return (select(
      habitLogs,
    )..where((l) => l.date.equals(dateTimestamp))).watch();
  }

  /// Gets all logs for a habit in [startTimestamp, endTimestamp).
  Future<List<HabitLog>> getLogsForHabitInRange(
    int habitId,
    int startTimestamp,
    int endTimestamp,
  ) {
    return (select(habitLogs)
          ..where(
            (l) =>
                l.habitId.equals(habitId) &
                l.date.isBiggerOrEqualValue(startTimestamp) &
                l.date.isSmallerThanValue(endTimestamp),
          )
          ..orderBy([(l) => OrderingTerm.asc(l.date)]))
        .get();
  }

  /// Gets all logs in a date range (stats heatmap).
  Future<List<HabitLog>> getLogsInRange(int startTimestamp, int endTimestamp) {
    return (select(habitLogs)
          ..where(
            (l) =>
                l.date.isBiggerOrEqualValue(startTimestamp) &
                l.date.isSmallerThanValue(endTimestamp),
          )
          ..orderBy([(l) => OrderingTerm.asc(l.date)]))
        .get();
  }

  /// Watches logs in [startTimestamp, endTimestamp) — the quantified-value
  /// and reminder-quota paths read a live week window instead of one-shots.
  Stream<List<HabitLog>> watchLogsInRange(
    int startTimestamp,
    int endTimestamp,
  ) {
    return (select(habitLogs)
          ..where(
            (l) =>
                l.date.isBiggerOrEqualValue(startTimestamp) &
                l.date.isSmallerThanValue(endTimestamp),
          )
          ..orderBy([(l) => OrderingTerm.asc(l.date)]))
        .watch();
  }

  /// The single log for (habitId, date), or null. Read-modify-write paths
  /// (quantified increments, notes) start here.
  Future<HabitLog?> getLogForDate(int habitId, int date) {
    return (select(habitLogs)
          ..where((l) => l.habitId.equals(habitId) & l.date.equals(date)))
        .getSingleOrNull();
  }

  /// Gets all logs for backup export.
  Future<List<HabitLog>> getAllLogs() {
    return (select(habitLogs)..orderBy([(l) => OrderingTerm.asc(l.id)])).get();
  }

  /// Cheap existence check for the one-time swipe hint. Reading the whole log
  /// table on cold start just to learn "did the user ever skip?" is wasteful
  /// on the web, where every row crosses the worker boundary.
  Future<bool> hasAnySkip() async {
    final query = selectOnly(habitLogs)
      ..addColumns([habitLogs.id])
      ..where(habitLogs.status.equalsValue(LogStatus.skip))
      ..limit(1);
    return (await query.get()).isNotEmpty;
  }

  /// Earliest log date for [habitId], or null when it has no logs.
  Future<int?> earliestLogDate(int habitId) async {
    final minDate = habitLogs.date.min();
    final query = selectOnly(habitLogs)
      ..addColumns([minDate])
      ..where(habitLogs.habitId.equals(habitId));
    final row = await query.getSingle();
    return row.read(minDate);
  }

  /// Deletes all logs (for import).
  Future<int> deleteAllLogs() {
    return delete(habitLogs).go();
  }

  /// Deletes one habit's log for a specific date — the undo path: removing
  /// today's log restores the "not marked" state.
  Future<void> deleteLog(int habitId, int date) {
    return (delete(
      habitLogs,
    )..where((l) => l.habitId.equals(habitId) & l.date.equals(date))).go();
  }

  /// Upserts a log for (habitId, date) with a single INSERT … ON CONFLICT
  /// UPDATE — no read-before-write.
  Future<void> upsertLog(HabitLogsCompanion entry) {
    return into(habitLogs).insert(entry, onConflict: _onConflict(entry));
  }

  /// Upserts many logs in one transaction.
  Future<void> upsertLogs(List<HabitLogsCompanion> entries) {
    if (entries.isEmpty) return Future.value();
    return batch((batch) {
      for (final entry in entries) {
        batch.insert(habitLogs, entry, onConflict: _onConflict(entry));
      }
    });
  }

  /// Writes one [status] for every habit in [habitIds] on [date], in one
  /// batch. The hour is kept only for completions; a skip has no time.
  /// [value]/[note] stay absent (not null) when not passed, so a plain
  /// status write never wipes an accumulated quantified value or a note.
  Future<void> logAll(
    List<int> habitIds,
    int date,
    LogStatus status, {
    int? hour,
    int? value,
    String? note,
  }) {
    return upsertLogs([
      for (final habitId in habitIds)
        HabitLogsCompanion(
          habitId: Value(habitId),
          date: Value(date),
          status: Value(status),
          loggedHour: Value(hour),
          loggedValue: value == null ? const Value.absent() : Value(value),
          note: note == null ? const Value.absent() : Value(note),
        ),
    ]);
  }

  /// The single upsert rule: a repeated (habitId, date) rewrites the status,
  /// the logged hour and — when the entry carries them — the accumulated
  /// value and note; never the id or the date. Absent companion fields
  /// preserve the stored values.
  DoUpdate<$HabitLogsTable, HabitLog> _onConflict(HabitLogsCompanion entry) {
    return DoUpdate(
      (_) => HabitLogsCompanion(
        status: entry.status,
        loggedHour: entry.loggedHour,
        loggedValue: entry.loggedValue,
        note: entry.note,
      ),
      target: [habitLogs.habitId, habitLogs.date],
    );
  }
}
