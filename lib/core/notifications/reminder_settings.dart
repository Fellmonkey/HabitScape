import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/reminders/domain/reminder_spec.dart';
import '../settings/shared_prefs.dart';

/// Whether local reminders are enabled. Opt-in: default off, so a fresh
/// install never nags without the user asking for it.
final notificationEnabledProvider = FutureProvider<bool>((ref) async {
  final prefs = await ref.watch(sharedPrefsProvider.future);
  return prefs.getBool(notificationEnabledKey) ?? false;
});

const notificationEnabledKey = 'notifications_enabled';

/// The user-chosen scope of reminders. Absent = everything (legacy / before
/// the first-launch prompt).
final notificationKindsProvider = FutureProvider<Set<ReminderKind>>((
  ref,
) async {
  final prefs = await ref.watch(sharedPrefsProvider.future);
  final raw = prefs.getStringList(notificationKindsKey) ?? const [];
  if (raw.isEmpty) return ReminderKind.values.toSet();
  return {
    for (final name in raw)
      if (ReminderKind.values.any((k) => k.name == name))
        ReminderKind.values.firstWhere((k) => k.name == name),
  };
});

const notificationKindsKey = 'notifications_kinds';

/// SharedPreferences keys for the per-kind reminder times (minutes since
/// midnight) and the optional quiet-hours window.
const reminderTimeNudgeKey = 'reminder_time_nudge';
const reminderTimeWeekSummaryKey = 'reminder_time_weekSummary';
const reminderTimeMonthSummaryKey = 'reminder_time_monthSummary';
const reminderTimeMomentKey = 'reminder_time_moment';
const reminderTimeReturningKey = 'reminder_time_returning';
const reminderTimeQuietStartKey = 'reminder_time_quietStart';
const reminderTimeQuietEndKey = 'reminder_time_quietEnd';

/// The user-configured global reminder times. Absent values fall back to
/// the [ReminderTimes] defaults.
final reminderTimesProvider = FutureProvider<ReminderTimes>((ref) async {
  final prefs = await ref.watch(sharedPrefsProvider.future);
  const defaults = ReminderTimes();
  return ReminderTimes(
    nudgeMinutes: prefs.getInt(reminderTimeNudgeKey) ?? defaults.nudgeMinutes,
    weekSummaryMinutes:
        prefs.getInt(reminderTimeWeekSummaryKey) ?? defaults.weekSummaryMinutes,
    monthSummaryMinutes:
        prefs.getInt(reminderTimeMonthSummaryKey) ??
        defaults.monthSummaryMinutes,
    returningMinutes:
        prefs.getInt(reminderTimeReturningKey) ?? defaults.returningMinutes,
    momentMinutes:
        prefs.getInt(reminderTimeMomentKey) ?? defaults.momentMinutes,
    quietStartMinutes: prefs.getInt(reminderTimeQuietStartKey),
    quietEndMinutes: prefs.getInt(reminderTimeQuietEndKey),
  );
});

/// Whether the first-launch explainer was already shown/answered.
const notificationPromptedKey = 'notifications_prompted';

/// The single command surface for the reminders toggle and first-launch
/// prompt.
class NotificationActions extends Notifier<void> {
  @override
  void build() {}

  Future<void> setEnabled(bool value) async {
    final prefs = await ref.read(sharedPrefsProvider.future);
    await prefs.setBool(notificationEnabledKey, value);
    ref.invalidate(notificationEnabledProvider);
  }

  Future<void> setKinds(Set<ReminderKind> kinds) async {
    final prefs = await ref.read(sharedPrefsProvider.future);
    await prefs.setStringList(
      notificationKindsKey,
      kinds.map((k) => k.name).toList(),
    );
    ref.invalidate(notificationKindsProvider);
  }

  /// Persists the whole [ReminderTimes] set; null quiet-hours bounds are
  /// removed so the provider reads them back as unset.
  Future<void> setReminderTimes(ReminderTimes times) async {
    final prefs = await ref.read(sharedPrefsProvider.future);
    await prefs.setInt(reminderTimeNudgeKey, times.nudgeMinutes);
    await prefs.setInt(reminderTimeWeekSummaryKey, times.weekSummaryMinutes);
    await prefs.setInt(reminderTimeMonthSummaryKey, times.monthSummaryMinutes);
    await prefs.setInt(reminderTimeMomentKey, times.momentMinutes);
    await prefs.setInt(reminderTimeReturningKey, times.returningMinutes);
    if (times.quietStartMinutes == null) {
      await prefs.remove(reminderTimeQuietStartKey);
    } else {
      await prefs.setInt(reminderTimeQuietStartKey, times.quietStartMinutes!);
    }
    if (times.quietEndMinutes == null) {
      await prefs.remove(reminderTimeQuietEndKey);
    } else {
      await prefs.setInt(reminderTimeQuietEndKey, times.quietEndMinutes!);
    }
    ref.invalidate(reminderTimesProvider);
  }

  /// Whether the first-launch prompt has already been answered. A legacy
  /// install that enabled reminders before this flag existed is migrated by
  /// recording the answer here, so the prompt is shown at most once.
  Future<bool> promptAlreadyAnswered() async {
    final prefs = await ref.read(sharedPrefsProvider.future);
    if (prefs.getBool(notificationPromptedKey) ?? false) return true;
    if (prefs.getBool(notificationEnabledKey) ?? false) {
      await prefs.setBool(notificationPromptedKey, true);
      return true;
    }
    return false;
  }

  /// Records the first-launch answer. [allowed] is whether the OS granted
  /// permission for the chosen scope; when false reminders stay off.
  Future<void> finishFirstLaunchPrompt({
    required Set<ReminderKind>? kinds,
    required bool allowed,
  }) async {
    final prefs = await ref.read(sharedPrefsProvider.future);
    await prefs.setBool(notificationPromptedKey, true);
    if (kinds == null) {
      await setEnabled(false);
      return;
    }
    if (!allowed) {
      await setEnabled(false);
      return;
    }
    await setKinds(kinds);
    await setEnabled(true);
  }
}

final notificationActionsProvider = NotifierProvider<NotificationActions, void>(
  NotificationActions.new,
);
