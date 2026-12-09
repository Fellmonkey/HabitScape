import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/domain/models/entities.dart';
import 'package:habitscape/features/reminders/domain/reminder_spec.dart';
import 'package:habitscape/features/reminders/domain/reminder_templates.dart';

/// Local habit builder: the shared factories do not carry the exact-time
/// field these tests exercise.
Habit makeHabit({
  int id = 1,
  String name = 'Бег',
  String timeOfDay = 'morning',
  String frequencyType = 'daily',
  String frequencyValue = '{}',
  DateTime? created,
  int? reminderMinutes,
  bool isArchived = false,
}) {
  return Habit(
    id: id,
    name: name,
    icon: 'check',
    frequencyType: frequencyType,
    frequencyValue: frequencyValue,
    timeOfDay: timeOfDay,
    isFocus: false,
    isArchived: isArchived,
    createdAt: (created ?? DateTime.utc(2026, 1, 1)).unixSeconds,
    reminderMinutes: reminderMinutes,
  );
}

List<ReminderSpec> habitSpecs(List<ReminderSpec> specs, int habitId) {
  final result =
      specs
          .where(
            (s) =>
                s.id >= ReminderIds.habitOccurrenceBase &&
                s.id < ReminderIds.snoozeBase &&
                ReminderIds.habitIdFromNotificationId(s.id) == habitId,
          )
          .toList()
        ..sort((a, b) => a.date!.compareTo(b.date!));
  return result;
}

void main() {
  group('reminderHourFor', () {
    test('maps configured times of day to representative hours', () {
      expect(reminderHourFor(TimeOfDay.morning), 8);
      expect(reminderHourFor(TimeOfDay.afternoon), 14);
      expect(reminderHourFor(TimeOfDay.evening), 20);
      expect(reminderHourFor(TimeOfDay.anytime), isNull);
    });
  });

  group('reminderClockFor', () {
    test('bucket hours apply when no exact time is set', () {
      expect(reminderClockFor(makeHabit(timeOfDay: 'morning')), (
        hour: 8,
        minute: 0,
      ));
      expect(reminderClockFor(makeHabit(timeOfDay: 'afternoon')), (
        hour: 14,
        minute: 0,
      ));
      expect(reminderClockFor(makeHabit(timeOfDay: 'evening')), (
        hour: 20,
        minute: 0,
      ));
      expect(reminderClockFor(makeHabit(timeOfDay: 'anytime')), isNull);
    });

    test('an exact time wins over the bucket, even for anytime', () {
      expect(
        reminderClockFor(makeHabit(timeOfDay: 'evening', reminderMinutes: 450)),
        (hour: 7, minute: 30),
      );
      expect(
        reminderClockFor(makeHabit(timeOfDay: 'anytime', reminderMinutes: 450)),
        (hour: 7, minute: 30),
      );
      expect(
        reminderMinutesFor(
          makeHabit(timeOfDay: 'anytime', reminderMinutes: 450),
        ),
        450,
      );
    });

    test('out-of-range exact times fall back to the bucket', () {
      expect(
        reminderClockFor(
          makeHabit(timeOfDay: 'evening', reminderMinutes: 1440),
        ),
        (hour: 20, minute: 0),
      );
      expect(
        reminderClockFor(makeHabit(timeOfDay: 'morning', reminderMinutes: -5)),
        (hour: 8, minute: 0),
      );
      expect(
        reminderClockFor(
          makeHabit(timeOfDay: 'anytime', reminderMinutes: 2000),
        ),
        isNull,
      );
    });
  });

  group('buildReminderSpecs', () {
    final today = DateTime(2026, 10, 29); // Thursday, month window open

    List<ReminderSpec> build({
      List<Habit> habits = const [],
      Set<int> handled = const {},
      Map<int, int> doneWeek = const {},
      bool week = false,
      bool month = false,
      bool note = false,
      DateTime? on,
      DateTime? lastSeen,
      ReminderTimes times = const ReminderTimes(),
    }) {
      return buildReminderSpecs(
        habits: habits,
        handledTodayHabitIds: handled,
        doneThisWeekByHabitId: doneWeek,
        weekSummaryAvailable: week,
        monthSummaryAvailable: month,
        hasNoteToday: note,
        now: on ?? today,
        lastSeenDate: lastSeen,
        times: times,
      );
    }

    test('habit reminders roll as one-shots at the configured time', () {
      final specs = build(
        on: DateTime(2026, 10, 29, 6),
        habits: [
          makeHabit(id: 1, name: 'Бег', timeOfDay: 'morning'),
          makeHabit(id: 2, name: 'Чтение', timeOfDay: 'evening'),
          makeHabit(id: 3, name: 'Без времени', timeOfDay: 'anytime'),
        ],
      );

      final run = habitSpecs(specs, 1);
      expect(run, hasLength(7));
      expect(run.first.title, 'Бег');
      expect(run.first.hour, 8);
      expect(run.first.minute, 0);
      expect(run.first.repeatsDaily, isFalse);
      expect(run.first.payload, '/habit/1');
      expect(run.first.date, DateTime.utc(2026, 10, 29));
      expect(run.first.id, ReminderIds.habitOccurrence(1, 0));
      expect(run.last.date, DateTime.utc(2026, 11, 4));

      final read = habitSpecs(specs, 2);
      expect(read, hasLength(7));
      expect(read.first.hour, 20);

      expect(habitSpecs(specs, 3), isEmpty);
    });

    test('a past fire time today rolls to tomorrow', () {
      final habit = makeHabit(id: 1, timeOfDay: 'morning');
      final days = nextHabitReminderDays(
        habit: habit,
        now: DateTime(2026, 10, 29, 9),
      );
      expect(days, hasLength(7));
      expect(days.first.toMidnight, DateTime.utc(2026, 10, 30));
      expect(days.last.toMidnight, DateTime.utc(2026, 11, 5));
    });

    test('handled today drops only today\'s occurrence', () {
      final habit = makeHabit(id: 1, timeOfDay: 'morning');
      final specs = build(
        on: DateTime(2026, 10, 29, 6),
        habits: [habit],
        handled: {1},
      );
      final run = habitSpecs(specs, 1);
      expect(run, hasLength(7));
      expect(run.first.date, DateTime.utc(2026, 10, 30));
    });

    test('exact per-habit times schedule through buildReminderSpecs', () {
      final habit = makeHabit(
        id: 1,
        timeOfDay: 'anytime',
        reminderMinutes: 450,
      );
      final specs = build(on: DateTime(2026, 10, 29, 6), habits: [habit]);
      final run = habitSpecs(specs, 1);
      expect(run.first.hour, 7);
      expect(run.first.minute, 30);
    });

    test('archived habits get no reminder', () {
      final archived = makeHabit(
        id: 4,
        name: 'Старое',
        timeOfDay: 'morning',
        isArchived: true,
      );
      expect(habitSpecs(build(habits: [archived]), 4), isEmpty);
    });

    test('weekdays habits only fire on their weekdays', () {
      final habit = makeHabit(
        id: 1,
        frequencyType: 'weekdays',
        frequencyValue: '{"days":[1,3,5]}',
      );
      final days = nextHabitReminderDays(
        habit: habit,
        now: DateTime(2026, 10, 29, 6), // Thursday
      );
      expect(days.map((d) => d.day), [30, 2, 4, 6, 9, 11, 13]);
    });

    test('everyXDays habits anchor to their creation day', () {
      final habit = makeHabit(
        id: 1,
        frequencyType: 'everyXDays',
        frequencyValue: '{"x":3}',
        created: DateTime.utc(2026, 10, 29),
      );
      final days = nextHabitReminderDays(
        habit: habit,
        now: DateTime(2026, 10, 29, 6),
      );
      expect(days.map((d) => d.toMidnight), [
        DateTime.utc(2026, 10, 29),
        DateTime.utc(2026, 11, 1),
        DateTime.utc(2026, 11, 4),
        DateTime.utc(2026, 11, 7),
        DateTime.utc(2026, 11, 10),
        DateTime.utc(2026, 11, 13),
        DateTime.utc(2026, 11, 16),
      ]);
    });

    test('cycle habits fire on their cycle days', () {
      final habit = makeHabit(
        id: 1,
        frequencyType: 'cycle',
        frequencyValue: '{"length":5,"days":[1,3]}',
        created: DateTime.utc(2026, 10, 29),
      );
      final days = nextHabitReminderDays(
        habit: habit,
        now: DateTime(2026, 10, 29, 6),
      );
      expect(days.map((d) => d.day), [29, 31, 3, 5, 8, 10, 13]);
      expect(days.map((d) => d.month), [10, 10, 11, 11, 11, 11, 11]);
    });

    test('no occurrences before the creation day', () {
      final habit = makeHabit(id: 1, created: DateTime.utc(2026, 10, 30));
      final days = nextHabitReminderDays(
        habit: habit,
        now: DateTime(2026, 10, 29, 6),
      );
      expect(days.first.toMidnight, DateTime.utc(2026, 10, 30));
    });

    test('xPerWeek quota already met defers to next week', () {
      final habit = makeHabit(
        id: 1,
        frequencyType: 'xPerWeek',
        frequencyValue: '{"x":2}',
      );
      final days = nextHabitReminderDays(
        habit: habit,
        now: DateTime(2026, 10, 29, 6), // Thursday
        doneThisWeekByHabitId: {1: 2},
      );
      expect(days.map((d) => d.toMidnight), [
        DateTime.utc(2026, 11, 2),
        DateTime.utc(2026, 11, 3),
        DateTime.utc(2026, 11, 9),
        DateTime.utc(2026, 11, 10),
        DateTime.utc(2026, 11, 16),
        DateTime.utc(2026, 11, 17),
        DateTime.utc(2026, 11, 23),
      ]);
    });

    test('xPerWeek remaining quota caps the current week only', () {
      final habit = makeHabit(
        id: 1,
        frequencyType: 'xPerWeek',
        frequencyValue: '{"x":2}',
      );
      final days = nextHabitReminderDays(
        habit: habit,
        now: DateTime(2026, 10, 29, 6),
        doneThisWeekByHabitId: {1: 1},
      );
      expect(days.map((d) => d.toMidnight), [
        DateTime.utc(2026, 10, 29),
        DateTime.utc(2026, 11, 2),
        DateTime.utc(2026, 11, 3),
        DateTime.utc(2026, 11, 9),
        DateTime.utc(2026, 11, 10),
        DateTime.utc(2026, 11, 16),
        DateTime.utc(2026, 11, 17),
      ]);
    });

    test('evening nudge appears while due habits are unhandled and '
        'disappears when all are handled', () {
      final habit = makeHabit(id: 1, name: 'Бег', timeOfDay: 'morning');

      final withPending = build(habits: [habit]);
      final nudge = withPending.singleWhere(
        (s) => s.id == ReminderIds.eveningNudge,
      );
      expect(nudge.hour, 20);
      expect(nudge.repeatsDaily, isFalse);

      final allHandled = build(habits: [habit], handled: {1});
      expect(
        allHandled.where((s) => s.id == ReminderIds.eveningNudge),
        isEmpty,
      );
    });

    test('evening nudge ignores habits not due today or quota-met', () {
      final mondayOnly = makeHabit(
        id: 1,
        frequencyType: 'weekdays',
        frequencyValue: '{"days":[1]}',
      );
      // Thursday: not due.
      expect(
        build(habits: [mondayOnly])
            .where((s) => s.id == ReminderIds.eveningNudge),
        isEmpty,
      );

      final flexible = makeHabit(
        id: 2,
        frequencyType: 'xPerWeek',
        frequencyValue: '{"x":2}',
      );
      expect(
        build(
          habits: [flexible],
          doneWeek: {2: 2},
        ).where((s) => s.id == ReminderIds.eveningNudge),
        isEmpty,
      );
    });

    test('custom global times and quiet hours shape the specs', () {
      final habit = makeHabit(id: 1, timeOfDay: 'morning');
      final specs = build(
        habits: [habit],
        times: const ReminderTimes(
          nudgeMinutes: 19 * 60,
          momentMinutes: 22 * 60,
          quietStartMinutes: 19 * 60,
          quietEndMinutes: 21 * 60,
        ),
      );
      // Nudge at 19:00 sits at the quiet start -> deferred to 21:00.
      final nudge = specs.singleWhere((s) => s.id == ReminderIds.eveningNudge);
      expect(nudge.hour, 21);
      final moment = specs.singleWhere((s) => s.id == ReminderIds.moment);
      expect(moment.hour, 22);
    });

    test(
      'week summary fires across the shared Sunday/Monday closing window',
      () {
        final sunday = DateTime(2026, 11, 1); // Sunday
        final monday = DateTime(2026, 11, 2);
        final tuesday = DateTime(2026, 11, 3);

        for (final day in <DateTime>[sunday, monday]) {
          final specs = build(week: true, on: day);
          final week = specs.singleWhere(
            (s) => s.id == ReminderIds.weekSummary,
          );
          expect(week.hour, 19);
          expect(week.date, day.toMidnight);
        }

        expect(
          build(
            week: true,
            on: tuesday,
          ).where((s) => s.id == ReminderIds.weekSummary),
          isEmpty,
        );
        expect(
          build(
            week: false,
            on: sunday,
          ).where((s) => s.id == ReminderIds.weekSummary),
          isEmpty,
        );
      },
    );

    test('month summary covers every remaining day of the closing window', () {
      // 31-day month, window opens on the 29th.
      bool isMonth(ReminderSpec s) =>
          s.id >= ReminderIds.monthSummaryStart && s.id < ReminderIds.moment;
      final lastThree = build(month: true, on: DateTime(2026, 10, 29));
      final month = lastThree.where(isMonth).toList();
      expect(month, hasLength(3));
      expect(month.map((s) => s.date!.day), [29, 30, 31]);
      expect(month.every((s) => s.hour == 19), isTrue);

      final lastDay = build(month: true, on: DateTime(2026, 10, 31));
      expect(lastDay.where(isMonth), hasLength(1));

      expect(
        build(month: true, on: DateTime(2026, 10, 25)).where(isMonth),
        isEmpty,
      );
    });

    test('moment invite fires in the evening only when nothing is written', () {
      final written = build(note: true);
      expect(written.where((s) => s.id == ReminderIds.moment), isEmpty);

      final missing = build(note: false);
      final moment = missing.singleWhere((s) => s.id == ReminderIds.moment);
      expect(moment.hour, 21);
      expect(moment.date, today.toMidnight);
    });

    test('return nudge fires only after the absence threshold', () {
      final fiveDaysAgo = today.toMidnight.subtract(const Duration(days: 5));
      final yesterday = today.toMidnight.subtract(const Duration(days: 1));

      // Already past the threshold: the reminder would fire in the past.
      final overdue = build(lastSeen: fiveDaysAgo);
      expect(overdue.where((s) => s.id == ReminderIds.returning), isEmpty);

      // Last visit yesterday → fire in 2 days (3-day threshold).
      final absent = build(lastSeen: yesterday);
      final returning = absent.singleWhere(
        (s) => s.id == ReminderIds.returning,
      );
      expect(returning.hour, 19);
      expect(returning.date, yesterday.add(const Duration(days: 3)));
      expect(returning.kind, ReminderKind.returning);

      // No last-seen record (fresh install) → nothing.
      expect(build().where((s) => s.id == ReminderIds.returning), isEmpty);
    });

    test('scope filtering keeps only the chosen kinds', () {
      final habit = makeHabit(id: 1, name: 'Бег', timeOfDay: 'morning');

      final momentOnly = buildReminderSpecs(
        habits: [habit],
        weekSummaryAvailable: false,
        monthSummaryAvailable: false,
        hasNoteToday: false,
        now: today,
        enabledKinds: const {ReminderKind.moment},
      );
      expect(momentOnly.map((s) => s.id), [ReminderIds.moment]);

      final all = build(habits: [habit]);
      expect(
        all.map((s) => s.id),
        containsAll([
          ReminderIds.habitOccurrence(1, 0),
          ReminderIds.eveningNudge,
          ReminderIds.moment,
        ]),
      );
    });
  });

  group('snoozeSpecFor', () {
    test('snoozes 15 minutes later today', () {
      final spec = snoozeSpecFor(
        habitId: 3,
        habitName: 'Бег',
        now: DateTime(2026, 10, 29, 10),
      );
      expect(spec.id, ReminderIds.snooze(3, DateTime(2026, 10, 29)));
      expect(spec.title, 'Бег');
      expect(spec.hour, 10);
      expect(spec.minute, 15);
      expect(spec.date, DateTime.utc(2026, 10, 29));
      expect(spec.kind, ReminderKind.habit);
      expect(spec.payload, '/habit/3');
    });

    test('crosses midnight into the next day', () {
      final spec = snoozeSpecFor(
        habitId: 3,
        habitName: 'Бег',
        now: DateTime(2026, 10, 29, 23, 50),
      );
      expect(spec.hour, 0);
      expect(spec.minute, 5);
      expect(spec.date, DateTime.utc(2026, 10, 30));
    });

    test('quiet hours defer the snooze to the window end', () {
      final spec = snoozeSpecFor(
        habitId: 3,
        habitName: 'Бег',
        now: DateTime(2026, 10, 29, 10),
        times: const ReminderTimes(
          quietStartMinutes: 10 * 60,
          quietEndMinutes: 11 * 60,
        ),
      );
      expect(spec.hour, 11);
      expect(spec.minute, 0);
      expect(spec.date, DateTime.utc(2026, 10, 29));
    });
  });
}
