import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/database/app_database.dart'
    show AppDatabase, HabitsCompanion;
import 'package:habitscape/core/database/database_provider.dart';
import 'package:habitscape/core/settings/today.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/features/search/domain/search_all.dart';
import 'package:habitscape/features/search/providers/search_providers.dart';

import '../../../fixtures/test_db.dart';
import '../../../fixtures/test_harness.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  final pinned = DateTime.utc(2026, 3, 15);

  setUp(() {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWith(() => FixedToday(pinned.unixSeconds)),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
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

  /// Waits until the derived results satisfy [test] (drift watch streams
  /// emit asynchronously; the plain provider reads their cached values).
  Future<SearchResults> nextResults(bool Function(SearchResults) test) {
    final completer = Completer<SearchResults>();
    final sub = container.listen(searchResultsProvider, (_, next) {
      if (test(next) && !completer.isCompleted) completer.complete(next);
    }, fireImmediately: true);
    addTearDown(sub.close);
    return completer.future.timeout(const Duration(seconds: 10));
  }

  test('blank query yields no results even with data present', () async {
    await seedHabit('Утренний бег');

    // Settle first so the streams have actually emitted the seeded habit.
    // Listen before awaiting `.future`: a bare read lets the auto-dispose
    // stream provider dispose itself mid-load and the future never lands.
    final notesSub = container.listen(searchNotesProvider, (_, _) {});
    addTearDown(notesSub.close);
    await container.read(searchNotesProvider.future);
    container.read(searchQueryProvider.notifier).setQuery('   ');
    final blank = await nextResults((r) => r.isEmpty);
    expect(blank.isEmpty, isTrue);
  });

  test('composes active + archived habits, notes and letters', () async {
    final activeId = await seedHabit('Утренний бег');
    final archivedId = await seedHabit('Бег по вечерам', archived: true);
    await seedHabit('Чтение');
    final noteDate = pinned.subtract(const Duration(days: 2));
    await db.dayNotesDao.upsertNote(noteDate.unixSeconds, moment: 'пробежка');
    await db.lettersDao.addLetter(
      createdAt: DateTime.utc(2026, 1, 1).unixSeconds,
      deliverAt: pinned.add(const Duration(days: 30)).unixSeconds,
      body: 'не забывай про бег',
    );

    container.read(searchQueryProvider.notifier).setQuery('БЕГ');
    final results = await nextResults(
      (r) => r.habits.length == 2 && r.letters.length == 1,
    );

    expect(
      results.habits.map((h) => h.id),
      containsAll([activeId, archivedId]),
    );
    expect(results.habits.map((h) => h.isArchived), contains(true));
    expect(results.notes, isEmpty);
    expect(results.letters.single.isLocked, isTrue);
    expect(results.letters.single.letter.body, 'не забывай про бег');
  });

  test('reacts to later inserts without touching the query', () async {
    container.read(searchQueryProvider.notifier).setQuery('плавание');
    await nextResults((r) => r.isEmpty);

    final id = await seedHabit('Плавание в бассейне');
    final results = await nextResults((r) => r.habits.any((h) => h.id == id));
    expect(results.habits.single.name, 'Плавание в бассейне');

    final noteDate = pinned.subtract(const Duration(days: 1));
    await db.dayNotesDao.upsertNote(
      noteDate.unixSeconds,
      moment: 'плавание с Андреем',
    );
    final withNote = await nextResults((r) => r.notes.isNotEmpty);
    expect(withNote.notes.single.date, noteDate.unixSeconds);
  });
}
