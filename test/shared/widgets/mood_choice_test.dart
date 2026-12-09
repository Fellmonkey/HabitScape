import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/keys.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/shared/widgets/mood_choice.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpChoice(
    WidgetTester tester, {
    required bool selected,
    required VoidCallback onTap,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: MoodChoice(
            mood: DayMood.good,
            selected: selected,
            onTap: onTap,
          ),
        ),
      ),
    );
  }

  testWidgets('selected choice is a labelled selected button, 48dp tall', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();

    await pumpChoice(tester, selected: true, onTap: () {});

    expect(
      tester.getSize(find.byKey(K.dayMomentMood('good'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(find.bySemanticsLabel('Хорошо'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Хорошо')),
      matchesSemantics(
        label: 'Хорошо',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('unselected choice reports a non-selected button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();

    await pumpChoice(tester, selected: false, onTap: () {});

    expect(
      tester.getSemantics(find.bySemanticsLabel('Хорошо')),
      matchesSemantics(
        label: 'Хорошо',
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('tap still fires the callback', (tester) async {
    var taps = 0;
    await pumpChoice(tester, selected: false, onTap: () => taps++);

    await tester.tap(find.byKey(K.dayMomentMood('good')));
    await tester.pump();

    expect(taps, 1);
  });
}
