import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/enums.dart';
import '../../../domain/models/entities.dart';
import 'habit_actions.dart';
import 'habit_streams.dart';

/// Multi-habit commands used by the Greenhouse group affordance. Keeps the
/// "capture previous statuses → write batch → restore on undo" invariant out
/// of the screen; the screen only owns the snackbar and grace timers.
final habitGroupActionsProvider = NotifierProvider<HabitGroupActions, void>(
  HabitGroupActions.new,
);

class HabitGroupActions extends Notifier<void> {
  @override
  void build() {}

  /// Quantified habits are excluded: a status-only write would mark them
  /// done at 0/target. Unknown ids (habits stream not loaded yet) are kept.
  List<int> _binaryIds(List<int> ids) {
    final habits = ref.read(activeHabitsProvider).value;
    if (habits == null) return ids;
    final quantifiedIds = {
      for (final habit in habits)
        if (habit.isQuantified) habit.id,
    };
    return ids.where((id) => !quantifiedIds.contains(id)).toList();
  }

  /// Marks every binary habit in [ids] done today and returns the statuses
  /// to restore (quantified habits in [ids] are skipped — see [_binaryIds]).
  Future<Map<int, LogStatus>> markAllDone(List<int> ids) async {
    final binaryIds = _binaryIds(ids);
    final logs = ref.read(todayLogsProvider).value ?? const <HabitLog>[];
    final previous = {
      for (final log in logs)
        if (binaryIds.contains(log.habitId)) log.habitId: log.status,
    };
    await ref
        .read(habitActionsProvider.notifier)
        .logToday(binaryIds, status: LogStatus.done);
    return previous;
  }

  /// Restores every habit to the status it had before «Выполнить все».
  /// Quantified habits were never written by [markAllDone], so they are
  /// never restored either.
  Future<void> undoAll(List<int> ids, Map<int, LogStatus> previous) async {
    final actions = ref.read(habitActionsProvider.notifier);
    for (final id in _binaryIds(ids)) {
      await actions.undoTodayLog(id, previous: previous[id]);
    }
  }
}
