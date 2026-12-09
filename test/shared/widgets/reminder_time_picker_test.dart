import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/keys.dart';
import 'package:habitscape/shared/widgets/reminder_time_picker.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('reminderMinutesLabel', () {
    test('formats minutes since midnight as HH:mm', () {
      expect(reminderMinutesLabel(0), '00:00');
      expect(reminderMinutesLabel(450), '07:30');
      expect(reminderMinutesLabel(20 * 60), '20:00');
      expect(reminderMinutesLabel(1439), '23:59');
    });
  });

  group('ReminderTimePickerTile', () {
    testWidgets('shows the set time and fires tap/clear callbacks', (
      tester,
    ) async {
      var taps = 0;
      var clears = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReminderTimePickerTile(
              tileKey: K.habitReminderTime,
              title: 'Точное время',
              minutes: 450,
              onTap: () => taps++,
              onClear: () => clears++,
            ),
          ),
        ),
      );

      expect(find.byKey(K.habitReminderTime), findsOneWidget);
      expect(find.text('Точное время'), findsOneWidget);
      expect(find.text('07:30'), findsOneWidget);
      expect(find.byKey(K.habitReminderTimeClear), findsOneWidget);

      await tester.tap(find.byKey(K.habitReminderTimeClear));
      await tester.pump();
      expect(clears, 1);
      expect(taps, 0);

      await tester.tap(find.byKey(K.habitReminderTime));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('unset time shows the placeholder and no clear button', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReminderTimePickerTile(
              tileKey: K.settingsQuietStart,
              title: 'Начало тихих часов',
              minutes: null,
              onTap: () {},
              onClear: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(K.settingsQuietStart), findsOneWidget);
      expect(find.text('Не задано'), findsOneWidget);
      expect(find.byKey(K.habitReminderTimeClear), findsNothing);
    });
  });
}
