import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:habitscape/core/database/app_database.dart'
    show AppDatabase, HabitsCompanion;
import 'package:habitscape/core/database/database_provider.dart';
import 'package:habitscape/core/keys.dart';
import 'package:habitscape/core/settings/today.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/features/search/presentation/screens/search_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../../fixtures/test_db.dart';
import '../../../fixtures/test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late GoRouter router;

  final pinned = DateTime.utc(2026, 3, 15);

  setUp(() {
    db = createTestDatabase();
    router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('HomeScreen'))),
        ),
        GoRoute(
          path: '/search',
          builder: (context, state) => const SearchScreen(),
        ),
        GoRoute(
          path: '/habit/:id',
          builder: (context, state) => Scaffold(
            body: Center(
              child: Text('HabitDetail ${state.pathParameters['id']}'),
            ),
          ),
        ),
        GoRoute(
          path: '/month',
          builder: (context, state) => Scaffold(
            body: Center(
              child: Text(
                'MonthSpread ${state.uri.queryParameters['date'] ?? ''}',
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/letter',
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('LetterScreen'))),
        ),
      ],
    );
  });

  tearDown(() async {
    router.dispose();
    await db.close();
  });

  Future<int> seedHabit(String name, {bool archived = false}) {
    return db.habitsDao.insertHabit(
      HabitsCompanion(
        name: Value(name),
        createdAt: Value(DateTime.utc(2026, 1, 1).unixSeconds),
        isArchived: Value(archived),
      ),
    );
  }

  // pumpAndSettle never settles here: the autofocused field's blinking
  // cursor schedules frames forever. Bounded pumps cover the 260ms route
  // transition and stream emissions instead.
  // Drift query streams schedule a zero-duration timer when they are
  // cancelled during ProviderScope disposal; unmounting explicitly and
  // pumping afterwards flushes it before the binding's invariant check.
  Future<void> unmountTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await tester.pump(Duration.zero);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> pumpSearch(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          todayProvider.overrideWith(() => FixedToday(pinned.unixSeconds)),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await settle(tester);
    unawaited(router.push('/search'));
    await settle(tester);
  }

  testWidgets('typing a query shows habit, note and letter hits', (
    tester,
  ) async {
    final habitId = await seedHabit('Утренний бег');
    final archivedId = await seedHabit('Бег трусцой', archived: true);
    final noteDate = pinned.subtract(const Duration(days: 3));
    await db.dayNotesDao.upsertNote(
      noteDate.unixSeconds,
      moment: 'лёгкий бег с утра',
    );
    // Query upper-case «БЕГ» must match lower-case «бег» (Cyrillic-safe).
    final letterId = await db.lettersDao.addLetter(
      createdAt: DateTime.utc(2026, 1, 1).unixSeconds,
      deliverAt: pinned.subtract(const Duration(days: 1)).unixSeconds,
      body: 'твой бег менял всё',
    );

    await pumpSearch(tester);

    expect(find.byKey(K.searchScreen), findsOneWidget);
    expect(find.byKey(K.searchField), findsOneWidget);
    expect(find.text('Ничего не нашлось'), findsNothing);

    await tester.enterText(find.byKey(K.searchField), 'БЕГ');
    await settle(tester);

    expect(find.text('Привычки'), findsOneWidget);
    expect(find.text('Моменты'), findsOneWidget);
    expect(find.text('Письма'), findsOneWidget);
    expect(find.byKey(K.searchHabit(habitId)), findsOneWidget);
    expect(find.byKey(K.searchHabit(archivedId)), findsOneWidget);
    expect(find.text('В архиве'), findsOneWidget);
    expect(find.byKey(K.searchNote(noteDate.unixSeconds)), findsOneWidget);
    expect(find.byKey(K.searchLetter(letterId)), findsOneWidget);
    await unmountTree(tester);
  });

  testWidgets('no matches shows «Ничего не нашлось»', (tester) async {
    await seedHabit('Чтение');
    await pumpSearch(tester);

    await tester.enterText(find.byKey(K.searchField), 'плавание');
    await settle(tester);

    expect(find.text('Ничего не нашлось'), findsOneWidget);
    await unmountTree(tester);
  });

  testWidgets('tapping a habit opens its detail screen', (tester) async {
    final habitId = await seedHabit('Утренний бег');
    await pumpSearch(tester);

    await tester.enterText(find.byKey(K.searchField), 'бег');
    await settle(tester);
    await tester.tap(find.byKey(K.searchHabit(habitId)));
    await settle(tester);

    expect(find.text('HabitDetail $habitId'), findsOneWidget);
    await unmountTree(tester);
  });

  testWidgets('tapping a note opens the month spread on its date', (
    tester,
  ) async {
    final noteDate = pinned.subtract(const Duration(days: 40));
    await db.dayNotesDao.upsertNote(noteDate.unixSeconds, moment: 'пробежка');
    await pumpSearch(tester);

    await tester.enterText(find.byKey(K.searchField), 'пробежка');
    await settle(tester);
    await tester.tap(find.byKey(K.searchNote(noteDate.unixSeconds)));
    await settle(tester);

    expect(find.text('MonthSpread ${noteDate.unixSeconds}'), findsOneWidget);
    await unmountTree(tester);
  });

  testWidgets('tapping an opened letter opens the letter screen', (
    tester,
  ) async {
    final letterId = await db.lettersDao.addLetter(
      createdAt: DateTime.utc(2026, 1, 1).unixSeconds,
      deliverAt: pinned.subtract(const Duration(days: 1)).unixSeconds,
      body: 'пробежка была лучшей',
    );
    await pumpSearch(tester);

    await tester.enterText(find.byKey(K.searchField), 'пробежка');
    await settle(tester);
    await tester.tap(find.byKey(K.searchLetter(letterId)));
    await settle(tester);

    expect(find.text('LetterScreen'), findsOneWidget);
    await unmountTree(tester);
  });

  testWidgets('tapping a locked letter shows a snackbar instead', (
    tester,
  ) async {
    final deliverAt = pinned.add(const Duration(days: 10));
    final letterId = await db.lettersDao.addLetter(
      createdAt: DateTime.utc(2026, 1, 1).unixSeconds,
      deliverAt: deliverAt.unixSeconds,
      body: 'пробежка в будущем',
    );
    await pumpSearch(tester);

    await tester.enterText(find.byKey(K.searchField), 'пробежка');
    await settle(tester);
    await tester.tap(find.byKey(K.searchLetter(letterId)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Это письмо ещё закрыто'), findsOneWidget);
    expect(find.text('LetterScreen'), findsNothing);
    expect(find.byKey(K.searchLetter(letterId)), findsOneWidget);
    await unmountTree(tester);
  });
}
