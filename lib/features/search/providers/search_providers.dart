import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/settings/today.dart';
import '../../../data/repository_providers.dart';
import '../../../domain/models/entities.dart';
import '../../habits/providers/habit_streams.dart';
import '../domain/search_all.dart';

// ── Query ────────────────────────────────────────────────────

/// The live search text. The search field writes it on every keystroke;
/// [searchResultsProvider] derives everything else from it.
class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String query) => state = query;
}

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(
  SearchQueryNotifier.new,
);

// ── Source streams ───────────────────────────────────────────

/// Every day note, newest first — the search haystack for moments.
final searchNotesProvider = StreamProvider<List<DayNote>>((ref) {
  return ref.watch(repositoriesProvider).dayNotes.watchAll();
});

/// Every letter — the search haystack for capsule bodies.
final searchLettersProvider = StreamProvider<List<Letter>>((ref) {
  return ref.watch(repositoriesProvider).letters.watchAll();
});

// ── Derived results ──────────────────────────────────────────

/// The composed search: active + archived habits, all moments, all letters,
/// filtered by the pure [searchAll] rule against the current query.
final searchResultsProvider = Provider<SearchResults>((ref) {
  final query = ref.watch(searchQueryProvider);
  final active = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
  final archived = ref.watch(archivedHabitsProvider).value ?? const <Habit>[];
  final notes = ref.watch(searchNotesProvider).value ?? const <DayNote>[];
  final letters = ref.watch(searchLettersProvider).value ?? const <Letter>[];
  final today = ref.watch(todayDateProvider);

  return searchAll(
    query: query,
    habits: [...active, ...archived],
    notes: notes,
    letters: letters,
    today: today,
  );
});
