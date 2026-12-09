import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/features/reminders/domain/reminder_spec.dart';
import 'package:habitscape/features/reminders/domain/reminder_templates.dart';

void main() {
  group('ReminderTimes', () {
    test('defaults match the historical fire times', () {
      const times = ReminderTimes();
      expect(times.nudgeMinutes, 20 * 60);
      expect(times.weekSummaryMinutes, 19 * 60);
      expect(times.monthSummaryMinutes, 19 * 60);
      expect(times.returningMinutes, 19 * 60);
      expect(times.momentMinutes, 21 * 60);
      expect(times.hasQuietHours, isFalse);
    });

    test('minutesFor maps global kinds and returns null for habits', () {
      const times = ReminderTimes(nudgeMinutes: 18 * 60);
      expect(times.minutesFor(ReminderKind.nudge), 18 * 60);
      expect(times.minutesFor(ReminderKind.weekSummary), 19 * 60);
      expect(times.minutesFor(ReminderKind.habit), isNull);
      expect(
        times.withMinutesFor(ReminderKind.moment, 22 * 60).momentMinutes,
        22 * 60,
      );
      expect(times.withMinutesFor(ReminderKind.habit, 1), times);
    });

    test('copyWith sentinel clears and preserves quiet bounds', () {
      const times = ReminderTimes(
        quietStartMinutes: 22 * 60,
        quietEndMinutes: 8 * 60,
      );
      expect(times.hasQuietHours, isTrue);
      expect(times.copyWith().quietStartMinutes, 22 * 60);

      final cleared = times.copyWith(quietStartMinutes: null);
      expect(cleared.quietStartMinutes, isNull);
      expect(cleared.quietEndMinutes, 8 * 60);
      expect(cleared.hasQuietHours, isFalse);
    });

    test('equality covers every field', () {
      const a = ReminderTimes(quietStartMinutes: 60);
      const b = ReminderTimes(quietStartMinutes: 60);
      const c = ReminderTimes(quietStartMinutes: 61);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });

  group('globalFireAt', () {
    const quiet = ReminderTimes(
      quietStartMinutes: 22 * 60,
      quietEndMinutes: 8 * 60,
    );

    test('no quiet hours leaves the candidate untouched', () {
      final candidate = DateTime.utc(2026, 10, 29, 23);
      expect(globalFireAt(candidate, const ReminderTimes()), candidate);
    });

    test('a candidate before the window is untouched', () {
      final candidate = DateTime.utc(2026, 10, 29, 12, 30);
      expect(globalFireAt(candidate, quiet), candidate);
    });

    test('wrapping window: late evening defers to next morning', () {
      final candidate = DateTime.utc(2026, 10, 29, 23, 15);
      expect(globalFireAt(candidate, quiet), DateTime.utc(2026, 10, 30, 8));
    });

    test('wrapping window: early morning defers to same morning', () {
      final candidate = DateTime.utc(2026, 10, 29, 3, 45);
      expect(globalFireAt(candidate, quiet), DateTime.utc(2026, 10, 29, 8));
    });

    test('boundaries: start is quiet, end is not', () {
      expect(
        globalFireAt(DateTime.utc(2026, 10, 29, 22), quiet),
        DateTime.utc(2026, 10, 30, 8),
      );
      final atEnd = DateTime.utc(2026, 10, 29, 8);
      expect(globalFireAt(atEnd, quiet), atEnd);
    });

    test('non-wrapping window defers within the same day', () {
      const daytime = ReminderTimes(
        quietStartMinutes: 12 * 60,
        quietEndMinutes: 14 * 60,
      );
      expect(
        globalFireAt(DateTime.utc(2026, 10, 29, 13), daytime),
        DateTime.utc(2026, 10, 29, 14),
      );
    });

    test('local candidates stay local after deferral', () {
      final result = globalFireAt(DateTime(2026, 10, 29, 23), quiet);
      expect(result.isUtc, isFalse);
      expect(
        (result.year, result.month, result.day, result.hour),
        (2026, 10, 30, 8),
      );
    });

    test('a single quiet bound is not a window', () {
      const half = ReminderTimes(quietStartMinutes: 22 * 60);
      final candidate = DateTime.utc(2026, 10, 29, 23);
      expect(globalFireAt(candidate, half), candidate);
    });
  });

  group('ReminderIds', () {
    test('occurrence and snooze schemes do not collide', () {
      expect(ReminderIds.habitOccurrenceBase, 100000);
      expect(ReminderIds.habitOccurrence(1, 0), 100008);
      expect(ReminderIds.habitOccurrence(1, 6), 100014);
      final snooze = ReminderIds.snooze(1, DateTime.utc(2026, 10, 29));
      expect(snooze, greaterThanOrEqualTo(ReminderIds.snoozeBase));
      expect(ReminderIds.habitIdFromNotificationId(snooze), 1);
      expect(
        ReminderIds.habitIdFromNotificationId(
          ReminderIds.habitOccurrence(7, 3),
        ),
        7,
      );
      expect(ReminderIds.habitIdFromNotificationId(5000), isNull);
    });

    test('habitIdFromPayload parses habit paths only', () {
      expect(habitIdFromPayload('/habit/42'), 42);
      expect(habitIdFromPayload('/'), isNull);
      expect(habitIdFromPayload(null), isNull);
      expect(habitIdFromPayload('/habit/abc'), isNull);
    });
  });
}
