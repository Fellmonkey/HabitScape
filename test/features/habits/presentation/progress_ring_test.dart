import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:habitscape/features/habits/presentation/widgets/progress_ring.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('announces today completion as one semantics label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: ProgressRing(progress: 0.4)),
      ),
    );

    expect(find.bySemanticsLabel('Выполнено сегодня: 40%'), findsOneWidget);
    handle.dispose();
  });
}
