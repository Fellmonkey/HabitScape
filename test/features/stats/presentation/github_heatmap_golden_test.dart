import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/domain/completion.dart';
import 'package:habitscape/features/stats/presentation/widgets/github_heatmap.dart';
import 'package:material_ui/material_ui.dart';

import '../../../fixtures/golden_setup.dart';

void main() {
  setUpAll(() async {
    installTolerantGoldenComparator(
      Uri.parse(
        'test/features/stats/presentation/github_heatmap_golden_test.dart',
      ),
    );
    await loadGoldenFonts();
  });

  /// 365 days, oldest first — same shape the stats screen feeds in.
  List<DayCompletion> yearDays() {
    final start = DateTime.utc(2025, 9, 14);
    return [
      for (var i = 0; i < 365; i++)
        DayCompletion(
          date: start.add(Duration(days: i)),
          expected: 3,
          done: i % 4 == 0 ? 3 : 1,
        ),
    ];
  }

  testWidgets('github heatmap golden (width 900)', (tester) async {
    await pumpGolden(
      tester,
      SizedBox(width: 900, child: GithubHeatmap(days: yearDays())),
      surfaceSize: const Size(1000, 300),
    );

    await expectLater(
      find.byType(GithubHeatmap),
      matchesGoldenFile('goldens/github_heatmap.png'),
    );
  });
}
