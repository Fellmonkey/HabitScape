import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide TimeOfDay;

import '../../../../core/keys.dart';
import '../../../../core/settings/today.dart';
import '../../../../core/theme/enum_visuals.dart';
import '../../../../domain/enums.dart';
import '../../../../domain/models/entities.dart';
import '../../domain/habit_ordering.dart';
import '../../domain/today_board.dart';
import '../../providers/habit_actions.dart';
import '../../providers/habit_streams.dart';
import '../widgets/today_group_visuals.dart';

/// Manual board order: the same groups as the Greenhouse board (including
/// «Не сегодня»), each independently reorderable by dragging its handle.
/// A reorder inside one group is merged back into the global order by
/// [mergedOrderAfterGroupReorder] and persisted through [HabitActions].
class ReorderHabitsScreen extends ConsumerWidget {
  const ReorderHabitsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
    final today = ref.watch(todayDateProvider);
    final groups = groupToday(habits: habits, today: today);

    return Scaffold(
      key: K.reorderHabitsScreen,
      appBar: AppBar(title: const Text('Порядок привычек')),
      body: habits.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Пока нет привычек — создавать нечего переставлять',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : CustomScrollView(
              slivers: [
                for (final group in groups) ...[
                  SliverToBoxAdapter(child: _groupHeader(context, group)),
                  SliverReorderableList(
                    itemCount: group.habits.length,
                    // onReorderItem already adjusts newIndex for the removed
                    // item, so _onReorder applies it verbatim.
                    onReorderItem: (oldIndex, newIndex) =>
                        _onReorder(ref, groups, group, oldIndex, newIndex),
                    itemBuilder: (context, index) =>
                        _row(group.habits[index], index),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _groupHeader(BuildContext context, TodayGroup group) {
    final theme = Theme.of(context);
    final (label, icon, color) = todayGroupVisuals(group.kind, context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  /// One simple draggable row: habit icon, name, drag handle. The key is the
  /// reorder identity, so it lives on the row root.
  Widget _row(Habit habit, int index) {
    return ListTile(
      key: K.reorderHabit(habit.id),
      leading: Icon(HabitIcon.fromString(habit.icon).visual.icon),
      title: Text(habit.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: ReorderableDragStartListener(
        index: index,
        child: const Icon(Icons.drag_handle),
      ),
    );
  }

  void _onReorder(
    WidgetRef ref,
    List<TodayGroup> groups,
    TodayGroup group,
    int oldIndex,
    int newIndex,
  ) {
    final ids = group.habits.map((h) => h.id).toList();
    final moved = ids.removeAt(oldIndex);
    ids.insert(newIndex, moved);
    final merged = mergedOrderAfterGroupReorder(groups, group.kind, ids);
    ref.read(habitActionsProvider.notifier).reorderHabits(merged);
  }
}
