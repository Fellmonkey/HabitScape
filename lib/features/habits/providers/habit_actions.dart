import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/settings/exposure.dart';
import '../../../core/settings/today.dart';
import '../../../core/utils/date_helpers.dart';
import '../../../data/repository_providers.dart';
import '../../../domain/enums.dart';
import '../../../domain/models/entities.dart';
import '../../../domain/scheduling.dart';

/// Notifier for creating/updating/deleting habits and logging completions.
final habitActionsProvider = NotifierProvider<HabitActions, void>(
  HabitActions.new,
);

/// Lifecycle states a habit can be moved between.
enum HabitLifecycleAction { archive, restore, delete }

class HabitActions extends Notifier<void> {
  @override
  void build() {}

  /// Create a new habit. The creation stamp comes from the today seam.
  Future<int> createHabit({
    required String name,
    required HabitIcon icon,
    required HabitFrequency frequency,
    required TimeOfDay timeOfDay,
    bool isFocus = false,
    int? targetValue,
    String? targetUnit,
    int stepValue = 1,
    int? reminderMinutes,
  }) {
    final today = ref.read(todayDateProvider);
    return ref
        .read(repositoriesProvider)
        .habits
        .create(
          name: name,
          icon: icon.name,
          frequencyType: frequency.type.name,
          frequencyValue: frequency.encode(),
          timeOfDay: timeOfDay.name,
          isFocus: isFocus,
          createdAt: today.unixSeconds,
          targetValue: targetValue,
          targetUnit: targetUnit,
          stepValue: stepValue,
          reminderMinutes: reminderMinutes,
        );
  }

  /// Logs [status] for [habitIds] on today — one batched write per status.
  Future<void> logToday(List<int> habitIds, {required LogStatus status}) async {
    if (habitIds.isEmpty) return;
    final now = ref.read(clockProvider).now();
    final today = ref.read(todayDateProvider);
    await ref
        .read(repositoriesProvider)
        .habits
        .logToday(
          habitIds,
          today.unixSeconds,
          status,
          hour: status == LogStatus.done ? now.hour : null,
        );
  }

  /// Reverts today's log for [habitId] back to [previous] (and its
  /// quantified value/note, when the undo snapshot carries them).
  Future<void> undoTodayLog(
    int habitId, {
    LogStatus? previous,
    int? previousValue,
    String? previousNote,
  }) {
    final today = ref.read(todayDateProvider).unixSeconds;
    return ref
        .read(repositoriesProvider)
        .habits
        .undoLog(
          habitId,
          today,
          previous: previous,
          previousValue: previousValue,
          previousNote: previousNote,
        );
  }

  /// Adds one step (or [by]) to today's quantified value for [habit].
  /// Reaching the target materializes the done log in the repository.
  Future<void> incrementToday(Habit habit, {int? by}) {
    final now = ref.read(clockProvider).now();
    final today = ref.read(todayDateProvider).unixSeconds;
    return ref
        .read(repositoriesProvider)
        .habits
        .addToValue(habit, today, delta: by, hour: now.hour);
  }

  /// Removes one step (or [by]) from today's quantified value.
  Future<void> decrementToday(Habit habit, {int? by}) {
    final step = by ?? (habit.stepValue < 1 ? 1 : habit.stepValue);
    return addToValueBy(habit, -step);
  }

  Future<void> addToValueBy(Habit habit, int delta) {
    final now = ref.read(clockProvider).now();
    final today = ref.read(todayDateProvider).unixSeconds;
    return ref
        .read(repositoriesProvider)
        .habits
        .addToValue(habit, today, delta: delta, hour: now.hour);
  }

  /// Sets today's quantified value outright (swipe-right = the target).
  /// Reaching the target materializes the done log in the repository.
  Future<void> setTodayValue(Habit habit, int value) {
    final now = ref.read(clockProvider).now();
    final today = ref.read(todayDateProvider).unixSeconds;
    return ref
        .read(repositoriesProvider)
        .habits
        .setValue(habit, today, value, hour: now.hour);
  }

  /// Writes today's entry comment (null/empty clears it).
  Future<void> setTodayNote(int habitId, String? note) {
    final today = ref.read(todayDateProvider).unixSeconds;
    return ref.read(repositoriesProvider).habits.setNote(habitId, today, note);
  }

  /// Persists a manual board order ([orderedIds] = new display order).
  Future<void> reorderHabits(List<int> orderedIds) {
    return ref.read(repositoriesProvider).habits.reorder(orderedIds);
  }

  /// Consumes the one-time "swipe is skip, not delete" hint. Returns whether
  /// the caller should show the snackbar; the show-once fact is recorded here.
  Future<bool> takeFirstSkipHint() async {
    final exposure = await ref.read(exposureProvider.future);
    if (!exposure.shouldShowFirstSkipHint) return false;
    await ref.read(exposureActionsProvider.notifier).markFirstSkipHintShown();
    return true;
  }

  /// Moves a habit between lifecycle states: archive, restore, or delete.
  Future<void> setLifecycle(int habitId, HabitLifecycleAction action) async {
    final repo = ref.read(repositoriesProvider).habits;
    switch (action) {
      case HabitLifecycleAction.archive:
        await repo.setArchived(habitId, isArchived: true);
        return;
      case HabitLifecycleAction.restore:
        await repo.setArchived(habitId, isArchived: false);
        return;
      case HabitLifecycleAction.delete:
        await repo.delete(habitId);
        return;
    }
  }

  /// Sets the focus flag, enforcing the 5-habit focus cap. Returns false
  /// (without writing) when enabling focus would exceed the cap.
  Future<bool> setFocus(int habitId, {required bool isFocus}) {
    return ref
        .read(repositoriesProvider)
        .habits
        .setFocusWithCap(habitId, isFocus: isFocus);
  }

  /// Update a habit's mutable fields.
  Future<void> updateHabit({
    required int habitId,
    required String name,
    required HabitIcon icon,
    required HabitFrequency frequency,
    required TimeOfDay timeOfDay,
    int? targetValue,
    String? targetUnit,
    int stepValue = 1,
    int? reminderMinutes,
  }) {
    return ref
        .read(repositoriesProvider)
        .habits
        .update(
          id: habitId,
          name: name,
          icon: icon.name,
          frequencyType: frequency.type.name,
          frequencyValue: frequency.encode(),
          timeOfDay: timeOfDay.name,
          targetValue: targetValue,
          targetUnit: targetUnit,
          stepValue: stepValue,
          reminderMinutes: reminderMinutes,
        );
  }
}
