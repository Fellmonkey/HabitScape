import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/reminder_scheduler.dart'
    show ReminderScheduler;
import '../../../core/router/app_router.dart';
import '../../../core/settings/today.dart';
import '../../../domain/enums.dart' show LogStatus;
import '../../habits/providers/habit_actions.dart';
import '../../habits/providers/habit_streams.dart';
import '../domain/reconcile_reminders.dart';
import '../domain/reminder_spec.dart';
import '../domain/reminder_templates.dart';
import 'reminder_scheduler_provider.dart';

/// Immutable snapshot of the live OS schedule. Exposed through Riverpod so
/// state is observable and testable instead of hidden in private fields.
class ReminderSyncState {
  const ReminderSyncState({
    this.signature,
    this.scheduled = const {},
    this.error,
  });

  /// Inputs that produced [scheduled]: specs, enabled flag and OS permission.
  final String? signature;
  final Map<int, String> scheduled;

  /// Last failed reconcile. Kept observable so a failure is never silent.
  final Object? error;

  ReminderSyncState copyWith({
    String? signature,
    Map<int, String>? scheduled,
    Object? error,
  }) {
    return ReminderSyncState(
      signature: signature ?? this.signature,
      scheduled: scheduled ?? this.scheduled,
      error: error,
    );
  }
}

/// Owns the live OS schedule: one signature guards no-op reconciles and the
/// scheduled-id map lets cancellations target only obsolete reminders. The
/// widget only computes the expected spec set and calls [sync].
final reminderSyncProvider = NotifierProvider<ReminderSync, ReminderSyncState>(
  ReminderSync.new,
);

class ReminderSync extends Notifier<ReminderSyncState> {
  /// Serializes reconciles so two rapid calls cannot interleave writes.
  Future<void> _tail = Future.value();

  /// Orphan cleanup seeds the OS-pending ids into the scheduled map on the
  /// first apply of a session only — later applies trust the in-memory map
  /// (which deliberately does not track snooze reminders).
  bool _orphansSeeded = false;

  /// The launch response (app opened from a notification while killed) is
  /// replayed exactly once per session.
  bool _launchReplayed = false;

  @override
  ReminderSyncState build() => const ReminderSyncState();

  void initialize() {
    final scheduler = ref.read(reminderSchedulerProvider);
    unawaited(_initialize(scheduler));
  }

  Future<void> _initialize(ReminderScheduler scheduler) async {
    try {
      await scheduler.initialize();
      scheduler.setNotificationResponseHandler(
        (response) => unawaited(handleResponse(response)),
      );
      if (_launchReplayed) return;
      _launchReplayed = true;
      final launch = await scheduler.takeLaunchResponse();
      if (launch != null) await handleResponse(launch);
    } catch (error, stack) {
      debugPrint('Reminder scheduler init failed: $error\n$stack');
    }
  }

  void handleTap(String? payload) {
    if (payload == null || payload == '/') return;
    ref.read(appRouterProvider).push(payload);
  }

  /// Handles a notification interaction: inline Done logs the habit today
  /// (no navigation), inline Later schedules a +15min snooze, and a plain
  /// tap navigates via [handleTap].
  Future<void> handleResponse(ReminderResponse response) async {
    final habitId =
        habitIdFromPayload(response.payload) ??
        ReminderIds.habitIdFromNotificationId(response.notificationId);
    switch (response.action) {
      case ReminderAction.done:
        if (habitId == null) return;
        await ref.read(habitActionsProvider.notifier).logToday([
          habitId,
        ], status: LogStatus.done);
        return;
      case ReminderAction.snooze:
        if (habitId == null) return;
        final scheduler = ref.read(reminderSchedulerProvider);
        await scheduler.scheduleOneShot(
          snoozeSpecFor(
            habitId: habitId,
            habitName: _habitNameFor(habitId),
            now: ref.read(clockProvider).now(),
          ),
        );
        return;
      case null:
        handleTap(response.payload);
        return;
    }
  }

  String _habitNameFor(int habitId) {
    try {
      final habits = ref.read(activeHabitsProvider).value;
      if (habits != null) {
        for (final habit in habits) {
          if (habit.id == habitId) return habit.name;
        }
      }
    } catch (_) {
      // No habit list available (e.g. bare provider test) — fall through
      // to the generic title.
    }
    return 'Привычка';
  }

  /// Reconciles the OS schedule to [specs]. The signature covers every input
  /// that can change the plan, and is only committed after a successful apply
  /// so a failed attempt is retried on the next call.
  Future<void> sync(List<ReminderSpec> specs, bool enabled) {
    final pending = _tail.then((_) => _reconcile(specs, enabled));
    _tail = pending;
    return pending;
  }

  Future<void> _reconcile(List<ReminderSpec> specs, bool enabled) async {
    final scheduler = ref.read(reminderSchedulerProvider);
    try {
      final granted = await scheduler.permissionGranted();
      final sig =
          'enabled=$enabled;granted=$granted\n'
          '${specs.map((s) => s.signature).join('\n')}';
      if (sig == state.signature) return;

      // First apply of the session: seed the map with whatever the OS still
      // thinks is pending (previous installs/sessions) so reconciliation
      // cancels orphans. Snooze ids (>= snoozeBase) are skipped — a snooze
      // scheduled earlier is not part of the spec set and must survive.
      var current = state.scheduled;
      if (!_orphansSeeded) {
        if (enabled && granted) {
          final pendingIds = await scheduler.pendingNotificationIds();
          final seeded = Map<int, String>.from(current);
          for (final id in pendingIds) {
            if (id >= ReminderIds.snoozeBase) continue;
            seeded.putIfAbsent(id, () => '<os>');
          }
          current = seeded;
        }
      }
      // _orphansSeeded is set only after a successful apply below, so a
      // failed attempt retries the cleanup on the next sync.

      final plan = planReminderReconciliation(
        specs: specs,
        current: current,
        enabled: enabled,
        permissionGranted: granted,
      );

      if (plan.clearAll) {
        await scheduler.cancelAll();
        _orphansSeeded = true;
        state = ReminderSyncState(signature: sig, scheduled: const {});
        return;
      }

      for (final id in plan.cancelIds) {
        await scheduler.cancel(id);
      }
      for (final spec in plan.toSchedule) {
        await scheduler.scheduleOneShot(spec);
      }
      _orphansSeeded = true;
      state = ReminderSyncState(signature: sig, scheduled: plan.scheduled);
    } catch (error, stack) {
      debugPrint('Reminder reconcile failed: $error\n$stack');
      state = state.copyWith(error: error);
    }
  }
}
