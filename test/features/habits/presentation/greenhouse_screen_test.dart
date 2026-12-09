import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/database/app_database.dart' show AppDatabase;
import 'package:habitscape/core/database/database_provider.dart';
import 'package:habitscape/core/keys.dart';
import 'package:habitscape/core/providers/time_suggestions_provider.dart';
import 'package:habitscape/core/settings/exposure.dart';
import 'package:habitscape/core/settings/shared_prefs.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/core/utils/time_bucket.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/domain/models/entities.dart';
import 'package:habitscape/domain/scheduling.dart';
import 'package:habitscape/domain/time_suggestion.dart';
import 'package:habitscape/features/capsule/domain/capsule.dart';
import 'package:habitscape/features/capsule/providers/letter_providers.dart';
import 'package:habitscape/features/habits/domain/echo.dart';
import 'package:habitscape/features/habits/domain/month_summary.dart';
import 'package:habitscape/features/habits/presentation/screens/greenhouse_screen.dart';
import 'package:habitscape/features/habits/presentation/widgets/habit_card.dart';
import 'package:habitscape/features/habits/presentation/widgets/habit_card_bits.dart';
import 'package:habitscape/features/habits/providers/day_note_providers.dart';
import 'package:habitscape/features/habits/providers/echo_providers.dart';
import 'package:habitscape/features/habits/providers/habit_actions.dart';
import 'package:habitscape/features/habits/providers/habit_streams.dart';
import 'package:habitscape/features/habits/providers/month_goal_providers.dart';
import 'package:habitscape/features/habits/providers/month_summary_providers.dart';
import 'package:habitscape/features/week/domain/week_summary.dart';
import 'package:habitscape/features/week/providers/week_providers.dart';
import 'package:material_ui/material_ui.dart' hide TimeOfDay;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../fixtures/test_db.dart';
import '../../../fixtures/test_factories.dart';

/// A [HabitActions] whose writes always fail — used to verify the optimistic
/// check rolls back when the database write errors.
class _FailingHabitActions extends HabitActions {
  @override
  Future<void> logToday(List<int> habitIds, {required LogStatus status}) async {
    throw Exception('write failed');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'hintful.greenhouse': 'true',
      'hintful.greenhouse-hide-toggle': 'true',
    });
    db = createTestDatabase();
  });
  tearDown(() async {
    await db.close();
  });

  /// Pumps the screen with its own data pinned. The surrounding cards are
  /// hidden by overrides: this test owns the board policy, not their feeds.
  /// [logsStream] overrides today's logs stream when provided (useful for
  /// simulating the database stream reacting to a write). [failLogWrites]
  /// swaps the habit actions for a fake whose writes always fail.
  Future<void> pumpGreenhouse(
    WidgetTester tester, {
    required List<Habit> habits,
    List<HabitLog> logs = const [],
    Stream<List<HabitLog>>? logsStream,
    EchoFeed? echoFeed,
    bool failLogWrites = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWith((_) async => prefs),
          activeHabitsProvider.overrideWith((ref) => Stream.value(habits)),
          todayLogsProvider.overrideWith(
            (ref) => logsStream ?? Stream.value(logs),
          ),
          if (failLogWrites)
            habitActionsProvider.overrideWith(() => _FailingHabitActions()),
          todayDayNoteProvider.overrideWith(
            (ref) => Stream<DayNote?>.value(null),
          ),
          echoFeedProvider.overrideWith(
            (ref) => Stream.value(
              echoFeed ?? const EchoFeed(memories: [], hasAnyNote: false),
            ),
          ),
          weekSummaryProvider.overrideWith(
            (ref) => Future.value(
              WeekSummaryView(
                weekStart: DateTime.now(),
                summary: const WeekSummary(
                  greenDays: 0,
                  totalDays: 0,
                  bestDay: null,
                  completionPct: null,
                  weakest: null,
                ),
                isWindowOpen: false,
                isAnswered: false,
              ),
            ),
          ),
          monthSummaryProvider.overrideWith(
            (ref) => Future.value(
              MonthSummaryView(monthStart: DateTime.now().toMidnight),
            ),
          ),
          monthGoalsProvider.overrideWith(
            (ref, monthTs) => Stream.value(const <MonthlyGoal>[]),
          ),
          capsuleFeedProvider.overrideWith(
            (ref) => Stream.value(
              CapsuleFeed(
                today: DateTime.now().toMidnight,
                upcoming: const [],
                due: const [],
                opened: const [],
              ),
            ),
          ),
          hasOldNoteProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const GreenhouseScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Drift stream queries schedule a zero-duration cleanup timer when their
  /// provider is disposed. Dispose the tree inside the test and flush it so
  /// the binding's end-of-test timer invariant sees a clean slate.
  Future<void> disposeTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  }

  testWidgets('empty board invites creating the first habit', (tester) async {
    await pumpGreenhouse(tester, habits: const []);

    expect(find.text('Теплица'), findsOneWidget);
    expect(find.byKey(K.emptyHabitsMessage), findsOneWidget);
    expect(find.byKey(K.fabCreateHabit), findsOneWidget);

    await disposeTree(tester);
  });

  testWidgets('hide-completed removes only today\'s done habits', (
    tester,
  ) async {
    // The toggle only appears once a group holds at least five habits, so
    // the board must be big enough for it to be visible. The viewport also
    // has to fit the whole board (slivers are lazy).
    await tester.binding.setSurfaceSize(const Size(800, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final today = todayTimestamp();
    final habits = [
      for (var id = 1; id <= 6; id++)
        makeHabit(id: id, name: 'Привычка $id', timeOfDay: 'morning'),
    ];
    final logs = [
      for (var id = 1; id <= 3; id++)
        makeLog(
          id: id,
          habitId: id,
          date: today,
          status: LogStatus.done,
          loggedHour: 8,
        ),
    ];
    await db.batch((batch) {
      batch.insertAll(db.habits, [
        for (final h in habits)
          makeHabitCompanion(name: h.name, timeOfDay: 'morning'),
      ]);
    });
    await pumpGreenhouse(tester, habits: habits, logs: logs);

    // All six are visible before toggling.
    for (var id = 1; id <= 6; id++) {
      expect(find.text('Привычка $id'), findsOneWidget);
    }

    await tester.tap(find.byKey(K.hideCompletedToggle));
    await tester.pumpAndSettle();

    // The three done ones are hidden; the other three stay.
    for (var id = 1; id <= 3; id++) {
      expect(find.text('Привычка $id'), findsNothing);
    }
    for (var id = 4; id <= 6; id++) {
      expect(find.text('Привычка $id'), findsOneWidget);
    }

    await disposeTree(tester);
  });

  testWidgets('mark-all covers its group only and writes batch logs', (
    tester,
  ) async {
    // The UI list is pinned below, but marking writes logs through the real
    // action, so the habits must exist for the foreign key.
    await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Фокусная', timeOfDay: 'morning', isFocus: true),
    );
    await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Первая', timeOfDay: 'morning'),
    );
    await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Вторая', timeOfDay: 'morning'),
    );

    await pumpGreenhouse(
      tester,
      habits: [
        makeHabit(id: 1, name: 'Фокусная', timeOfDay: 'morning', isFocus: true),
        makeHabit(id: 2, name: 'Первая', timeOfDay: 'morning'),
        makeHabit(id: 3, name: 'Вторая', timeOfDay: 'morning'),
      ],
    );

    // Focus is its own section with no "mark all" action; the scheduled
    // morning section has one.
    expect(find.byKey(K.markAllGroup('Утро')), findsOneWidget);

    await tester.tap(find.byKey(K.markAllGroup('Утро')));
    await tester.pumpAndSettle();

    final logs = await db.habitLogsDao.getAllLogs();
    expect(logs, hasLength(2));
    expect(logs.map((log) => log.habitId), containsAll([2, 3]));
    expect(logs.map((log) => log.habitId), isNot(contains(1)));
    for (final log in logs) {
      expect(log.status, LogStatus.done);
      expect(log.date, todayTimestamp());
      expect(log.loggedHour, isNotNull);
    }

    await disposeTree(tester);
  });

  testWidgets('mark-all opens a group undo that restores every log', (
    tester,
  ) async {
    await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Первая', timeOfDay: 'morning'),
    );
    await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Вторая', timeOfDay: 'morning'),
    );

    await pumpGreenhouse(
      tester,
      habits: [
        makeHabit(id: 1, name: 'Первая', timeOfDay: 'morning'),
        makeHabit(id: 2, name: 'Вторая', timeOfDay: 'morning'),
      ],
    );

    await tester.tap(find.byKey(K.markAllGroup('Утро')));
    await tester.pumpAndSettle();

    expect(await db.habitLogsDao.getAllLogs(), hasLength(2));
    expect(find.text('Отменить всё'), findsOneWidget);

    // The group undo restores the whole batch at once.
    await tester.tap(find.text('Отменить всё'));
    await tester.pumpAndSettle();

    expect(await db.habitLogsDao.getAllLogs(), isEmpty);
    expect(find.text('Отменить всё'), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('a fully-done day celebrates once («День закрыт»)', (
    tester,
  ) async {
    final today = todayTimestamp();
    await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Сделано', timeOfDay: 'morning'),
    );

    await pumpGreenhouse(
      tester,
      habits: [makeHabit(id: 1, name: 'Сделано', timeOfDay: 'morning')],
      logs: [
        makeLog(
          id: 1,
          habitId: 1,
          date: today,
          status: LogStatus.done,
          loggedHour: 8,
        ),
      ],
    );

    // 100% completion — the day-close confirmation appears.
    expect(find.byKey(K.dayClosed), findsOneWidget);
    expect(
      find.text('День закрыт! 🎉 Все привычки выполнены.'),
      findsOneWidget,
    );

    await disposeTree(tester);
  });

  testWidgets('reflection block stays hidden until the first habit exists', (
    tester,
  ) async {
    await pumpGreenhouse(tester, habits: const []);

    expect(find.text('Рефлексия'), findsNothing);
    expect(find.byKey(K.monthGoalsCard), findsNothing);
    expect(find.byKey(K.capsuleCard), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('echo shows reliably once a memory exists', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime.now().toMidnight;

    // No notes at all → the card hides and nothing is recorded.
    await pumpGreenhouse(tester, habits: const []);
    expect(prefs.getInt(Exposure.echoLastShownKey), isNull);
    await disposeTree(tester);

    // A memory exists → the single top card mounts and records today.
    await pumpGreenhouse(
      tester,
      habits: const [],
      echoFeed: const EchoFeed(
        memories: [
          EchoMemory(
            note: DayNote(id: 1, date: 0, moment: 'Память'),
            horizon: EchoHorizon.yesterday,
          ),
        ],
        hasAnyNote: true,
      ),
    );
    expect(find.byKey(K.echoCard), findsOneWidget);
    expect(prefs.getInt(Exposure.echoLastShownKey), today.unixSeconds);
    await disposeTree(tester);

    // The same day stays visible (cooldown starts tomorrow).
    await pumpGreenhouse(
      tester,
      habits: const [],
      echoFeed: const EchoFeed(
        memories: [
          EchoMemory(
            note: DayNote(id: 1, date: 0, moment: 'Память'),
            horizon: EchoHorizon.yesterday,
          ),
        ],
        hasAnyNote: true,
      ),
    );
    expect(find.byKey(K.echoCard), findsOneWidget);
    await disposeTree(tester);
  });

  testWidgets(
    'completed habit shows the check instantly and confirms from the stream',
    (tester) async {
      final today = todayTimestamp();
      await db.habitsDao.insertHabit(
        makeHabitCompanion(name: 'Сделано', timeOfDay: 'morning'),
      );
      final logsController = StreamController<List<HabitLog>>.broadcast();
      addTearDown(logsController.close);

      await pumpGreenhouse(
        tester,
        habits: [makeHabit(id: 1, name: 'Сделано', timeOfDay: 'morning')],
        logsStream: logsController.stream,
      );

      final check = find.byKey(K.habitCheck(1));
      expect(
        find.descendant(of: check, matching: find.byIcon(Icons.check_rounded)),
        findsNothing,
      );
      final before = tester.widget<Text>(find.text('Сделано'));
      expect(before.style?.decoration, isNot(TextDecoration.lineThrough));

      await tester.tap(check);
      await tester.pumpAndSettle();

      // Optimistic: the check and strikethrough appear immediately, even
      // before the logs stream reports the write.
      expect(
        find.descendant(of: check, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget,
      );
      final optimistic = tester.widget<Text>(find.text('Сделано'));
      expect(optimistic.style?.decoration, TextDecoration.lineThrough);

      // The write really reached the database…
      final logs = await db.habitLogsDao.getAllLogs();
      expect(logs, hasLength(1));
      expect(logs.single.status, LogStatus.done);
      expect(logs.single.date, today);

      // …and the stream now reports it — the state stays confirmed.
      logsController.add(logs);
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: check, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget,
      );
      final after = tester.widget<Text>(find.text('Сделано'));
      expect(after.style?.decoration, TextDecoration.lineThrough);

      await disposeTree(tester);
    },
  );

  testWidgets('rolls the check back when the write fails', (tester) async {
    await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Сделано', timeOfDay: 'morning'),
    );
    await pumpGreenhouse(
      tester,
      habits: [makeHabit(id: 1, name: 'Сделано', timeOfDay: 'morning')],
      failLogWrites: true,
    );

    final check = find.byKey(K.habitCheck(1));
    await tester.tap(check);
    await tester.pumpAndSettle();

    // The write failed → the optimistic check rolls back.
    expect(
      find.descendant(of: check, matching: find.byIcon(Icons.check_rounded)),
      findsNothing,
    );
    final after = tester.widget<Text>(find.text('Сделано'));
    expect(after.style?.decoration, isNot(TextDecoration.lineThrough));

    await disposeTree(tester);
  });

  testWidgets('completing opens an undo affordance that restores the state', (
    tester,
  ) async {
    final id = await db.habitsDao.insertHabit(
      makeHabitCompanion(name: 'Сделано', timeOfDay: 'morning'),
    );

    // Watch the real database stream so the card sees both the write and the
    // undo removal.
    await pumpGreenhouse(
      tester,
      habits: [makeHabit(id: id, name: 'Сделано', timeOfDay: 'morning')],
      logsStream: db.habitLogsDao
          .watchLogsForDate(todayTimestamp())
          .map((list) => list),
    );

    final check = find.byKey(K.habitCheck(id));

    // The card's height must not change when the undo pill appears — it
    // overlays the card instead of pushing a row into the layout.
    final cardSizeBeforeUndo = tester.getSize(find.byType(HabitCard));

    await tester.tap(check);
    await tester.pump(const Duration(milliseconds: 300));

    // The undo affordance appears while the window is open.
    expect(find.text('Отменить'), findsOneWidget);
    expect(tester.getSize(find.byType(HabitCard)), cardSizeBeforeUndo);
    expect(
      find.descendant(of: check, matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );

    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();

    // The log is gone and the check is empty again.
    expect(await db.habitLogsDao.getAllLogs(), isEmpty);
    expect(
      find.descendant(of: check, matching: find.byIcon(Icons.check_rounded)),
      findsNothing,
    );
    expect(find.text('Отменить'), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('hide-completed on a large board animates in batches', (
    tester,
  ) async {
    // Tall viewport so all twelve rows are built (slivers are lazy).
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final today = todayTimestamp();
    final habits = [
      for (var id = 1; id <= 12; id++)
        makeHabit(id: id, name: 'Привычка $id', timeOfDay: 'morning'),
    ];
    final logs = [
      for (var id = 1; id <= 6; id++)
        makeLog(
          id: id,
          habitId: id,
          date: today,
          status: LogStatus.done,
          loggedHour: 8,
        ),
    ];
    // All twelve must exist in the database (logs reference them by FK).
    await db.batch((batch) {
      batch.insertAll(db.habits, [
        for (final h in habits)
          makeHabitCompanion(name: h.name, timeOfDay: 'morning'),
      ]);
    });
    await pumpGreenhouse(tester, habits: habits, logs: logs);

    // All twelve are visible before toggling.
    for (var id = 1; id <= 12; id++) {
      expect(find.text('Привычка $id'), findsOneWidget);
    }

    await tester.tap(find.byKey(K.hideCompletedToggle));
    await tester.pumpAndSettle();

    // The six done ones are hidden; the six remaining ones stay.
    for (var id = 1; id <= 6; id++) {
      expect(find.text('Привычка $id'), findsNothing);
    }
    for (var id = 7; id <= 12; id++) {
      expect(find.text('Привычка $id'), findsOneWidget);
    }

    await disposeTree(tester);
  });

  testWidgets('rapid hide-completed toggles do not crash the list', (
    tester,
  ) async {
    // Tall viewport so all twelve rows are built (slivers are lazy).
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final today = todayTimestamp();
    final habits = [
      for (var id = 1; id <= 12; id++)
        makeHabit(id: id, name: 'Привычка $id', timeOfDay: 'morning'),
    ];
    final logs = [
      for (var id = 1; id <= 6; id++)
        makeLog(
          id: id,
          habitId: id,
          date: today,
          status: LogStatus.done,
          loggedHour: 8,
        ),
    ];
    await db.batch((batch) {
      batch.insertAll(db.habits, [
        for (final h in habits)
          makeHabitCompanion(name: h.name, timeOfDay: 'morning'),
      ]);
    });
    await pumpGreenhouse(tester, habits: habits, logs: logs);

    // Toggle twice while the first batched animation is still running — the
    // second target must queue behind the first, never racing it.
    await tester.tap(find.byKey(K.hideCompletedToggle));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(K.hideCompletedToggle));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // Back to showing all twelve.
    for (var id = 1; id <= 12; id++) {
      expect(find.text('Привычка $id'), findsOneWidget);
    }

    await disposeTree(tester);
  });

  testWidgets('first render cascades large boards in waves', (tester) async {
    // Tall viewport so every inserted row is actually built (slivers lazy).
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final habits = [
      for (var id = 1; id <= 12; id++)
        makeHabit(id: id, name: 'Привычка $id', timeOfDay: 'morning'),
    ];
    await db.batch((batch) {
      batch.insertAll(db.habits, [
        for (final h in habits)
          makeHabitCompanion(name: h.name, timeOfDay: 'morning'),
      ]);
    });

    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWith((_) async => prefs),
          activeHabitsProvider.overrideWith((ref) => Stream.value(habits)),
          todayLogsProvider.overrideWith((ref) => Stream.value(const [])),
          todayDayNoteProvider.overrideWith(
            (ref) => Stream<DayNote?>.value(null),
          ),
          echoFeedProvider.overrideWith(
            (ref) =>
                Stream.value(const EchoFeed(memories: [], hasAnyNote: false)),
          ),
          weekSummaryProvider.overrideWith(
            (ref) => Future.value(
              WeekSummaryView(
                weekStart: DateTime.now(),
                summary: const WeekSummary(
                  greenDays: 0,
                  totalDays: 0,
                  bestDay: null,
                  completionPct: null,
                  weakest: null,
                ),
                isWindowOpen: false,
                isAnswered: false,
              ),
            ),
          ),
          monthSummaryProvider.overrideWith(
            (ref) => Future.value(
              MonthSummaryView(monthStart: DateTime.now().toMidnight),
            ),
          ),
          monthGoalsProvider.overrideWith(
            (ref, monthTs) => Stream.value(const <MonthlyGoal>[]),
          ),
          capsuleFeedProvider.overrideWith(
            (ref) => Stream.value(
              CapsuleFeed(
                today: DateTime.now().toMidnight,
                upcoming: const [],
                due: const [],
                opened: const [],
              ),
            ),
          ),
          hasOldNoteProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const GreenhouseScreen(),
        ),
      ),
    );

    // Right after the first frames, only the first wave is inserted — the
    // whole board must NOT appear at once.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final midway = find.byType(HabitCard).evaluate().length;
    expect(midway, lessThan(12));

    await tester.pumpAndSettle();
    expect(find.byType(HabitCard).evaluate().length, 12);

    await disposeTree(tester);
  });

  testWidgets('shows the return welcome once after an absence', (tester) async {
    final today = DateTime.now().toMidnight;
    SharedPreferences.setMockInitialValues(<String, Object>{
      'hintful.greenhouse': 'true',
      Exposure.lastSeenKey: today
          .subtract(const Duration(days: 10))
          .unixSeconds,
    });

    await pumpGreenhouse(tester, habits: const []);
    expect(find.text('С возвращением!'), findsOneWidget);

    await tester.tap(find.text('Начать день'));
    await tester.pumpAndSettle();
    expect(find.text('С возвращением!'), findsNothing);

    // Same day, another pump — the episode was already welcomed.
    await pumpGreenhouse(tester, habits: const []);
    expect(find.text('С возвращением!'), findsNothing);

    await disposeTree(tester);
  });

  /// Pumps the greenhouse with a controllable single-banner arbitration:
  /// [suggest] controls the time-suggestion availability, [week] the week
  /// summary window.
  Future<void> pumpQueueBanners(
    WidgetTester tester, {
    required bool suggest,
    required bool week,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWith((_) async => prefs),
          activeHabitsProvider.overrideWith((ref) => Stream.value(const [])),
          todayLogsProvider.overrideWith((ref) => Stream.value(const [])),
          timeSuggestionsProvider.overrideWith(
            (ref) => Future.value(
              suggest
                  ? [
                      TimeSuggestion(
                        habit: makeHabit(
                          id: 1,
                          name: 'Бег',
                          timeOfDay: 'evening',
                        ),
                        actualBucket: TimeBucket.morning,
                        sampleSize: 12,
                      ),
                    ]
                  : const <TimeSuggestion>[],
            ),
          ),
          todayDayNoteProvider.overrideWith(
            (ref) => Stream<DayNote?>.value(null),
          ),
          echoFeedProvider.overrideWith(
            (ref) =>
                Stream.value(const EchoFeed(memories: [], hasAnyNote: false)),
          ),
          weekSummaryProvider.overrideWith(
            (ref) => Future.value(
              WeekSummaryView(
                weekStart: DateTime.now(),
                summary: WeekSummary(
                  greenDays: 4,
                  totalDays: 6,
                  bestDay: DateTime(2026, 10, 26),
                  completionPct: 62,
                  weakest: null,
                ),
                isWindowOpen: week,
                isAnswered: false,
              ),
            ),
          ),
          monthSummaryProvider.overrideWith(
            (ref) => Future.value(
              MonthSummaryView(monthStart: DateTime.now().toMidnight),
            ),
          ),
          monthGoalsProvider.overrideWith(
            (ref, monthTs) => Stream.value(const <MonthlyGoal>[]),
          ),
          capsuleFeedProvider.overrideWith(
            (ref) => Stream.value(
              CapsuleFeed(
                today: DateTime.now().toMidnight,
                upcoming: const [],
                due: const [],
                opened: const [],
              ),
            ),
          ),
          hasOldNoteProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const GreenhouseScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a single banner shows the pile without a rotation control', (
    tester,
  ) async {
    // Seed the deferred queue as if a previous visit had lost the
    // arbitration.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(Exposure.pendingBannersKey, ['week-summary']);

    // Only one banner is available: it renders, but there is nothing to
    // rotate — and nothing counts as seen until rotation happens.
    await pumpQueueBanners(tester, suggest: false, week: true);
    expect(find.byKey(K.bannerStack), findsOneWidget);
    expect(find.byKey(K.weekSummaryCard), findsOneWidget);
    expect(find.byKey(K.bannerRotate), findsNothing);
    expect(
      prefs.getStringList(Exposure.pendingBannersKey) ?? const [],
      contains('week-summary'),
    );

    await disposeTree(tester);
  });

  testWidgets('hide-completed toggle shows a one-time intro hint', (
    tester,
  ) async {
    // Tall viewport so all six rows are built (slivers are lazy).
    await tester.binding.setSurfaceSize(const Size(800, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Fresh install for the toggle hint: do NOT seed its key. The greenhouse
    // tour stays seen so it cannot fight for the overlay.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'hintful.greenhouse': 'true',
    });

    final habits = [
      for (var id = 1; id <= 6; id++)
        makeHabit(id: id, name: 'Привычка $id', timeOfDay: 'morning'),
    ];
    await db.batch((batch) {
      batch.insertAll(db.habits, [
        for (final h in habits)
          makeHabitCompanion(name: h.name, timeOfDay: 'morning'),
      ]);
    });
    await pumpGreenhouse(tester, habits: habits);

    // The one-time spotlight hint appears exactly once (the button's own
    // tooltip is not built as text, so the only match is the hint title).
    expect(find.text('Скрыть выполненные'), findsOneWidget);

    // Dismiss it by tapping the overlay scrim — tapping outside the
    // spotlight advances the single-step hint (finish) and marks it shown.
    // (Esc also dismisses, but the day-moment field owns keyboard focus in
    // this test, so the key event would not reach the hint's overlay.)
    await tester.tapAt(const Offset(40, 300));
    await tester.pumpAndSettle();
    expect(find.text('Скрыть выполненные'), findsNothing);

    // A second pump (fresh screen, same session) must not re-show it.
    await pumpGreenhouse(tester, habits: habits);
    expect(find.text('Скрыть выполненные'), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('quantified card shows progress and steppers', (tester) async {
    final today = todayTimestamp();
    final habit = makeHabit(
      id: 1,
      name: 'Вода',
      timeOfDay: 'morning',
    ).copyWith(targetValue: 8, targetUnit: 'стаканов', stepValue: 1);
    final log = makeLog(
      id: 1,
      habitId: 1,
      date: today,
      status: LogStatus.pending,
    ).copyWith(loggedValue: 3);

    await pumpGreenhouse(tester, habits: [habit], logs: [log]);

    expect(find.text('3 / 8 стаканов'), findsOneWidget);
    final indicator = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(indicator.value, closeTo(3 / 8, 0.001));
    expect(find.byKey(K.habitIncrement(1)), findsOneWidget);
    expect(find.byKey(K.habitDecrement(1)), findsOneWidget);
    final before = tester.widget<Text>(find.text('Вода'));
    expect(before.style?.decoration, isNot(TextDecoration.lineThrough));

    await disposeTree(tester);
  });

  testWidgets('quantified card strikes the title at the target', (
    tester,
  ) async {
    final today = todayTimestamp();
    final habit = makeHabit(
      id: 1,
      name: 'Вода',
      timeOfDay: 'morning',
    ).copyWith(targetValue: 8, targetUnit: 'стаканов', stepValue: 1);
    // Pending status with the value at the target still counts as done.
    final doneLog = makeLog(
      id: 1,
      habitId: 1,
      date: today,
      status: LogStatus.pending,
    ).copyWith(loggedValue: 8);

    await pumpGreenhouse(tester, habits: [habit], logs: [doneLog]);

    expect(find.text('8 / 8 стаканов'), findsOneWidget);
    final atTarget = tester.widget<Text>(find.text('Вода'));
    expect(atTarget.style?.decoration, TextDecoration.lineThrough);

    await disposeTree(tester);
  });

  /// Seeds a quantified habit in the real database through the command
  /// surface and returns it as the row class the board renders.
  Future<Habit> seedQuantifiedGreenhouse({required int targetValue}) async {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    final id = await container
        .read(habitActionsProvider.notifier)
        .createHabit(
          name: 'Вода',
          icon: HabitIcon.water,
          frequency: HabitFrequency.decode('daily', '{}'),
          timeOfDay: TimeOfDay.morning,
          targetValue: targetValue,
          targetUnit: 'стаканов',
          stepValue: 2,
        );
    container.dispose();
    return db.habitsDao.getHabit(id);
  }

  testWidgets('plus tap increments and minus tap decrements the value', (
    tester,
  ) async {
    final habit = await seedQuantifiedGreenhouse(targetValue: 8);
    final id = habit.id;

    await pumpGreenhouse(
      tester,
      habits: [habit],
      logsStream: db.habitLogsDao.watchLogsForDate(todayTimestamp()),
    );

    expect(find.text('0 / 8 стаканов'), findsOneWidget);
    expect(find.byKey(K.habitDecrement(id)), findsNothing);

    await tester.tap(find.byKey(K.habitIncrement(id)));
    await tester.pumpAndSettle();

    var logs = await db.habitLogsDao.getAllLogs();
    expect(logs.single.loggedValue, 2);
    expect(logs.single.status, LogStatus.pending);
    expect(find.text('2 / 8 стаканов'), findsOneWidget);
    expect(find.byKey(K.habitDecrement(id)), findsOneWidget);

    await tester.tap(find.byKey(K.habitDecrement(id)));
    await tester.pumpAndSettle();

    // Back to zero: the entry is deleted, as if never touched.
    expect(await db.habitLogsDao.getAllLogs(), isEmpty);

    await disposeTree(tester);
  });

  testWidgets('reaching the target by taps opens undo sized to the card', (
    tester,
  ) async {
    final habit = await seedQuantifiedGreenhouse(targetValue: 2);
    final id = habit.id;

    await pumpGreenhouse(
      tester,
      habits: [habit],
      logsStream: db.habitLogsDao.watchLogsForDate(todayTimestamp()),
    );

    final cardSizeBeforeUndo = tester.getSize(find.byType(HabitCard));

    await tester.tap(find.byKey(K.habitIncrement(id)));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Отменить'), findsOneWidget);
    expect(tester.getSize(find.byType(HabitCard)), cardSizeBeforeUndo);
    final struck = tester.widget<Text>(find.text('Вода'));
    expect(struck.style?.decoration, TextDecoration.lineThrough);

    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();

    expect(await db.habitLogsDao.getAllLogs(), isEmpty);

    await disposeTree(tester);
  });

  testWidgets('check circle exposes toggled semantics with the habit title', (
    tester,
  ) async {
    final today = todayTimestamp();
    await pumpGreenhouse(
      tester,
      habits: [
        makeHabit(id: 1, name: 'Сделано', timeOfDay: 'morning'),
        makeHabit(id: 2, name: 'Пропущено', timeOfDay: 'evening'),
      ],
      logs: [
        makeLog(
          id: 1,
          habitId: 1,
          date: today,
          status: LogStatus.done,
          loggedHour: 8,
        ),
        makeLog(id: 2, habitId: 2, date: today, status: LogStatus.skip),
      ],
    );

    final handle = tester.ensureSemantics();

    Finder checkSemantics(int id) => find.descendant(
      of: find.byKey(K.habitCheck(id)),
      matching: find.byType(Semantics),
    );
    expect(
      tester.getSemantics(checkSemantics(1).first),
      isSemantics(
        isButton: true,
        hasToggledState: true,
        isToggled: true,
        label: 'Сделано',
        value: 'выполнено',
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(checkSemantics(2).first),
      isSemantics(
        isButton: true,
        hasToggledState: true,
        isToggled: false,
        label: 'Пропущено',
        value: 'пропущено сегодня',
        hasTapAction: true,
      ),
    );
    expect(habitCheckStatusText(isDone: false, isSkip: false), 'не выполнено');
    expect(habitCheckStatusText(isDone: true, isSkip: true), 'выполнено');
    handle.dispose();

    await disposeTree(tester);
  });
}
