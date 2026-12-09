import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/domain/models/entities.dart';
import 'package:habitscape/features/search/domain/search_all.dart';

Habit _habit(int id, String name) => Habit(
  id: id,
  name: name,
  icon: 'check',
  frequencyType: 'daily',
  frequencyValue: '{}',
  timeOfDay: 'anytime',
  isFocus: false,
  isArchived: false,
  createdAt: DateTime.utc(2026, 1, 1).unixSeconds,
);

Letter _letter(
  int id,
  String body, {
  required DateTime deliverAt,
  bool isOpened = false,
}) => Letter(
  id: id,
  createdAt: DateTime.utc(2026, 1, 1).unixSeconds,
  deliverAt: deliverAt.unixSeconds,
  body: body,
  isOpened: isOpened,
);

void main() {
  final today = DateTime.utc(2026, 3, 15);
  final future = today.add(const Duration(days: 30));
  final past = today.subtract(const Duration(days: 30));

  group('searchAll', () {
    test('blank query returns empty results', () {
      for (final query in ['', '   ', '\t\n']) {
        final results = searchAll(
          query: query,
          habits: [_habit(1, 'Бег')],
          notes: [DayNote(id: 1, date: today.unixSeconds, moment: 'бег')],
          letters: [_letter(1, 'бег', deliverAt: future)],
          today: today,
        );

        expect(results.isEmpty, isTrue, reason: 'query: ${query.codeUnits}');
      }
    });

    test('query is trimmed and case-insensitive for Cyrillic', () {
      final results = searchAll(
        query: '  БЕГ ',
        habits: [_habit(1, 'утренний бег'), _habit(2, 'Чтение')],
        notes: const [],
        letters: const [],
        today: today,
      );

      expect(results.habits.map((h) => h.id), [1]);
    });

    test('matches habit name, note moment and letter body', () {
      final results = searchAll(
        query: 'сон',
        habits: [_habit(1, 'Сон до 23:00'), _habit(2, 'Бег')],
        notes: [
          DayNote(id: 1, date: past.unixSeconds, moment: 'плохой сон'),
          DayNote(id: 2, date: today.unixSeconds, moment: 'рано встал'),
          DayNote(id: 3, date: future.unixSeconds),
        ],
        letters: [
          _letter(1, 'береги свой сон', deliverAt: future),
          _letter(2, 'про бег', deliverAt: future),
        ],
        today: today,
      );

      expect(results.habits.map((h) => h.id), [1]);
      expect(results.notes.map((n) => n.id), [1]);
      expect(results.letters.map((h) => h.letter.id), [1]);
    });

    test('locked means unopened and deliverAt after today', () {
      final results = searchAll(
        query: 'письмо',
        habits: const [],
        notes: const [],
        letters: [
          _letter(1, 'письмо locked', deliverAt: future),
          _letter(2, 'письмо due today', deliverAt: today),
          _letter(3, 'письмо past', deliverAt: past),
          _letter(4, 'письмо opened future', deliverAt: future, isOpened: true),
        ],
        today: today,
      );

      expect(results.letters.map((h) => h.isLocked), [
        true,
        false,
        false,
        false,
      ]);
    });

    test('preserves input order in every section', () {
      final results = searchAll(
        query: 'а',
        habits: [_habit(3, 'А три'), _habit(1, 'А один'), _habit(2, 'А два')],
        notes: [
          DayNote(id: 3, date: future.unixSeconds, moment: 'три а'),
          DayNote(id: 1, date: past.unixSeconds, moment: 'один а'),
        ],
        letters: [
          _letter(2, 'а два', deliverAt: future),
          _letter(1, 'а один', deliverAt: future),
        ],
        today: today,
      );

      expect(results.habits.map((h) => h.id), [3, 1, 2]);
      expect(results.notes.map((n) => n.id), [3, 1]);
      expect(results.letters.map((h) => h.letter.id), [2, 1]);
    });

    test('caps each section at 50 hits', () {
      final results = searchAll(
        query: 'бег',
        habits: [for (var i = 0; i < 60; i++) _habit(i + 1, 'бег $i')],
        notes: [
          for (var i = 0; i < 60; i++)
            DayNote(
              id: i + 1,
              date: past.add(Duration(days: i)).unixSeconds,
              moment: 'бег $i',
            ),
        ],
        letters: [
          for (var i = 0; i < 60; i++)
            _letter(i + 1, 'бег $i', deliverAt: future),
        ],
        today: today,
      );

      expect(results.habits, hasLength(50));
      expect(results.notes, hasLength(50));
      expect(results.letters, hasLength(50));
      expect(results.habits.map((h) => h.id), [
        for (var i = 1; i <= 50; i++) i,
      ]);
    });
  });
}
