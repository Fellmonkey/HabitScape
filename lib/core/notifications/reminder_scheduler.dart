import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../features/reminders/domain/reminder_spec.dart';

/// Seam over the OS notification scheduling. Feature code schedules through
/// this interface, so tests and web builds can substitute a fake/no-op.
abstract interface class ReminderScheduler {
  /// Platform setup; safe to call repeatedly.
  Future<void> initialize();

  /// Asks for permission (Android 13+). Returns whether notifications are
  /// allowed after the request.
  Future<bool> requestPermission();

  /// Whether notifications are currently allowed by the OS.
  Future<bool> permissionGranted();

  /// Schedules a one-shot reminder at the spec's [ReminderSpec.date].
  Future<void> scheduleOneShot(ReminderSpec spec);

  Future<void> cancel(int id);

  Future<void> cancelAll();

  /// Ids of the notifications the OS still has pending. The sync layer uses
  /// this once per session to seed (and then cancel) orphaned schedules
  /// left over from a previous install state.
  Future<List<int>> pendingNotificationIds();

  /// Registers the callback invoked when the user taps a notification or
  /// one of its inline actions.
  void setNotificationResponseHandler(
    void Function(ReminderResponse response) handler,
  );

  /// The response that launched the app from a notification, if any. The
  /// caller replays it exactly once (e.g. tapping Done while the app was
  /// killed must still log the habit).
  Future<ReminderResponse?> takeLaunchResponse();
}

/// Production implementation backed by `flutter_local_notifications`.
class LocalNotificationsReminderScheduler implements ReminderScheduler {
  LocalNotificationsReminderScheduler({required this.labels});

  final ReminderChannelLabels labels;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  void Function(ReminderResponse)? _responseHandler;

  static const _channelHabits = 'habits';
  static const _channelSummaries = 'summaries';
  static const _channelReflection = 'reflection';

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    await _ensureTimeZone();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        _responseHandler?.call(_toDomainResponse(response));
      },
    );
    _initialized = true;
  }

  ReminderResponse _toDomainResponse(NotificationResponse response) {
    return ReminderResponse(
      payload: response.payload,
      notificationId: response.id,
      action: switch (response.actionId) {
        'done' => ReminderAction.done,
        'snooze' => ReminderAction.snooze,
        _ => null,
      },
    );
  }

  Future<void> _ensureTimeZone() async {
    try {
      tz_data.initializeTimeZones();
      final timezone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timezone.identifier));
    } catch (_) {
      // Keep the default location; scheduling still works, just in UTC.
    }
  }

  @override
  Future<bool> requestPermission() async {
    await initialize();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.requestNotificationsPermission() ?? true;
  }

  @override
  Future<bool> permissionGranted() async {
    await initialize();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return (await android?.areNotificationsEnabled()) ?? true;
  }

  /// Channel by id range: habit occurrences/snoozes (100000+), summaries
  /// (6000–6999), everything else is reflection.
  String _channelFor(int id) {
    if (id >= ReminderIds.habitOccurrenceBase) return _channelHabits;
    if (id >= 6000 && id < 7000) return _channelSummaries;
    return _channelReflection;
  }

  NotificationDetails _detailsFor(ReminderSpec spec) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelFor(spec.id),
        switch (_channelFor(spec.id)) {
          _channelHabits => labels.habits,
          _channelSummaries => labels.summaries,
          _ => labels.reflection,
        },
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        // Inline Done/Later only make sense for habit reminders. Both
        // actions open the app (showsUserInterface) so the response lands
        // on the registered handler either way.
        actions: spec.kind == ReminderKind.habit
            ? [
                AndroidNotificationAction(
                  'done',
                  labels.doneAction,
                  showsUserInterface: true,
                ),
                AndroidNotificationAction(
                  'snooze',
                  labels.snoozeAction,
                  showsUserInterface: true,
                ),
              ]
            : null,
      ),
    );
  }

  @override
  Future<void> scheduleOneShot(ReminderSpec spec) async {
    await initialize();
    final date = spec.date!;
    final scheduled = tz.TZDateTime(
      tz.local,
      date.year,
      date.month,
      date.day,
      spec.hour,
      spec.minute,
    );
    await _plugin.zonedSchedule(
      id: spec.id,
      title: spec.title,
      body: spec.body,
      scheduledDate: scheduled,
      notificationDetails: _detailsFor(spec),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: spec.payload,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await initialize();
    await _plugin.cancel(id: id);
  }

  @override
  Future<void> cancelAll() async {
    await initialize();
    await _plugin.cancelAll();
  }

  @override
  Future<List<int>> pendingNotificationIds() async {
    await initialize();
    final pending = await _plugin.pendingNotificationRequests();
    return [for (final request in pending) request.id];
  }

  @override
  void setNotificationResponseHandler(
    void Function(ReminderResponse response) handler,
  ) {
    _responseHandler = handler;
  }

  @override
  Future<ReminderResponse?> takeLaunchResponse() async {
    await initialize();
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    final response = details.notificationResponse;
    if (response == null) return null;
    return _toDomainResponse(response);
  }
}

/// Web-safe no-op: `flutter_local_notifications` has no web implementation,
/// so the PWA silently falls back to in-app nudges (banners, echo, hints).
class NoopReminderScheduler implements ReminderScheduler {
  const NoopReminderScheduler();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool> permissionGranted() async => true;

  @override
  Future<void> scheduleOneShot(ReminderSpec spec) async {}

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<List<int>> pendingNotificationIds() async => const [];

  @override
  void setNotificationResponseHandler(
    void Function(ReminderResponse response) handler,
  ) {}

  @override
  Future<ReminderResponse?> takeLaunchResponse() async => null;
}
