import '../../../domain/models/entities.dart';
import '../../../domain/utils/date_helpers.dart';

/// Per-section cap for search results — enough to scan, bounded to render.
const searchSectionCap = 50;

/// One letter hit, with its lock state resolved for [today].
///
/// The lock rule is copied here on purpose (search never imports a sibling
/// feature's domain): a letter is locked while it is unopened and its
/// delivery day is still ahead of today.
class LetterSearchHit {
  const LetterSearchHit({required this.letter, required this.isLocked});

  final Letter letter;
  final bool isLocked;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LetterSearchHit &&
          letter == other.letter &&
          isLocked == other.isLocked;

  @override
  int get hashCode => Object.hash(letter, isLocked);
}

/// Everything the search screen renders: one capped bucket per section.
class SearchResults {
  const SearchResults({
    required this.habits,
    required this.notes,
    required this.letters,
  });

  const SearchResults.empty()
    : habits = const [],
      notes = const [],
      letters = const [];

  final List<Habit> habits;
  final List<DayNote> notes;
  final List<LetterSearchHit> letters;

  bool get isEmpty => habits.isEmpty && notes.isEmpty && letters.isEmpty;
}

/// Pure substring search over habits, day moments and letters.
///
/// The query is trimmed and lower-cased (Dart's `toLowerCase` is
/// Cyrillic-safe, so «БЕГ» matches «бег»), and each haystack is lower-cased
/// the same way. A blank query matches nothing. Input order is preserved in
/// every section and each section is capped at [searchSectionCap] hits.
SearchResults searchAll({
  required String query,
  required List<Habit> habits,
  required List<DayNote> notes,
  required List<Letter> letters,
  required DateTime today,
}) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const SearchResults.empty();

  final todayTs = today.toMidnight.unixSeconds;

  final matchedHabits = <Habit>[];
  for (final habit in habits) {
    if (matchedHabits.length >= searchSectionCap) break;
    if (habit.name.toLowerCase().contains(needle)) {
      matchedHabits.add(habit);
    }
  }

  final matchedNotes = <DayNote>[];
  for (final note in notes) {
    if (matchedNotes.length >= searchSectionCap) break;
    final moment = note.moment;
    if (moment != null && moment.toLowerCase().contains(needle)) {
      matchedNotes.add(note);
    }
  }

  final matchedLetters = <LetterSearchHit>[];
  for (final letter in letters) {
    if (matchedLetters.length >= searchSectionCap) break;
    if (letter.body.toLowerCase().contains(needle)) {
      matchedLetters.add(
        LetterSearchHit(
          letter: letter,
          isLocked: !letter.isOpened && letter.deliverAt > todayTs,
        ),
      );
    }
  }

  return SearchResults(
    habits: List.unmodifiable(matchedHabits),
    notes: List.unmodifiable(matchedNotes),
    letters: List.unmodifiable(matchedLetters),
  );
}
