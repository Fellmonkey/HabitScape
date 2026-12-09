import '../../../domain/completion.dart';
import '../../../domain/enums.dart';
import '../../../domain/models/entities.dart';
import '../../../domain/scheduling.dart';
import 'habit_ordering.dart';

/// Where a habit lands on the Today board.
enum TodayGroupKind { focus, morning, afternoon, evening, anytime, notToday }

/// One section of the Today board: the habits in it and whether they can be
/// marked all done with one tap.
class TodayGroup {
  TodayGroup({
    required this.kind,
    required List<Habit> habits,
    required this.canMarkAll,
  }) : habits = List.unmodifiable(habits);

  final TodayGroupKind kind;
  final List<Habit> habits;
  final bool canMarkAll;
}

/// Splits [habits] into the Today board's sections, in display order: focus
/// first, then morning / afternoon / evening / anytime, then anything not
/// scheduled today.
///
/// When [hideCompleted] is set, habits with a `done` log in [logs] are
/// dropped from their section, and sections left empty are omitted — the
/// same view the screen renders with the toggle on.
///
/// [keepVisible] exempts habit ids from the hide-completed filter (e.g. a
/// card that was just completed but whose undo window is still open).
///
/// Pure — no DB, no clock ([today] is passed in so tests can pin it). Owns
/// the single definition of the board's ordering, which sections get a
/// "mark all" affordance, and what the hide-completed view shows.
List<TodayGroup> groupToday({
  required List<Habit> habits,
  required DateTime today,
  List<HabitLog> logs = const [],
  bool hideCompleted = false,
  Map<int, HabitLog>? logByHabit,
  Set<int> keepVisible = const {},
}) {
  final focus = <Habit>[];
  final morning = <Habit>[];
  final afternoon = <Habit>[];
  final evening = <Habit>[];
  final anytime = <Habit>[];
  final notToday = <Habit>[];

  // Within-group order is the manual board order, regardless of the order
  // the caller happened to supply (streams already sort; injected test
  // lists may not).
  for (final h in sortedForBoard(habits)) {
    if (!isExpectedToday(h, today)) {
      notToday.add(h);
      continue;
    }
    if (h.isFocus) {
      focus.add(h);
      continue;
    }
    switch (TimeOfDay.fromString(h.timeOfDay)) {
      case TimeOfDay.morning:
        morning.add(h);
      case TimeOfDay.afternoon:
        afternoon.add(h);
      case TimeOfDay.evening:
        evening.add(h);
      case TimeOfDay.anytime:
        anytime.add(h);
    }
  }

  final groups = [
    if (focus.isNotEmpty)
      TodayGroup(kind: TodayGroupKind.focus, habits: focus, canMarkAll: false),
    if (morning.isNotEmpty)
      TodayGroup(
        kind: TodayGroupKind.morning,
        habits: morning,
        canMarkAll: true,
      ),
    if (afternoon.isNotEmpty)
      TodayGroup(
        kind: TodayGroupKind.afternoon,
        habits: afternoon,
        canMarkAll: true,
      ),
    if (evening.isNotEmpty)
      TodayGroup(
        kind: TodayGroupKind.evening,
        habits: evening,
        canMarkAll: true,
      ),
    if (anytime.isNotEmpty)
      TodayGroup(
        kind: TodayGroupKind.anytime,
        habits: anytime,
        canMarkAll: true,
      ),
    if (notToday.isNotEmpty)
      TodayGroup(
        kind: TodayGroupKind.notToday,
        habits: notToday,
        canMarkAll: false,
      ),
  ];

  if (!hideCompleted) return groups;

  final index = logByHabit ?? {for (final l in logs) l.habitId: l};
  final visible = <TodayGroup>[];
  for (final group in groups) {
    final kept = group.habits.where((h) {
      if (keepVisible.contains(h.id)) return true;
      // Quantified habits hide only once their target is actually reached;
      // a partial log (status pending, value > 0) stays visible.
      return !logCountsAsDone(h, index[h.id]);
    }).toList();
    if (kept.isNotEmpty) {
      visible.add(
        TodayGroup(
          kind: group.kind,
          habits: kept,
          canMarkAll: group.canMarkAll,
        ),
      );
    }
  }
  return visible;
}
