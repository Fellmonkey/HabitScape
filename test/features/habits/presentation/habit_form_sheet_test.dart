import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/database/app_database.dart' show AppDatabase;
import 'package:habitscape/core/database/database_provider.dart';
import 'package:habitscape/core/keys.dart';
import 'package:habitscape/core/settings/shared_prefs.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/domain/models/entities.dart';
import 'package:habitscape/domain/scheduling.dart';
import 'package:habitscape/features/habits/presentation/widgets/habit_form_sheet.dart';
import 'package:habitscape/features/habits/providers/habit_actions.dart';
import 'package:habitscape/shared/widgets/app_sheets.dart';
import 'package:material_ui/material_ui.dart' hide TimeOfDay;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../fixtures/test_db.dart';
import '../../../fixtures/test_factories.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    db = createTestDatabase();
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpSheet(WidgetTester tester, {Habit? habit}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWith((_) async => prefs),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => AppSheets.show<int>(
                    context,
                    builder: (_) => HabitFormSheet(habit: habit),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// The save button starts below the fold; scroll the form's list until it
  /// is built, then tap it.
  Future<void> tapSave(WidgetTester tester) async {
    final button = find.byKey(K.habitCreateButton);
    final list = find
        .descendant(
          of: find.byType(HabitFormSheet),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(button, 240, scrollable: list);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  /// Scrolls the form list until [finder] is built and visible.
  Future<void> ensureVisible(WidgetTester tester, Finder finder) async {
    final list = find
        .descendant(
          of: find.byType(HabitFormSheet),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(finder, 240, scrollable: list);
    await tester.pumpAndSettle();
  }

  /// Seeds a quantified habit through the real command surface.
  Future<Habit> seedQuantified() async {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    final id = await container
        .read(habitActionsProvider.notifier)
        .createHabit(
          name: 'Вода',
          icon: HabitIcon.water,
          frequency: const DailyFrequency(),
          timeOfDay: TimeOfDay.morning,
          targetValue: 12,
          targetUnit: 'км',
          stepValue: 2,
        );
    container.dispose();
    return db.habitsDao.getHabit(id);
  }

  testWidgets('a blank name creates nothing and keeps the sheet open', (
    tester,
  ) async {
    await pumpSheet(tester);

    await tapSave(tester);

    expect(await db.habitsDao.getAllHabits(), isEmpty);
    expect(find.byKey(K.habitCreateButton), findsOneWidget);
  });

  testWidgets('a template fills the payload the form saves', (tester) async {
    await pumpSheet(tester);

    await tester.tap(find.text('Выпить воду'));
    await tester.pumpAndSettle();
    await tapSave(tester);

    final habits = await db.habitsDao.getAllHabits();
    expect(habits, hasLength(1));
    final habit = habits.single;
    expect(habit.name, 'Выпить воду');
    expect(habit.icon, 'water');
    expect(habit.frequencyType, 'daily');
    expect(habit.timeOfDay, 'morning');
    expect(find.text('Новая привычка'), findsNothing);
  });

  testWidgets('editing saves the changed fields onto the existing habit', (
    tester,
  ) async {
    final id = await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Старое имя', icon: 'check'),
    );
    final habit = await db.habitsDao.getHabit(id);
    await pumpSheet(tester, habit: habit);

    expect(find.text('Редактировать'), findsOneWidget);
    await tester.enterText(find.byKey(K.habitNameField), 'Новое имя');
    await tapSave(tester);

    final updated = await db.habitsDao.getHabit(id);
    expect(updated.name, 'Новое имя');
    expect(updated.icon, 'check');
    expect(find.text('Редактировать'), findsNothing);
  });

  testWidgets('quantified toggle saves target, unit chip and step', (
    tester,
  ) async {
    await pumpSheet(tester);

    await tester.enterText(find.byKey(K.habitNameField), 'Вода');
    await ensureVisible(tester, find.byKey(K.habitQuantifiedToggle));
    await tester.tap(find.byKey(K.habitQuantifiedToggle));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(K.habitTargetField));
    await tester.enterText(find.byKey(K.habitTargetField), '10');

    await ensureVisible(tester, find.text('км'));
    await tester.tap(find.text('км'));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(K.habitStepField));
    await tester.tap(
      find.descendant(
        of: find.byKey(K.habitStepField),
        matching: find.byIcon(Icons.add_circle_outline),
      ),
    );
    await tester.pumpAndSettle();

    await tapSave(tester);

    final habits = await db.habitsDao.getAllHabits();
    expect(habits, hasLength(1));
    expect(habits.single.targetValue, 10);
    expect(habits.single.targetUnit, 'км');
    expect(habits.single.stepValue, 2);
  });

  testWidgets('a quantified template prefills the quantified section', (
    tester,
  ) async {
    await pumpSheet(tester);

    await tester.tap(find.text('Выпить воду'));
    await tester.pumpAndSettle();
    await ensureVisible(tester, find.byKey(K.habitQuantifiedToggle));

    expect(
      tester.widget<SwitchListTile>(find.byKey(K.habitQuantifiedToggle)).value,
      isTrue,
    );
    await ensureVisible(tester, find.byKey(K.habitTargetField));
    expect(
      tester.widget<TextField>(find.byKey(K.habitTargetField)).controller?.text,
      '8',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(K.habitTargetUnitField))
          .controller
          ?.text,
      'стаканов',
    );

    await tapSave(tester);

    final habits = await db.habitsDao.getAllHabits();
    expect(habits.single.targetValue, 8);
    expect(habits.single.targetUnit, 'стаканов');
    expect(habits.single.stepValue, 1);
  });

  testWidgets('editing a quantified habit prefills its quantified fields', (
    tester,
  ) async {
    final habit = await seedQuantified();
    await pumpSheet(tester, habit: habit);

    await ensureVisible(tester, find.byKey(K.habitQuantifiedToggle));
    expect(
      tester.widget<SwitchListTile>(find.byKey(K.habitQuantifiedToggle)).value,
      isTrue,
    );
    await ensureVisible(tester, find.byKey(K.habitTargetField));
    expect(
      tester.widget<TextField>(find.byKey(K.habitTargetField)).controller?.text,
      '12',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(K.habitTargetUnitField))
          .controller
          ?.text,
      'км',
    );
  });

  testWidgets('turning quantified off and saving clears the target', (
    tester,
  ) async {
    final habit = await seedQuantified();
    await pumpSheet(tester, habit: habit);

    await ensureVisible(tester, find.byKey(K.habitQuantifiedToggle));
    await tester.tap(find.byKey(K.habitQuantifiedToggle));
    await tester.pumpAndSettle();
    await tapSave(tester);

    final updated = await db.habitsDao.getHabit(habit.id);
    expect(updated.targetValue, isNull);
    expect(updated.targetUnit, isNull);
  });

  testWidgets('a zero target blocks saving while quantified', (tester) async {
    await pumpSheet(tester);

    await tester.enterText(find.byKey(K.habitNameField), 'Вода');
    await ensureVisible(tester, find.byKey(K.habitQuantifiedToggle));
    await tester.tap(find.byKey(K.habitQuantifiedToggle));
    await tester.pumpAndSettle();

    await ensureVisible(tester, find.byKey(K.habitTargetField));
    await tester.enterText(find.byKey(K.habitTargetField), '0');
    await tester.pumpAndSettle();

    await tapSave(tester);

    expect(await db.habitsDao.getAllHabits(), isEmpty);
    expect(find.byKey(K.habitCreateButton), findsOneWidget);
  });
}
