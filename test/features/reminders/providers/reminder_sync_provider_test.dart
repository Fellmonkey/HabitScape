import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/notifications/reminder_scheduler.dart'
    show ReminderScheduler;
import 'package:habitscape/core/settings/today.dart' show Clock, clockProvider;
import 'package:habitscape/domain/enums.dart' show LogStatus;
import 'package:habitscape/domain/models/entities.dart' show Habit;
import 'package:habitscape/features/habits/providers/habit_actions.dart';
import 'package:habitscape/features/habits/providers/habit_streams.dart'
    show activeHabitsProvider;
import 'package:habitscape/features/reminders/domain/reminder_spec.dart';
import 'package:habitscape/features/reminders/providers/reminder_scheduler_provider.dart';
import 'package:habitscape/features/reminders/providers/reminder_sync_provider.dart';

class FakeScheduler implements ReminderScheduler {
  bool granted = true;
  bool failNextSchedule = false;
  Completer<void>? scheduleGate;
  final scheduled = <int, String>{};
  final oneShots = <ReminderSpec>[];
  final cancelled = <int>[];
  int cancelAllCalls = 0;
  List<int> pending = const [];
  int pendingCalls = 0;
  ReminderResponse? launchResponse;
  int takeLaunchCalls = 0;
  void Function(ReminderResponse response)? handler;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => granted;

  @override
  Future<bool> permissionGranted() async => granted;

  @override
  Future<void> scheduleOneShot(ReminderSpec spec) async {
    await scheduleGate?.future;
    if (failNextSchedule) {
      failNextSchedule = false;
      throw StateError('schedule failed');
    }
    scheduled[spec.id] = spec.signature;
    oneShots.add(spec);
  }

  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
    cancelled.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    scheduled.clear();
  }

  @override
  Future<List<int>> pendingNotificationIds() async {
    pendingCalls++;
    return pending;
  }

  @override
  void setNotificationResponseHandler(
    void Function(ReminderResponse response) handler,
  ) {
    this.handler = handler;
  }

  @override
  Future<ReminderResponse?> takeLaunchResponse() async {
    takeLaunchCalls++;
    return launchResponse;
  }
}

class FakeHabitActions extends HabitActions {
  final logged = <(List<int>, LogStatus)>[];

  @override
  Future<void> logToday(List<int> habitIds, {required LogStatus status}) async {
    logged.add((List<int>.from(habitIds), status));
  }
}

class FixedClock implements Clock {
  const FixedClock(this.value);

  final DateTime value;

  @override
  DateTime now() => value;
}

ReminderSpec spec(int id) => ReminderSpec(
  id: id,
  title: 't',
  body: 'b',
  hour: 9,
  minute: 0,
  kind: ReminderKind.habit,
  date: DateTime.utc(2026, 10, 29),
);

Future<void> flush() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeScheduler scheduler;
  late ProviderContainer container;
  late ReminderSync sync;

  setUp(() {
    scheduler = FakeScheduler();
    container = ProviderContainer(
      overrides: [reminderSchedulerProvider.overrideWithValue(scheduler)],
    );
    sync = container.read(reminderSyncProvider.notifier);
  });

  tearDown(() => container.dispose());

  test('signature covers specs, enabled flag and permission', () async {
    await sync.sync([spec(1)], true);
    expect(scheduler.scheduled, {1: spec(1).signature});

    await sync.sync([spec(1)], true);
    expect(scheduler.cancelAllCalls, 0, reason: 'unchanged inputs are a no-op');

    scheduler.granted = false;
    await sync.sync([spec(1)], true);
    expect(scheduler.cancelAllCalls, 1, reason: 'permission change reconciles');

    scheduler.granted = true;
    await sync.sync([spec(1)], false);
    expect(scheduler.cancelAllCalls, 2, reason: 'disabled reconciles');
  });

  test('failed apply keeps the signature so the next call retries', () async {
    // The provider reports this deliberate failure through debugPrint;
    // silence it so the expected error does not pollute the test output.
    final originalDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {};

    try {
      scheduler.failNextSchedule = true;
      await sync.sync([spec(1)], true);
      expect(container.read(reminderSyncProvider).error, isA<StateError>());
      expect(container.read(reminderSyncProvider).signature, isNull);

      await sync.sync([spec(1)], true);
      expect(container.read(reminderSyncProvider).error, isNull);
      expect(container.read(reminderSyncProvider).signature, isNotNull);
      expect(scheduler.scheduled, {1: spec(1).signature});
    } finally {
      debugPrint = originalDebugPrint;
    }
  });

  test('rapid sync calls are serialized', () async {
    final gate = Completer<void>();
    scheduler.scheduleGate = gate;

    final first = sync.sync([spec(1)], true);
    final second = sync.sync([spec(2)], true);
    var secondDone = false;
    unawaited(second.then((_) => secondDone = true));
    await Future<void>.delayed(Duration.zero);

    expect(secondDone, isFalse, reason: 'second call waits for the first');

    gate.complete();
    await Future.wait([first, second]);
    expect(scheduler.scheduled, {2: spec(2).signature});
  });

  test('first apply seeds OS orphans once and keeps snoozes', () async {
    final snoozeId = ReminderIds.snooze(5, DateTime.utc(2026, 10, 29));
    scheduler.pending = [4242, snoozeId];

    await sync.sync([spec(1)], true);

    expect(scheduler.cancelled, contains(4242));
    expect(scheduler.cancelled, isNot(contains(snoozeId)));
    expect(scheduler.pendingCalls, 1);
    expect(scheduler.scheduled, {1: spec(1).signature});

    await sync.sync([spec(2)], true);
    expect(scheduler.pendingCalls, 1, reason: 'seeding happens once');
  });

  group('handleResponse', () {
    late FakeHabitActions actions;
    late ProviderContainer responseContainer;
    late ReminderSync responseSync;

    setUp(() async {
      actions = FakeHabitActions();
      responseContainer = ProviderContainer(
        overrides: [
          reminderSchedulerProvider.overrideWithValue(scheduler),
          habitActionsProvider.overrideWith(() => actions),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 10, 29, 10)),
          ),
          activeHabitsProvider.overrideWith(
            (ref) => Stream.value([
              Habit(
                id: 1,
                name: 'Бег',
                icon: 'check',
                frequencyType: 'daily',
                frequencyValue: '{}',
                timeOfDay: 'morning',
                isFocus: false,
                isArchived: false,
                createdAt:
                    DateTime.utc(2026, 1, 1).millisecondsSinceEpoch ~/ 1000,
              ),
            ]),
          ),
        ],
      );
      addTearDown(responseContainer.dispose);
      responseSync = responseContainer.read(reminderSyncProvider.notifier);
      // Warm the habits stream so the snooze title lookup sees the habit.
      // A bare read of `.future` lets the provider dispose itself mid-load
      // (auto-dispose), so keep it alive with a listener first.
      final habitsSub = responseContainer.listen(
        activeHabitsProvider,
        (_, _) {},
      );
      addTearDown(habitsSub.close);
      await responseContainer.read(activeHabitsProvider.future);
    });

    test('done logs the habit today without scheduling anything', () async {
      await responseSync.handleResponse(
        const ReminderResponse(
          payload: '/habit/1',
          action: ReminderAction.done,
          notificationId: 100008,
        ),
      );
      // Record equality compares the inner list by identity, so assert the
      // components instead of the whole tuple.
      expect(actions.logged, hasLength(1));
      expect(actions.logged.single.$1, [1]);
      expect(actions.logged.single.$2, LogStatus.done);
      expect(scheduler.oneShots, isEmpty);
    });

    test('snooze schedules a +15min one-shot for the habit', () async {
      await responseSync.handleResponse(
        const ReminderResponse(
          payload: '/habit/1',
          action: ReminderAction.snooze,
        ),
      );
      expect(actions.logged, isEmpty);
      expect(scheduler.oneShots, hasLength(1));
      final snooze = scheduler.oneShots.single;
      expect(snooze.kind, ReminderKind.habit);
      expect(snooze.title, 'Бег');
      expect((snooze.hour, snooze.minute), (10, 15));
      expect(snooze.payload, '/habit/1');
    });

    test('a plain tap does not log or snooze', () async {
      await responseSync.handleResponse(const ReminderResponse(payload: '/'));
      expect(actions.logged, isEmpty);
      expect(scheduler.oneShots, isEmpty);
    });

    test('initialize registers the handler and replays launch once', () async {
      scheduler.launchResponse = const ReminderResponse(
        payload: '/habit/1',
        action: ReminderAction.snooze,
      );

      responseSync.initialize();
      await flush();

      expect(scheduler.handler, isNotNull);
      expect(scheduler.takeLaunchCalls, 1);
      expect(scheduler.oneShots, hasLength(1));

      // The registered handler routes later responses the same way.
      scheduler.handler!(
        const ReminderResponse(
          payload: '/habit/1',
          action: ReminderAction.done,
        ),
      );
      await flush();
      // Record equality compares the inner list by identity, so assert the
      // components instead of the whole tuple.
      expect(actions.logged, hasLength(1));
      expect(actions.logged.single.$1, [1]);
      expect(actions.logged.single.$2, LogStatus.done);

      // A second initialize does not replay the launch response again.
      responseSync.initialize();
      await flush();
      expect(scheduler.takeLaunchCalls, 1);
      expect(scheduler.oneShots, hasLength(1));
    });
  });
}
