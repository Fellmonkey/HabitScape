import 'package:drift/drift.dart';

import '../../../domain/models/entities.dart';

import '../app_database.dart';
import '../tables.dart';

part 'habits_dao.g.dart';

@DriftAccessor(tables: [Habits])
class HabitsDao extends DatabaseAccessor<AppDatabase> with _$HabitsDaoMixin {
  HabitsDao(super.db);

  /// The one active-habit order: manual [Habit.sortOrder] first, then
  /// creation time, then id — so legacy rows (all sortOrder 0) keep their
  /// exact historical creation order.
  List<OrderingTerm Function($HabitsTable)> get _boardOrder => [
    (h) => OrderingTerm.asc(h.sortOrder),
    (h) => OrderingTerm.asc(h.createdAt),
    (h) => OrderingTerm.asc(h.id),
  ];

  /// Watches all active (non-archived) habits in board order.
  Stream<List<Habit>> watchActiveHabits() {
    return (select(habits)
          ..where((h) => h.isArchived.equals(false))
          ..orderBy(_boardOrder))
        .watch();
  }

  /// Gets all active habits (one-shot) in board order.
  Future<List<Habit>> getActiveHabits() {
    return (select(habits)
          ..where((h) => h.isArchived.equals(false))
          ..orderBy(_boardOrder))
        .get();
  }

  /// Next free sortOrder value (max + 1 over ALL habits, archived included,
  /// so a restored habit keeps its relative position). 0 when empty.
  Future<int> nextSortOrder() async {
    final maxOrder = habits.sortOrder.max();
    final query = selectOnly(habits)..addColumns([maxOrder]);
    final row = await query.getSingle();
    return (row.read(maxOrder) ?? -1) + 1;
  }

  /// Rewrites sortOrder for [orderedIds] as 0..n-1 in the given order.
  /// One batch; missing ids are ignored by the WHERE.
  Future<void> setSortOrders(List<int> orderedIds) {
    return batch((b) {
      for (var i = 0; i < orderedIds.length; i++) {
        b.update(
          habits,
          HabitsCompanion(sortOrder: Value(i)),
          where: (h) => h.id.equals(orderedIds[i]),
        );
      }
    });
  }

  /// Gets a single habit by id.
  Future<Habit> getHabit(int id) {
    return (select(habits)..where((h) => h.id.equals(id))).getSingle();
  }

  /// Watches a single habit by id.
  Stream<Habit> watchHabit(int id) {
    return (select(habits)..where((h) => h.id.equals(id))).watchSingle();
  }

  /// Gets all habits (including archived) for backup export.
  Future<List<Habit>> getAllHabits() {
    return (select(habits)..orderBy([(h) => OrderingTerm.asc(h.id)])).get();
  }

  /// Deletes all habits (for import).
  Future<int> deleteAllHabits() {
    return delete(habits).go();
  }

  /// Inserts a new habit and returns its id.
  Future<int> insertHabit(HabitsCompanion entry) {
    return into(habits).insert(entry);
  }

  /// Updates a habit — only the explicitly set columns are written.
  Future<int> updateHabit(HabitsCompanion entry) {
    return (update(
      habits,
    )..where((h) => h.id.equals(entry.id.value))).write(entry);
  }

  /// Archives a habit (soft delete).
  Future<int> archiveHabit(int id) {
    return (update(habits)..where((h) => h.id.equals(id))).write(
      const HabitsCompanion(isArchived: Value(true)),
    );
  }

  /// Restores an archived habit back to active.
  Future<int> unarchiveHabit(int id) {
    return (update(habits)..where((h) => h.id.equals(id))).write(
      const HabitsCompanion(isArchived: Value(false)),
    );
  }

  /// Watches all archived habits, most recently created first.
  Stream<List<Habit>> watchArchivedHabits() {
    return (select(habits)
          ..where((h) => h.isArchived.equals(true))
          ..orderBy([(h) => OrderingTerm.desc(h.createdAt)]))
        .watch();
  }

  /// Deletes a habit permanently.
  Future<int> deleteHabit(int id) {
    return (delete(habits)..where((h) => h.id.equals(id))).go();
  }

  /// Sets the focus flag on a habit — a thin write. The cap check and the
  /// transaction live in `HabitRepository.setFocusWithCap`.
  Future<void> toggleFocus(int id, {required bool isFocus}) {
    return (update(habits)..where((h) => h.id.equals(id))).write(
      HabitsCompanion(isFocus: Value(isFocus)),
    );
  }

  /// Counts habits currently marked as focus.
  Future<int> countFocusHabits() async {
    final query = selectOnly(habits)
      ..addColumns([habits.id.count()])
      ..where(habits.isFocus.equals(true) & habits.isArchived.equals(false));
    final row = await query.getSingle();
    return row.read(habits.id.count()) ?? 0;
  }
}
