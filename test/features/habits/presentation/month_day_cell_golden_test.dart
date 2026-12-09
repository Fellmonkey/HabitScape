import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/domain/completion.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/features/habits/presentation/widgets/month_calendar_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../../../fixtures/golden_setup.dart';

void main() {
  setUpAll(() async {
    installTolerantGoldenComparator(
      Uri.parse(
        'test/features/habits/presentation/month_day_cell_golden_test.dart',
      ),
    );
    await loadGoldenFonts();
  });

  MonthSpreadDay day({
    required int dayOfMonth,
    int expected = 3,
    int done = 0,
    DayMood? mood,
    String? moment,
  }) => MonthSpreadDay(
    date: DateTime.utc(2026, 6, dayOfMonth),
    expected: expected,
    done: done,
    mood: mood,
    timeQuality: null,
    moment: moment,
  );

  Future<void> pumpCell(
    WidgetTester tester, {
    required MonthSpreadDay day,
    required bool isToday,
    required bool isFuture,
  }) => pumpGolden(
    tester,
    SizedBox(
      width: 56,
      child: MonthDayCell(
        day: day,
        isToday: isToday,
        isFuture: isFuture,
        onTap: (_) {},
      ),
    ),
    surfaceSize: const Size(200, 200),
  );

  testWidgets('month day cell golden: today', (tester) async {
    await pumpCell(
      tester,
      day: day(dayOfMonth: 15, done: 2),
      isToday: true,
      isFuture: false,
    );

    await expectLater(
      find.byType(MonthDayCell),
      matchesGoldenFile('goldens/month_day_cell_today.png'),
    );
  });

  testWidgets('month day cell golden: mood + moment', (tester) async {
    await pumpCell(
      tester,
      day: day(
        dayOfMonth: 14,
        done: 3,
        mood: DayMood.good,
        moment: 'Прогулка в парке',
      ),
      isToday: false,
      isFuture: false,
    );

    await expectLater(
      find.byType(MonthDayCell),
      matchesGoldenFile('goldens/month_day_cell_mood_moment.png'),
    );
  });

  testWidgets('month day cell golden: empty', (tester) async {
    await pumpCell(
      tester,
      day: day(dayOfMonth: 13, expected: 0),
      isToday: false,
      isFuture: false,
    );

    await expectLater(
      find.byType(MonthDayCell),
      matchesGoldenFile('goldens/month_day_cell_empty.png'),
    );
  });
}
