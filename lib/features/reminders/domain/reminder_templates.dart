import '../../../domain/enums.dart';
import '../../../domain/models/entities.dart';
import '../../../domain/scheduling.dart';
import '../../../domain/utils/date_helpers.dart';
import '../../../domain/week_policy.dart';
import 'reminder_spec.dart';

/// The habit-reminder fire hour for a configured time of day. Habits without
/// a preferred time (`anytime`) get no reminder — the user did not choose
/// when to be nudged.
int? reminderHourFor(TimeOfDay tod) => switch (tod) {
  TimeOfDay.morning => 8,
  TimeOfDay.afternoon => 14,
  TimeOfDay.evening => 20,
  TimeOfDay.anytime => null,
};

const _habitBody = 'Ещё не отмечена сегодня. Отметь — это займёт пару минут.';

/// The fire clock for [habit]: an exact per-habit reminder time wins over
/// the configured time-of-day bucket. An out-of-range exact time falls back
/// to the bucket; `anytime` without a valid exact time gets no reminder.
({int hour, int minute})? reminderClockFor(Habit habit) {
  final exact = habit.reminderMinutes;
  if (exact != null && exact >= 0 && exact < 1440) {
    return (hour: exact ~/ 60, minute: exact % 60);
  }
  final bucketHour = reminderHourFor(TimeOfDay.fromString(habit.timeOfDay));
  if (bucketHour == null) return null;
  return (hour: bucketHour, minute: 0);
}

/// [reminderClockFor] expressed as minutes since midnight.
int? reminderMinutesFor(Habit habit) {
  final clock = reminderClockFor(habit);
  if (clock == null) return null;
  return clock.hour * 60 + clock.minute;
}

/// Builds a [DateTime] at [minutes] since midnight on [day]'s calendar
/// fields, in the same UTC/local mode as requested.
DateTime _atMinutes(DateTime day, int minutes, {required bool utc}) {
  final hour = minutes ~/ 60;
  final minute = minutes % 60;
  return utc
      ? DateTime.utc(day.year, day.month, day.day, hour, minute)
      : DateTime(day.year, day.month, day.day, hour, minute);
}

/// Defers [candidate] out of the quiet-hours window in [times], if any.
/// A candidate inside the window moves to the window's end (the next day
/// when the window wraps midnight). A degenerate start == end window and
/// the absence of quiet hours leave the candidate untouched.
DateTime globalFireAt(DateTime candidate, ReminderTimes times) {
  if (!times.hasQuietHours) return candidate;
  final start = times.quietStartMinutes!;
  final end = times.quietEndMinutes!;
  if (start == end) return candidate;
  final minutes = candidate.hour * 60 + candidate.minute;
  final wraps = start > end;
  final int? offsetDays;
  if (!wraps) {
    offsetDays = (minutes >= start && minutes < end) ? 0 : null;
  } else if (minutes >= start) {
    offsetDays = 1;
  } else if (minutes < end) {
    offsetDays = 0;
  } else {
    offsetDays = null;
  }
  if (offsetDays == null) return candidate;
  final base = candidate.isUtc
      ? DateTime.utc(
          candidate.year,
          candidate.month,
          candidate.day + offsetDays,
        )
      : DateTime(candidate.year, candidate.month, candidate.day + offsetDays);
  return _atMinutes(base, end, utc: candidate.isUtc);
}

/// Whether [habit] is due on [day]: not archived, already created, and
/// expected by its schedule that day. For `xPerWeek` habits the week's
/// quota (completions in [doneThisWeekByHabitId]) also gates due-ness.
bool reminderDueOn(
  Habit habit,
  DateTime day, {
  Map<int, int> doneThisWeekByHabitId = const {},
}) {
  if (habit.isArchived) return false;
  final date = day.toMidnight;
  if (date.isBefore(habit.createdDate.toMidnight)) return false;
  final frequency = HabitFrequency.fromHabit(habit);
  if (frequency is XPerWeekFrequency &&
      (doneThisWeekByHabitId[habit.id] ?? 0) >= frequency.x) {
    return false;
  }
  return frequency.isExpectedOn(createdAt: habit.createdDate, today: date);
}

/// The next fire instants for [habit]'s rolling one-shot reminders: at most
/// [maxOccurrences] expected days from [now] onward. Today's occurrence is
/// dropped when its fire time has passed or the habit was already handled
/// (done or skipped) today — later days are unaffected. `xPerWeek` habits
/// are capped by their weekly quota: the current week only gets the
/// remaining quota, future weeks reset.
List<DateTime> nextHabitReminderDays({
  required Habit habit,
  required DateTime now,
  Set<int> handledTodayHabitIds = const {},
  Map<int, int> doneThisWeekByHabitId = const {},
  ReminderTimes times = const ReminderTimes(),
  int maxOccurrences = 7,
}) {
  if (habit.isArchived || maxOccurrences <= 0) return const [];
  final clock = reminderClockFor(habit);
  if (clock == null) return const [];
  final clockMinutes = clock.hour * 60 + clock.minute;
  final frequency = HabitFrequency.fromHabit(habit);
  final quota = frequency is XPerWeekFrequency ? frequency.x : null;
  final doneThisWeek = doneThisWeekByHabitId[habit.id] ?? 0;

  final today = now.toMidnight;
  final created = habit.createdDate.toMidnight;
  var day = today.isBefore(created) ? created : today;
  final horizon = day.add(const Duration(days: 366));
  final thisWeekStart = weekStartOf(today);
  final generatedByWeek = <DateTime, int>{};
  final results = <DateTime>[];

  while (results.length < maxOccurrences && !day.isAfter(horizon)) {
    final isToday = day == today;
    final handledToday = isToday && handledTodayHabitIds.contains(habit.id);
    if (!handledToday &&
        frequency.isExpectedOn(createdAt: habit.createdDate, today: day)) {
      var due = true;
      if (quota != null) {
        final weekStart = weekStartOf(day);
        final cap = weekStart == thisWeekStart ? quota - doneThisWeek : quota;
        due = generatedByWeek[weekStart] != null
            ? (generatedByWeek[weekStart]! < cap)
            : cap > 0;
      }
      if (due) {
        final fire = globalFireAt(
          _atMinutes(day, clockMinutes, utc: now.isUtc),
          times,
        );
        if (fire.isAfter(now)) {
          results.add(fire);
          if (quota != null) {
            final weekStart = weekStartOf(day);
            generatedByWeek[weekStart] = (generatedByWeek[weekStart] ?? 0) + 1;
          }
        }
      }
    }
    day = day.add(const Duration(days: 1));
  }
  return List.unmodifiable(results);
}

/// The one-shot spec for the «later» (+15 minutes) reminder of a habit.
ReminderSpec snoozeSpecFor({
  required int habitId,
  required String habitName,
  required DateTime now,
  ReminderTimes times = const ReminderTimes(),
}) {
  final fire = globalFireAt(now.add(const Duration(minutes: 15)), times);
  return ReminderSpec(
    id: ReminderIds.snooze(habitId, fire),
    title: habitName,
    body: _habitBody,
    hour: fire.hour,
    minute: fire.minute,
    kind: ReminderKind.habit,
    date: fire.toMidnight,
    payload: '/habit/$habitId',
  );
}

/// After this many days without a visit a soft «you haven't visited» return
/// reminder is scheduled (from the last seen day).
const absentReminderMinDays = 3;

/// Builds the full expected set of reminders for a given app state. Pure:
/// no plugins, no IO — the gate feeds it provider values and syncs the
/// result to the OS.
///
/// Scenarios:
/// 1. Habit reminders — rolling one-shots at the habit's configured time
///    (see [nextHabitReminderDays]).
/// 2. Evening nudge — if habits due today are still unhandled.
/// 3. Week summary — closing window (Sunday or Monday, one shot).
/// 4. Month summary — each remaining day of the last-3-days window.
/// 5. Moment of the day — evening invite when nothing is written today.
/// 6. Return nudge after [absentReminderMinDays] without a visit.
///
/// [enabledKinds] filters by the user's chosen scope (first-launch prompt /
/// settings); when omitted, everything is included. [now] is the explicit
/// clock. [handledTodayHabitIds] holds habits already done *or skipped*
/// today. [doneTodayHabitIds] is a legacy alias (done-only) unioned into
/// the handled set for callers that have not migrated yet. Global reminder
/// times and quiet hours come from [times].
List<ReminderSpec> buildReminderSpecs({
  required List<Habit> habits,
  required bool weekSummaryAvailable,
  required bool monthSummaryAvailable,
  required bool hasNoteToday,
  required DateTime now,
  DateTime? lastSeenDate,
  Set<ReminderKind> enabledKinds = const {
    ReminderKind.habit,
    ReminderKind.nudge,
    ReminderKind.weekSummary,
    ReminderKind.monthSummary,
    ReminderKind.moment,
    ReminderKind.returning,
  },
  Set<int> handledTodayHabitIds = const {},
  Set<int> doneTodayHabitIds = const {},
  Map<int, int> doneThisWeekByHabitId = const {},
  ReminderTimes times = const ReminderTimes(),
}) {
  final specs = <ReminderSpec>[];
  final midnight = now.toMidnight;
  final handledToday = <int>{...handledTodayHabitIds, ...doneTodayHabitIds};

  ReminderSpec globalSpec({
    required int id,
    required String title,
    required String body,
    required int minutes,
    required DateTime day,
    required ReminderKind kind,
  }) {
    final fire = globalFireAt(_atMinutes(day, minutes, utc: now.isUtc), times);
    return ReminderSpec(
      id: id,
      title: title,
      body: body,
      hour: fire.hour,
      minute: fire.minute,
      kind: kind,
      date: fire.toMidnight,
      payload: '/',
    );
  }

  // 1. Habit reminders: rolling one-shots. Handling today drops only
  // today's occurrence; the remaining occurrences stay scheduled.
  if (enabledKinds.contains(ReminderKind.habit)) {
    for (final habit in habits) {
      if (habit.isArchived) continue;
      final days = nextHabitReminderDays(
        habit: habit,
        now: now,
        handledTodayHabitIds: handledToday,
        doneThisWeekByHabitId: doneThisWeekByHabitId,
        times: times,
      );
      for (var index = 0; index < days.length; index++) {
        final fire = days[index];
        specs.add(
          ReminderSpec(
            id: ReminderIds.habitOccurrence(habit.id, index),
            title: habit.name,
            body: _habitBody,
            hour: fire.hour,
            minute: fire.minute,
            kind: ReminderKind.habit,
            date: fire.toMidnight,
            payload: '/habit/${habit.id}',
          ),
        );
      }
    }
  }

  // 2. Evening nudge when habits due today are still unhandled.
  if (enabledKinds.contains(ReminderKind.nudge)) {
    final pending = habits
        .where(
          (h) =>
              !handledToday.contains(h.id) &&
              reminderDueOn(
                h,
                midnight,
                doneThisWeekByHabitId: doneThisWeekByHabitId,
              ),
        )
        .length;
    if (pending > 0) {
      specs.add(
        globalSpec(
          id: ReminderIds.eveningNudge,
          title: 'Вечер в Теплице',
          body:
              'Остались неотмеченные привычки. Подведи итог дня — '
              'это займёт минуту.',
          minutes: times.nudgeMinutes,
          day: midnight,
          kind: ReminderKind.nudge,
        ),
      );
    }
  }

  // 3. Week summary: the same closing window the week card uses.
  if (enabledKinds.contains(ReminderKind.weekSummary) &&
      weekSummaryAvailable &&
      isWeekSummaryWindow(midnight)) {
    specs.add(
      globalSpec(
        id: ReminderIds.weekSummary,
        title: 'Итог недели',
        body:
            'Неделя прожита. Посмотри, какой она была, и выбери '
            'намерение на следующую.',
        minutes: times.weekSummaryMinutes,
        day: midnight,
        kind: ReminderKind.weekSummary,
      ),
    );
  }

  // 4. Month summary: one shot per remaining day of the closing window.
  final dim = daysInMonth(midnight.year, midnight.month);
  if (enabledKinds.contains(ReminderKind.monthSummary) &&
      monthSummaryAvailable &&
      midnight.day >= dim - 2) {
    var offset = 0;
    for (var day = midnight.day; day <= dim; day++) {
      specs.add(
        globalSpec(
          id: ReminderIds.monthSummaryStart + offset,
          title: 'Итог месяца',
          body:
              'Месяц подходит к концу. Подведи итог, пока он свежий '
              'в памяти.',
          minutes: times.monthSummaryMinutes,
          day: DateTime.utc(midnight.year, midnight.month, day),
          kind: ReminderKind.monthSummary,
        ),
      );
      offset++;
    }
  }

  // 5. Moment of the day: evening invite when nothing is written yet.
  if (enabledKinds.contains(ReminderKind.moment) && !hasNoteToday) {
    specs.add(
      globalSpec(
        id: ReminderIds.moment,
        title: 'Момент дня',
        body:
            'Сохрани один миг сегодняшнего дня — одна строка, и он '
            'останется с тобой.',
        minutes: times.momentMinutes,
        day: midnight,
        kind: ReminderKind.moment,
      ),
    );
  }

  // 6. Return nudge: if the user hasn't visited for a while, schedule a
  // soft reminder for [absentReminderMinDays] after the last seen day. The
  // moment they open the app again the last-seen day moves forward and this
  // reminder is replaced — so it only ever fires during a real absence.
  if (enabledKinds.contains(ReminderKind.returning) && lastSeenDate != null) {
    final fireAt = lastSeenDate.toMidnight.add(
      Duration(days: absentReminderMinDays),
    );
    if (fireAt.isAfter(midnight)) {
      specs.add(
        globalSpec(
          id: ReminderIds.returning,
          title: 'Теплица заждалась',
          body:
              'Давно не заходил. Твои привычки ждут — одна минута '
              'вернёт ритм.',
          minutes: times.returningMinutes,
          day: fireAt,
          kind: ReminderKind.returning,
        ),
      );
    }
  }

  return List.unmodifiable(specs);
}
