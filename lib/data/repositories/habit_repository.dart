import 'package:drift/drift.dart';

import '../../core/database/app_database.dart' as rows;
import '../../core/database/daos/habit_logs_dao.dart';
import '../../core/database/daos/habits_dao.dart';
import '../../core/database/enums.dart';
import '../../domain/focus_policy.dart';
import '../../domain/models/entities.dart';

/// Single source of truth for habits and their logs.
///
/// With `@UseRowClass`, Drift returns the domain entities directly — there is
/// no row→domain conversion layer. Only writes build Drift companions.
class HabitRepository {
  HabitRepository(this._db)
    : _habitsDao = _db.habitsDao,
      _logsDao = _db.habitLogsDao;

  final rows.AppDatabase _db;
  final HabitsDao _habitsDao;
  final HabitLogsDao _logsDao;

  Stream<List<Habit>> watchActive() => _habitsDao.watchActiveHabits();

  Stream<List<Habit>> watchArchived() => _habitsDao.watchArchivedHabits();

  Stream<Habit> watchOne(int id) => _habitsDao.watchHabit(id);

  Future<Habit> getOne(int id) => _habitsDao.getHabit(id);

  Future<List<Habit>> getAll() => _habitsDao.getAllHabits();

  Stream<List<HabitLog>> watchLogsForDate(int timestamp) =>
      _logsDao.watchLogsForDate(timestamp);

  Stream<List<HabitLog>> watchLogsInRange(int start, int end) =>
      _logsDao.watchLogsInRange(start, end);

  Future<HabitLog?> getLogForDate(int habitId, int date) =>
      _logsDao.getLogForDate(habitId, date);

  Future<List<HabitLog>> getAllLogs() => _logsDao.getAllLogs();

  Future<bool> hasEverSkipped() => _logsDao.hasAnySkip();

  Future<List<HabitLog>> getLogsForHabitInRange(
    int habitId,
    int start,
    int end,
  ) => _logsDao.getLogsForHabitInRange(habitId, start, end);

  Future<List<HabitLog>> getLogsInRange(int start, int end) =>
      _logsDao.getLogsInRange(start, end);

  Future<int> create({
    required String name,
    required String icon,
    required String frequencyType,
    required String frequencyValue,
    required String timeOfDay,
    required bool isFocus,
    required int createdAt,
    int? targetValue,
    String? targetUnit,
    int stepValue = 1,
    int? reminderMinutes,
  }) {
    // nextSortOrder + insert share one transaction so two rapid creates
    // cannot land on the same board position.
    return _db.transaction(() async {
      final sortOrder = await _habitsDao.nextSortOrder();
      return _habitsDao.insertHabit(
        rows.HabitsCompanion(
          name: Value(name),
          icon: Value(icon),
          frequencyType: Value(frequencyType),
          frequencyValue: Value(frequencyValue),
          timeOfDay: Value(timeOfDay),
          isFocus: Value(isFocus),
          createdAt: Value(createdAt),
          targetValue: Value(targetValue),
          targetUnit: Value(targetUnit),
          stepValue: Value(stepValue < 1 ? 1 : stepValue),
          sortOrder: Value(sortOrder),
          reminderMinutes: Value(reminderMinutes),
        ),
      );
    });
  }

  Future<void> update({
    required int id,
    required String name,
    required String icon,
    required String frequencyType,
    required String frequencyValue,
    required String timeOfDay,
    int? targetValue,
    String? targetUnit,
    int stepValue = 1,
    int? reminderMinutes,
  }) {
    return _habitsDao.updateHabit(
      rows.HabitsCompanion(
        id: Value(id),
        name: Value(name),
        icon: Value(icon),
        frequencyType: Value(frequencyType),
        frequencyValue: Value(frequencyValue),
        timeOfDay: Value(timeOfDay),
        // Explicit Value(null) clears the target/time when toggled off.
        targetValue: Value(targetValue),
        targetUnit: Value(targetUnit),
        stepValue: Value(stepValue < 1 ? 1 : stepValue),
        reminderMinutes: Value(reminderMinutes),
      ),
    );
  }

  /// Persists a manual board order ([orderedIds] = new display order).
  Future<void> reorder(List<int> orderedIds) =>
      _habitsDao.setSortOrders(orderedIds);

  Future<void> setArchived(int id, {required bool isArchived}) =>
      isArchived ? _habitsDao.archiveHabit(id) : _habitsDao.unarchiveHabit(id);

  Future<void> delete(int id) => _habitsDao.deleteHabit(id);

  Future<void> setFocus(int id, {required bool isFocus}) =>
      _habitsDao.toggleFocus(id, isFocus: isFocus);

  Future<int> countFocus() => _habitsDao.countFocusHabits();

  /// Atomically applies the focus cap: the count and the write share one
  /// transaction so two simultaneous toggles cannot both pass the check.
  /// Returns false (without writing) when the cap would be exceeded.
  Future<bool> setFocusWithCap(int id, {required bool isFocus}) {
    return _db.transaction(() async {
      final current = isFocus ? await countFocus() : 0;
      if (!FocusPolicy.canSetFocus(
        currentFocusCount: current,
        isFocus: isFocus,
      )) {
        return false;
      }
      await setFocus(id, isFocus: isFocus);
      return true;
    });
  }

  Future<void> logToday(
    List<int> habitIds,
    int timestamp,
    LogStatus status, {
    int? hour,
  }) => _logsDao.logAll(habitIds, timestamp, status, hour: hour);

  Future<void> undoLog(
    int habitId,
    int timestamp, {
    LogStatus? previous,
    int? previousValue,
    String? previousNote,
  }) async {
    if (previous == null && previousValue == null && previousNote == null) {
      await _logsDao.deleteLog(habitId, timestamp);
    } else {
      // Rebuild the prior row verbatim (status + value + note). A null
      // status with a value/note means a partial-logging row existed.
      await _logsDao.upsertLog(
        rows.HabitLogsCompanion(
          habitId: Value(habitId),
          date: Value(timestamp),
          status: Value(previous ?? LogStatus.pending),
          loggedValue: Value(previousValue),
          note: Value(previousNote),
        ),
      );
    }
  }

  /// Adds [delta] (default: the habit's step) to today's accumulated value
  /// for a quantified habit. Read-modify-write in one transaction; reaching
  /// the target materializes `done`, dropping back to zero restores the
  /// untouched state (the row is deleted) unless a note is attached.
  Future<void> addToValue(Habit habit, int timestamp, {int? delta, int? hour}) {
    final step = delta ?? (habit.stepValue < 1 ? 1 : habit.stepValue);
    return _db.transaction(() async {
      final existing = await _logsDao.getLogForDate(habit.id, timestamp);
      final current = existing?.loggedValue ?? 0;
      var next = current + step;
      if (next < 0) next = 0;
      final note = existing?.note;
      if (next == 0 && (note == null || note.isEmpty)) {
        await _logsDao.deleteLog(habit.id, timestamp);
        return;
      }
      final reached = habit.targetValue != null && next >= habit.targetValue!;
      await _logsDao.upsertLog(
        rows.HabitLogsCompanion(
          habitId: Value(habit.id),
          date: Value(timestamp),
          status: Value(reached ? LogStatus.done : LogStatus.pending),
          // First increment of the day stamps the hour; later ones keep it.
          loggedHour: Value(existing?.loggedHour ?? hour),
          loggedValue: Value(next),
        ),
      );
    });
  }

  /// Sets today's accumulated value outright (swipe-right = target,
  /// decrement-to-zero = untouched). Same materialization rule as
  /// [addToValue].
  Future<void> setValue(Habit habit, int timestamp, int value, {int? hour}) {
    return _db.transaction(() async {
      final existing = await _logsDao.getLogForDate(habit.id, timestamp);
      final clamped = value < 0 ? 0 : value;
      final note = existing?.note;
      if (clamped == 0 && (note == null || note.isEmpty)) {
        await _logsDao.deleteLog(habit.id, timestamp);
        return;
      }
      final reached =
          habit.targetValue != null && clamped >= habit.targetValue!;
      await _logsDao.upsertLog(
        rows.HabitLogsCompanion(
          habitId: Value(habit.id),
          date: Value(timestamp),
          status: Value(reached ? LogStatus.done : LogStatus.pending),
          loggedHour: Value(existing?.loggedHour ?? hour),
          loggedValue: Value(clamped),
        ),
      );
    });
  }

  /// Writes (or clears, when [note] is null/empty) the comment on today's
  /// entry, creating a pending row when none exists yet.
  Future<void> setNote(int habitId, int timestamp, String? note) {
    return _db.transaction(() async {
      final existing = await _logsDao.getLogForDate(habitId, timestamp);
      if (existing == null) {
        if (note == null || note.isEmpty) return;
        await _logsDao.upsertLog(
          rows.HabitLogsCompanion(
            habitId: Value(habitId),
            date: Value(timestamp),
            status: const Value(LogStatus.pending),
            note: Value(note),
          ),
        );
        return;
      }
      await _logsDao.upsertLog(
        rows.HabitLogsCompanion(
          habitId: Value(habitId),
          date: Value(timestamp),
          status: Value(existing.status),
          loggedHour: Value(existing.loggedHour),
          loggedValue: Value(existing.loggedValue),
          note: Value(note == null || note.isEmpty ? null : note),
        ),
      );
    });
  }
}
