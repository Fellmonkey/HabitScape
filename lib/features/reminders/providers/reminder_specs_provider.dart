import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/reminder_settings.dart';
import '../../../core/settings/exposure.dart';
import '../../../core/settings/today.dart';
import '../../../domain/enums.dart';
import '../../../domain/models/entities.dart';
import '../../../domain/moment.dart';
import '../../../domain/utils/date_helpers.dart';
import '../../habits/providers/day_note_providers.dart';
import '../../habits/providers/habit_streams.dart';
import '../../habits/providers/month_summary_providers.dart';
import '../../week/providers/week_providers.dart';
import '../domain/reminder_spec.dart';
import '../domain/reminder_templates.dart';

/// The expected OS schedule for the current app state. Deriving this in a
/// provider keeps the gate a pure side-effect host: it only reconciles the
/// result with the scheduler.
class ReminderSpecSet {
  const ReminderSpecSet({required this.enabled, required this.specs});

  final bool enabled;
  final List<ReminderSpec> specs;
}

final reminderSpecsProvider = Provider<ReminderSpecSet>((ref) {
  final enabled = ref.watch(notificationEnabledProvider).value ?? false;
  final kinds = ref.watch(notificationKindsProvider).value;
  final habits = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
  final weekLogs =
      ref.watch(currentWeekLogsProvider).value ?? const <HabitLog>[];
  final week = ref.watch(weekSummaryProvider).value;
  final month = ref.watch(monthSummaryProvider).value;
  final note = ref.watch(todayDayNoteProvider).value;
  final exposure = ref.watch(exposureProvider).value;
  final now = ref.watch(clockProvider).now();
  final times = ref.watch(reminderTimesProvider).value ?? const ReminderTimes();

  // Handled today = explicitly logged today (done or skipped). A pending
  // row (partial quantified logging / a note) is not handled yet.
  final todayTimestamp = now.toMidnight.unixSeconds;
  final handledTodayHabitIds = <int>{
    for (final log in weekLogs)
      if (log.date == todayTimestamp && log.status != LogStatus.pending)
        log.habitId,
  };
  final doneThisWeekByHabitId = <int, int>{};
  for (final log in weekLogs) {
    if (log.status == LogStatus.done) {
      doneThisWeekByHabitId[log.habitId] =
          (doneThisWeekByHabitId[log.habitId] ?? 0) + 1;
    }
  }

  final specs = enabled && kinds != null
      ? buildReminderSpecs(
          habits: habits,
          weekSummaryAvailable: week?.shouldShow ?? false,
          monthSummaryAvailable: month?.shouldShow ?? false,
          hasNoteToday: note != null && hasMoment(note.moment),
          now: now,
          lastSeenDate: exposure?.lastSeenDate,
          enabledKinds: kinds,
          handledTodayHabitIds: handledTodayHabitIds,
          doneThisWeekByHabitId: doneThisWeekByHabitId,
          times: times,
        )
      : const <ReminderSpec>[];

  return ReminderSpecSet(enabled: enabled, specs: specs);
});
