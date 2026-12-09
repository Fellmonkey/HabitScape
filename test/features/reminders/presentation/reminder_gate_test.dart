import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/database/app_database.dart' show AppDatabase;
import 'package:habitscape/core/database/database_provider.dart';
import 'package:habitscape/core/notifications/reminder_scheduler.dart'
    show ReminderScheduler;
import 'package:habitscape/core/notifications/reminder_settings.dart';
import 'package:habitscape/core/router/app_router.dart';
import 'package:habitscape/core/settings/exposure.dart';
import 'package:habitscape/core/settings/shared_prefs.dart';
import 'package:habitscape/core/settings/today.dart' show Clock, clockProvider;
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/domain/models/entities.dart';
import 'package:habitscape/features/habits/domain/month_summary.dart';
import 'package:habitscape/features/habits/providers/day_note_providers.dart';
import 'package:habitscape/features/habits/providers/habit_streams.dart';
import 'package:habitscape/features/habits/providers/month_summary_providers.dart';
import 'package:habitscape/features/reminders/domain/reminder_spec.dart';
import 'package:habitscape/features/reminders/presentation/widgets/reminder_gate.dart';
import 'package:habitscape/features/reminders/providers/reminder_scheduler_provider.dart';
import 'package:habitscape/features/week/domain/week_summary.dart';
import 'package:habitscape/features/week/providers/week_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/framework.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../fixtures/test_db.dart';
import '../../../fixtures/test_factories.dart';

/// Pins the reminder clock to 06:00 today so the morning habit's first
/// occurrence is today regardless of when the test runs.
class _FixedMorningClock implements Clock {
  const _FixedMorningClock();

  @override
  DateTime now() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, 6);
  }
}

class FakeReminderScheduler implements ReminderScheduler {
  final Map<int, ReminderSpec> specsById = {};
  final cancelled = <int>[];
  int cancelAllCalls = 0;
  bool granted = true;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => granted;

  @override
  Future<bool> permissionGranted() async => granted;

  @override
  Future<void> scheduleOneShot(ReminderSpec spec) async {
    specsById[spec.id] = spec;
  }

  @override
  Future<void> cancel(int id) async {
    specsById.remove(id);
    cancelled.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    specsById.clear();
  }

  @override
  Future<List<int>> pendingNotificationIds() async => const [];

  @override
  void setNotificationResponseHandler(
    void Function(ReminderResponse response) handler,
  ) {}

  @override
  Future<ReminderResponse?> takeLaunchResponse() async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SharedPreferences prefs;
  late FakeReminderScheduler scheduler;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'notifications_enabled': true});
    prefs = await SharedPreferences.getInstance();
    db = createTestDatabase();
    scheduler = FakeReminderScheduler();
  });

  tearDown(() async => db.close());

  List<Override> overridesFor({
    required Stream<List<HabitLog>> logs,
    Stream<DayNote?>? notes,
  }) {
    return [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWith((_) async => prefs),
      reminderSchedulerProvider.overrideWithValue(scheduler),
      clockProvider.overrideWithValue(const _FixedMorningClock()),
      activeHabitsProvider.overrideWith(
        (ref) =>
            Stream.value([makeHabit(id: 1, name: 'Бег', timeOfDay: 'morning')]),
      ),
      currentWeekLogsProvider.overrideWith((ref) => logs),
      todayDayNoteProvider.overrideWith(
        (ref) => notes ?? Stream<DayNote?>.value(null),
      ),
      weekSummaryProvider.overrideWith(
        (ref) => Future.value(
          WeekSummaryView(
            weekStart: DateTime.now(),
            summary: WeekSummary(
              greenDays: 4,
              totalDays: 6,
              bestDay: DateTime.now(),
              completionPct: 62,
              weakest: null,
            ),
            isWindowOpen: false,
            isAnswered: false,
          ),
        ),
      ),
      monthSummaryProvider.overrideWith(
        (ref) => Future.value(
          MonthSummaryView(monthStart: DateTime.now().toMidnight),
        ),
      ),
    ];
  }

  Future<void> pumpGate(
    WidgetTester tester, {
    required Stream<List<HabitLog>> logs,
    Stream<DayNote?>? notes,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: overridesFor(logs: logs, notes: notes),
        child: const ReminderGate(waitForOnboarding: false, child: SizedBox()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('enabled reminders schedule the expected template set', (
    tester,
  ) async {
    await pumpGate(tester, logs: Stream.value(const []));

    // First rolling habit occurrence + evening nudge + moment invite.
    final occurrence = ReminderIds.habitOccurrence(1, 0);
    expect(scheduler.specsById.keys, containsAll([occurrence, 5000, 7000]));
    expect(scheduler.specsById[occurrence]!.repeatsDaily, isFalse);
    expect(scheduler.specsById[occurrence]!.hour, 8);
    expect(scheduler.specsById[5000]!.hour, 20);
    expect(scheduler.specsById[7000]!.hour, 21);
  });

  testWidgets(
    'completing a habit drops only today\'s occurrence and the nudge',
    (tester) async {
      final logsCtrl = StreamController<List<HabitLog>>();
      await pumpGate(tester, logs: logsCtrl.stream);
      final occurrence = ReminderIds.habitOccurrence(1, 0);
      expect(scheduler.specsById, contains(occurrence));
      expect(scheduler.specsById[occurrence]!.date, DateTime.now().toMidnight);

      logsCtrl.add([
        makeLog(
          habitId: 1,
          status: LogStatus.done,
          date: DateTime.now().toMidnight.unixSeconds,
        ),
      ]);
      await tester.pumpAndSettle();

      // The first occurrence rolls to tomorrow (handled today drops only
      // today's), while the evening nudge is cancelled outright.
      expect(
        scheduler.specsById[occurrence]!.date,
        DateTime.now().toMidnight.add(const Duration(days: 1)),
      );
      expect(scheduler.specsById.containsKey(5000), isFalse);
      expect(scheduler.cancelled, contains(5000));
      expect(scheduler.specsById.containsKey(7000), isTrue);

      await logsCtrl.close();
    },
  );

  testWidgets("writing today's moment cancels the moment invite", (
    tester,
  ) async {
    final notesCtrl = StreamController<DayNote?>();
    await pumpGate(
      tester,
      logs: Stream.value(const []),
      notes: notesCtrl.stream,
    );
    expect(scheduler.specsById.containsKey(7000), isTrue);

    notesCtrl.add(
      DayNote(
        id: 1,
        date: DateTime.now().toMidnight.unixSeconds,
        moment: 'Гулял у залива',
        mood: null,
      ),
    );
    await tester.pumpAndSettle();

    expect(scheduler.specsById.containsKey(7000), isFalse);
    expect(scheduler.cancelled, contains(7000));

    await notesCtrl.close();
  });

  testWidgets('disabled reminders clear everything and schedule nothing', (
    tester,
  ) async {
    await prefs.setBool(notificationEnabledKey, false);
    await pumpGate(tester, logs: Stream.value(const []));

    expect(scheduler.cancelAllCalls, greaterThanOrEqualTo(1));
    expect(scheduler.specsById, isEmpty);
  });

  testWidgets('first launch asks for the scope and applies the choice', (
    tester,
  ) async {
    // Fresh install: nothing enabled, nothing prompted yet.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overridesFor(logs: Stream.value(const [])),
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          home: const ReminderGate(waitForOnboarding: false, child: SizedBox()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The explainer is shown and offers the scopes.
    expect(find.text('Напоминания'), findsOneWidget);
    expect(find.textContaining('не уходят в интернет'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Включить все'));
    await tester.pumpAndSettle();

    expect(prefs.getBool(notificationPromptedKey), isTrue);
    expect(prefs.getBool(notificationEnabledKey), isTrue);
    expect(
      prefs.getStringList(notificationKindsKey),
      containsAll(['habit', 'nudge', 'weekSummary', 'monthSummary', 'moment']),
    );
    // All kinds are scheduled.
    expect(
      scheduler.specsById.keys,
      containsAll([ReminderIds.habitOccurrence(1, 0), 5000, 7000]),
    );
  });

  testWidgets('first launch "only summaries" keeps habit reminders off', (
    tester,
  ) async {
    // Fresh install.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overridesFor(logs: Stream.value(const [])),
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          home: const ReminderGate(waitForOnboarding: false, child: SizedBox()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Только итоги и момент'));
    await tester.pumpAndSettle();

    expect(prefs.getBool(notificationPromptedKey), isTrue);
    expect(prefs.getBool(notificationEnabledKey), isTrue);
    expect(
      prefs.getStringList(notificationKindsKey),
      containsAll(['weekSummary', 'monthSummary', 'moment']),
    );
    expect(prefs.getStringList(notificationKindsKey), isNot(contains('habit')));
    expect(
      scheduler.specsById.containsKey(ReminderIds.habitOccurrence(1, 0)),
      isFalse,
    );
    expect(scheduler.specsById.containsKey(7000), isTrue);
  });

  testWidgets('an absence of several days schedules the return nudge', (
    tester,
  ) async {
    // Last visit 2 days ago → the return reminder fires tomorrow (3-day
    // threshold), not retroactively.
    await prefs.setInt(
      Exposure.lastSeenKey,
      DateTime.now().subtract(const Duration(days: 2)).toMidnight.unixSeconds,
    );
    await pumpGate(tester, logs: Stream.value(const []));

    expect(scheduler.specsById.containsKey(ReminderIds.returning), isTrue);
    expect(scheduler.specsById[ReminderIds.returning]!.hour, 19);
    expect(
      scheduler.specsById[ReminderIds.returning]!.date,
      DateTime.now().toMidnight.add(const Duration(days: 1)),
    );
  });
}
