import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/keys.dart';
import 'package:habitscape/core/settings/today.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/domain/models/entities.dart';
import 'package:habitscape/features/habits/presentation/screens/reorder_habits_screen.dart';
import 'package:habitscape/features/habits/providers/habit_actions.dart';
import 'package:habitscape/features/habits/providers/habit_streams.dart';
import 'package:material_ui/material_ui.dart';

import '../../../fixtures/test_harness.dart';

Habit _habit(int id, String name, {String timeOfDay = 'anytime'}) => Habit(
  id: id,
  name: name,
  icon: 'check',
  frequencyType: 'daily',
  frequencyValue: '{}',
  timeOfDay: timeOfDay,
  isFocus: false,
  isArchived: false,
  createdAt: DateTime.utc(2026, 1, 1).unixSeconds,
);

/// Records reorder writes instead of touching a database.
class _RecordingHabitActions extends HabitActions {
  final List<List<int>> reorders = [];

  @override
  Future<void> reorderHabits(List<int> orderedIds) async {
    reorders.add(List<int>.of(orderedIds));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final pinned = DateTime.utc(2026, 3, 15);

  late _RecordingHabitActions actions;

  setUp(() => actions = _RecordingHabitActions());

  Future<void> pumpReorder(WidgetTester tester, List<Habit> habits) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          todayProvider.overrideWith(() => FixedToday(pinned.unixSeconds)),
          activeHabitsProvider.overrideWith((ref) => Stream.value(habits)),
          habitActionsProvider.overrideWith(() => actions),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ReorderHabitsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders board groups with one row per habit', (tester) async {
    final morning1 = _habit(1, 'Зарядка', timeOfDay: 'morning');
    final morning2 = _habit(2, 'Душ', timeOfDay: 'morning');
    final anytime = _habit(3, 'Чтение');

    await pumpReorder(tester, [morning1, morning2, anytime]);

    expect(find.byKey(K.reorderHabitsScreen), findsOneWidget);
    expect(find.byKey(K.reorderHabit(1)), findsOneWidget);
    expect(find.byKey(K.reorderHabit(2)), findsOneWidget);
    expect(find.byKey(K.reorderHabit(3)), findsOneWidget);
    expect(find.text('Зарядка'), findsOneWidget);
    expect(find.text('Душ'), findsOneWidget);
    expect(find.text('Чтение'), findsOneWidget);
    // Group headers from the board visuals.
    expect(find.text('Утро'), findsOneWidget);
    expect(find.text('Весь день'), findsOneWidget);
    expect(find.byType(SliverReorderableList), findsNWidgets(2));
  });

  testWidgets('onReorder merges the group order and persists it', (
    tester,
  ) async {
    final morning1 = _habit(1, 'Зарядка', timeOfDay: 'morning');
    final morning2 = _habit(2, 'Душ', timeOfDay: 'morning');
    final anytime = _habit(3, 'Чтение');

    await pumpReorder(tester, [morning1, morning2, anytime]);

    // Move the first morning habit past the second. onReorderItem reports
    // the already-adjusted index (1 = insert after removal at position 1).
    final list = tester.widget<SliverReorderableList>(
      find.byType(SliverReorderableList).first,
    );
    list.onReorderItem?.call(0, 1);
    await tester.pump();

    expect(actions.reorders, [
      [2, 1, 3],
    ]);
  });

  testWidgets('empty board shows the empty hint', (tester) async {
    await pumpReorder(tester, const []);

    expect(find.textContaining('Пока нет привычек'), findsOneWidget);
    expect(find.byType(SliverReorderableList), findsNothing);
  });
}
