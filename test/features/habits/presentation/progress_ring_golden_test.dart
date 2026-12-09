import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/features/habits/presentation/widgets/progress_ring.dart';
import 'package:material_ui/material_ui.dart';

import '../../../fixtures/golden_setup.dart';

void main() {
  setUpAll(() async {
    installTolerantGoldenComparator(
      Uri.parse(
        'test/features/habits/presentation/progress_ring_golden_test.dart',
      ),
    );
    await loadGoldenFonts();
  });

  for (final (name, progress) in [
    ('progress_ring_0', 0.0),
    ('progress_ring_half', 0.5),
    ('progress_ring_full', 1.0),
  ]) {
    testWidgets('progress ring golden at $progress', (tester) async {
      await pumpGolden(
        tester,
        ProgressRing(progress: progress),
        surfaceSize: const Size(200, 200),
      );

      await expectLater(
        find.byType(ProgressRing),
        matchesGoldenFile('goldens/$name.png'),
      );
    });
  }
}
