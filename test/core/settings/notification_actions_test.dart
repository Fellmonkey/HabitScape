import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/notifications/reminder_settings.dart';
import 'package:habitscape/core/settings/shared_prefs.dart';
import 'package:habitscape/features/reminders/domain/reminder_spec.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer containerFor(Map<String, Object> values) {
    SharedPreferences.setMockInitialValues(values);
    return ProviderContainer();
  }

  test('setEnabled and setKinds write through to prefs', () async {
    final container = containerFor({});
    addTearDown(container.dispose);
    final actions = container.read(notificationActionsProvider.notifier);

    await actions.setEnabled(true);
    await actions.setKinds(const {
      ReminderKind.moment,
      ReminderKind.weekSummary,
    });

    final prefs = await container.read(sharedPrefsProvider.future);
    expect(prefs.getBool(notificationEnabledKey), isTrue);
    expect(prefs.getStringList(notificationKindsKey), [
      'moment',
      'weekSummary',
    ]);
  });

  test('reminder times default when nothing was stored', () async {
    final container = containerFor({});
    addTearDown(container.dispose);

    final times = await container.read(reminderTimesProvider.future);
    expect(times, const ReminderTimes());
    expect(times.hasQuietHours, isFalse);
  });

  test('setReminderTimes round-trips times and quiet hours', () async {
    final container = containerFor({});
    addTearDown(container.dispose);
    final actions = container.read(notificationActionsProvider.notifier);

    const custom = ReminderTimes(
      nudgeMinutes: 18 * 60 + 15,
      weekSummaryMinutes: 17 * 60,
      monthSummaryMinutes: 17 * 60 + 30,
      momentMinutes: 22 * 60,
      returningMinutes: 16 * 60,
      quietStartMinutes: 22 * 60,
      quietEndMinutes: 8 * 60,
    );
    await actions.setReminderTimes(custom);

    final prefs = await container.read(sharedPrefsProvider.future);
    expect(prefs.getInt(reminderTimeNudgeKey), 18 * 60 + 15);
    expect(prefs.getInt(reminderTimeWeekSummaryKey), 17 * 60);
    expect(prefs.getInt(reminderTimeMonthSummaryKey), 17 * 60 + 30);
    expect(prefs.getInt(reminderTimeMomentKey), 22 * 60);
    expect(prefs.getInt(reminderTimeReturningKey), 16 * 60);
    expect(prefs.getInt(reminderTimeQuietStartKey), 22 * 60);
    expect(prefs.getInt(reminderTimeQuietEndKey), 8 * 60);

    expect(await container.read(reminderTimesProvider.future), custom);

    // Clearing the quiet window removes the keys again.
    await actions.setReminderTimes(
      custom.copyWith(quietStartMinutes: null, quietEndMinutes: null),
    );
    final cleared = await container.read(reminderTimesProvider.future);
    expect(cleared.quietStartMinutes, isNull);
    expect(cleared.quietEndMinutes, isNull);
    expect(cleared.nudgeMinutes, custom.nudgeMinutes);
  });

  test('legacy enabled install migrates the first-launch prompt', () async {
    final container = containerFor({notificationEnabledKey: true});
    addTearDown(container.dispose);

    expect(
      await container
          .read(notificationActionsProvider.notifier)
          .promptAlreadyAnswered(),
      isTrue,
    );
    final prefs = await container.read(sharedPrefsProvider.future);
    expect(prefs.getBool(notificationPromptedKey), isTrue);
  });

  test('first-launch refusal keeps reminders disabled', () async {
    final container = containerFor({});
    addTearDown(container.dispose);

    await container
        .read(notificationActionsProvider.notifier)
        .finishFirstLaunchPrompt(kinds: null, allowed: false);

    final prefs = await container.read(sharedPrefsProvider.future);
    expect(prefs.getBool(notificationPromptedKey), isTrue);
    expect(prefs.getBool(notificationEnabledKey), isFalse);
  });
}
