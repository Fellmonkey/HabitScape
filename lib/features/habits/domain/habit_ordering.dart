import '../../../domain/models/entities.dart';
import 'today_board.dart';

/// The single board-order comparator: manual [Habit.sortOrder] first, then
/// creation time, then id. Legacy rows (all sortOrder 0) keep their exact
/// historical creation order through the tie-breaks.
int compareHabitBoardOrder(Habit a, Habit b) {
  final byOrder = a.sortOrder.compareTo(b.sortOrder);
  if (byOrder != 0) return byOrder;
  final byCreated = a.createdAt.compareTo(b.createdAt);
  if (byCreated != 0) return byCreated;
  return a.id.compareTo(b.id);
}

/// [habits] sorted into board order (a copy; input untouched).
List<Habit> sortedForBoard(List<Habit> habits) {
  final copy = List<Habit>.of(habits)..sort(compareHabitBoardOrder);
  return List.unmodifiable(copy);
}

/// Global id order after a within-group reorder on the reorder screen:
/// groups are concatenated in display order, with [kind]'s group replaced
/// by [newIdsInGroup]. Pure — the screen and tests share this one rule.
List<int> mergedOrderAfterGroupReorder(
  List<TodayGroup> groups,
  TodayGroupKind kind,
  List<int> newIdsInGroup,
) {
  final merged = <int>[];
  for (final group in groups) {
    if (group.kind == kind) {
      merged.addAll(newIdsInGroup);
    } else {
      merged.addAll(group.habits.map((h) => h.id));
    }
  }
  return List.unmodifiable(merged);
}
