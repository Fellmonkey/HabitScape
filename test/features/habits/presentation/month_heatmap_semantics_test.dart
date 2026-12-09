import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/domain/models/entities.dart';
import 'package:habitscape/features/habits/presentation/widgets/month_heatmap.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  HabitLog log(int day, LogStatus status) => HabitLog(
    id: day,
    habitId: 1,
    date: DateTime.utc(2026, 3, day).unixSeconds,
    status: status,
  );

  testWidgets('speaks one aggregate label and no bare day numbers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: HeatmapGrid(
            logs: [
              log(1, LogStatus.done),
              log(2, LogStatus.skip),
              log(3, LogStatus.pending),
            ],
            year: 2026,
            month: 3,
            today: DateTime.utc(2026, 3, 10),
          ),
        ),
      ),
    );

    // Elapsed days are 1..10 March: 1 done, 1 skipped, 8 without a mark
    // (the pending day and the untouched days). Future days are excluded.
    expect(
      find.bySemanticsLabel(
        'Март 2026: выполнено — 1, пропущено — 1, без отметок — 8',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'^\d{1,2}$')), findsNothing);
    handle.dispose();
  });
}
