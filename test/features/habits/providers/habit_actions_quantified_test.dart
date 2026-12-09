import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/database/app_database.dart' show AppDatabase;
import 'package:habitscape/core/database/database_provider.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/domain/models/entities.dart';
import 'package:habitscape/domain/scheduling.dart';
import 'package:habitscape/features/habits/providers/habit_actions.dart';

import '../../../fixtures/test_db.dart';

/// Quantified-habit commands. Kept apart from `habit_actions_test.dart` so
/// the reminderMinutes persistence tests there never collide with these.
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late HabitActions actions;

  setUp(() {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    actions = container.read(habitActionsProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<Habit> createQuantified({
    int targetValue = 8,
    String? targetUnit = 'стаканов',
    int stepValue = 4,
  }) async {
    final id = await actions.createHabit(
      name: 'Вода',
      icon: HabitIcon.water,
      frequency: const DailyFrequency(),
      timeOfDay: TimeOfDay.morning,
      targetValue: targetValue,
      targetUnit: targetUnit,
      stepValue: stepValue,
    );
    return db.habitsDao.getHabit(id);
  }

  group('incrementToday', () {
    test('accumulates steps and materializes done at the target', () async {
      final habit = await createQuantified();

      await actions.incrementToday(habit);
      var logs = await db.habitLogsDao.getAllLogs();
      expect(logs.single.loggedValue, 4);
      expect(logs.single.status, LogStatus.pending);
      expect(logs.single.loggedHour, isNotNull);

      await actions.incrementToday(habit);
      logs = await db.habitLogsDao.getAllLogs();
      expect(logs.single.loggedValue, 8);
      expect(logs.single.status, LogStatus.done);
      expect(logs.single.loggedHour, isNotNull);
    });

    test('decrement back to zero deletes the entry', () async {
      final habit = await createQuantified();

      await actions.incrementToday(habit);
      await actions.decrementToday(habit);

      expect(await db.habitLogsDao.getAllLogs(), isEmpty);
    });
  });

  group('setTodayValue', () {
    test('sets the value outright and clears at zero', () async {
      final habit = await createQuantified();

      await actions.setTodayValue(habit, 8);
      var logs = await db.habitLogsDao.getAllLogs();
      expect(logs.single.loggedValue, 8);
      expect(logs.single.status, LogStatus.done);

      await actions.setTodayValue(habit, 0);
      expect(await db.habitLogsDao.getAllLogs(), isEmpty);
    });
  });

  group('setTodayNote', () {
    test('writes, preserves through increments, and clears on empty', () async {
      final habit = await createQuantified();

      await actions.incrementToday(habit);
      await actions.setTodayNote(habit.id, 'хорошо');
      var logs = await db.habitLogsDao.getAllLogs();
      expect(logs.single.note, 'хорошо');
      expect(logs.single.loggedValue, 4);

      await actions.incrementToday(habit);
      logs = await db.habitLogsDao.getAllLogs();
      expect(logs.single.status, LogStatus.done);
      expect(logs.single.note, 'хорошо');

      await actions.setTodayNote(habit.id, '');
      logs = await db.habitLogsDao.getAllLogs();
      expect(logs.single.note, isNull);
      expect(logs.single.loggedValue, 8);
    });
  });

  group('undoTodayLog with a quantified snapshot', () {
    test('restores the previous value and note verbatim', () async {
      final habit = await createQuantified();

      await actions.incrementToday(habit);
      await actions.setTodayNote(habit.id, 'хорошо');
      await actions.incrementToday(habit);
      expect(
        (await db.habitLogsDao.getAllLogs()).single.status,
        LogStatus.done,
      );

      await actions.undoTodayLog(
        habit.id,
        previous: LogStatus.pending,
        previousValue: 4,
        previousNote: 'хорошо',
      );
      final logs = await db.habitLogsDao.getAllLogs();
      expect(logs.single.status, LogStatus.pending);
      expect(logs.single.loggedValue, 4);
      expect(logs.single.note, 'хорошо');
    });

    test('an empty snapshot deletes the entry', () async {
      final habit = await createQuantified();

      await actions.incrementToday(habit);
      await actions.undoTodayLog(habit.id);

      expect(await db.habitLogsDao.getAllLogs(), isEmpty);
    });
  });

  group('create/update persistence', () {
    test('create persists target, unit and step', () async {
      final habit = await createQuantified(stepValue: 3);

      expect(habit.targetValue, 8);
      expect(habit.targetUnit, 'стаканов');
      expect(habit.stepValue, 3);
      expect(habit.isQuantified, isTrue);
    });

    test('update with nulls clears the quantified target', () async {
      final habit = await createQuantified();

      await actions.updateHabit(
        habitId: habit.id,
        name: 'Вода',
        icon: HabitIcon.water,
        frequency: const DailyFrequency(),
        timeOfDay: TimeOfDay.morning,
      );

      final updated = await db.habitsDao.getHabit(habit.id);
      expect(updated.targetValue, isNull);
      expect(updated.targetUnit, isNull);
      expect(updated.isQuantified, isFalse);
    });
  });
}
