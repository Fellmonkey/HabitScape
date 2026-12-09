/// The character of a reminder — what it nudges about. The first-launch
/// prompt and the settings scope use these to let the user choose how much
/// they want: everything, only the reflective summaries (week/month/moment),
/// or nothing.
enum ReminderKind {
  /// Daily «пора выполнить» for a habit at its configured time of day.
  habit,

  /// The evening catch-up nudge when habits are still undone.
  nudge,

  /// The Sunday week-closing summary.
  weekSummary,

  /// The month-closing summary (last three days).
  monthSummary,

  /// The evening invite to write today's moment.
  moment,

  /// «You haven't visited in N days» — a soft return nudge.
  returning;

  /// Human-readable short label for dialogs/UI.
  String get label => switch (this) {
    ReminderKind.habit => 'Привычки',
    ReminderKind.nudge => 'Вечерний толчок',
    ReminderKind.weekSummary => 'Итог недели',
    ReminderKind.monthSummary => 'Итог месяца',
    ReminderKind.moment => 'Момент дня',
    ReminderKind.returning => 'Возвращение',
  };
}

/// Scope picked in the first-launch explainer. Typed so the widget cannot
/// pass an arbitrary string into the command that applies the answer.
enum ReminderScope { all, essentials, none }

/// Inline notification action the user can take without opening the app.
enum ReminderAction { done, snooze }

/// A notification interaction handed from the platform scheduler to the
/// feature layer. [action] is null for a plain tap on the notification body;
/// [payload] is the router path carried by the notification.
class ReminderResponse {
  const ReminderResponse({this.payload, this.action, this.notificationId});

  final String? payload;
  final ReminderAction? action;
  final int? notificationId;
}

/// Parses a `/habit/<id>` payload into its habit id, or null for any other
/// (or malformed) payload.
int? habitIdFromPayload(String? payload) =>
    ReminderIds.habitIdFromPayload(payload);

/// User-configurable fire times for the global (non-habit) reminders, plus
/// the optional quiet-hours window. All values are minutes since midnight.
class ReminderTimes {
  const ReminderTimes({
    this.nudgeMinutes = 20 * 60,
    this.weekSummaryMinutes = 19 * 60,
    this.monthSummaryMinutes = 19 * 60,
    this.returningMinutes = 19 * 60,
    this.momentMinutes = 21 * 60,
    this.quietStartMinutes,
    this.quietEndMinutes,
  }) : assert(nudgeMinutes >= 0 && nudgeMinutes < 1440),
       assert(weekSummaryMinutes >= 0 && weekSummaryMinutes < 1440),
       assert(monthSummaryMinutes >= 0 && monthSummaryMinutes < 1440),
       assert(returningMinutes >= 0 && returningMinutes < 1440),
       assert(momentMinutes >= 0 && momentMinutes < 1440),
       assert(
         quietStartMinutes == null ||
             (quietStartMinutes >= 0 && quietStartMinutes < 1440),
       ),
       assert(
         quietEndMinutes == null ||
             (quietEndMinutes >= 0 && quietEndMinutes < 1440),
       );

  final int nudgeMinutes;
  final int weekSummaryMinutes;
  final int monthSummaryMinutes;
  final int returningMinutes;
  final int momentMinutes;

  /// Quiet-hours bounds (minutes since midnight); null = no quiet hours.
  /// The window may wrap midnight (e.g. 22:00 → 08:00).
  final int? quietStartMinutes;
  final int? quietEndMinutes;

  bool get hasQuietHours =>
      quietStartMinutes != null && quietEndMinutes != null;

  /// The configured minutes for a global [kind]; habit reminders carry their
  /// own per-habit time, so they have no global value (null).
  int? minutesFor(ReminderKind kind) => switch (kind) {
    ReminderKind.nudge => nudgeMinutes,
    ReminderKind.weekSummary => weekSummaryMinutes,
    ReminderKind.monthSummary => monthSummaryMinutes,
    ReminderKind.moment => momentMinutes,
    ReminderKind.returning => returningMinutes,
    ReminderKind.habit => null,
  };

  /// Returns a copy with [kind]'s global time replaced by [minutes]. Habit
  /// reminders have no global time, so they return this unchanged.
  ReminderTimes withMinutesFor(ReminderKind kind, int minutes) =>
      switch (kind) {
        ReminderKind.nudge => copyWith(nudgeMinutes: minutes),
        ReminderKind.weekSummary => copyWith(weekSummaryMinutes: minutes),
        ReminderKind.monthSummary => copyWith(monthSummaryMinutes: minutes),
        ReminderKind.moment => copyWith(momentMinutes: minutes),
        ReminderKind.returning => copyWith(returningMinutes: minutes),
        ReminderKind.habit => this,
      };

  static const Object _unset = Object();

  ReminderTimes copyWith({
    int? nudgeMinutes,
    int? weekSummaryMinutes,
    int? monthSummaryMinutes,
    int? returningMinutes,
    int? momentMinutes,
    Object? quietStartMinutes = _unset,
    Object? quietEndMinutes = _unset,
  }) {
    return ReminderTimes(
      nudgeMinutes: nudgeMinutes ?? this.nudgeMinutes,
      weekSummaryMinutes: weekSummaryMinutes ?? this.weekSummaryMinutes,
      monthSummaryMinutes: monthSummaryMinutes ?? this.monthSummaryMinutes,
      returningMinutes: returningMinutes ?? this.returningMinutes,
      momentMinutes: momentMinutes ?? this.momentMinutes,
      quietStartMinutes: identical(quietStartMinutes, _unset)
          ? this.quietStartMinutes
          : quietStartMinutes as int?,
      quietEndMinutes: identical(quietEndMinutes, _unset)
          ? this.quietEndMinutes
          : quietEndMinutes as int?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReminderTimes &&
          nudgeMinutes == other.nudgeMinutes &&
          weekSummaryMinutes == other.weekSummaryMinutes &&
          monthSummaryMinutes == other.monthSummaryMinutes &&
          returningMinutes == other.returningMinutes &&
          momentMinutes == other.momentMinutes &&
          quietStartMinutes == other.quietStartMinutes &&
          quietEndMinutes == other.quietEndMinutes;

  @override
  int get hashCode => Object.hash(
    nudgeMinutes,
    weekSummaryMinutes,
    monthSummaryMinutes,
    returningMinutes,
    momentMinutes,
    quietStartMinutes,
    quietEndMinutes,
  );
}

/// A single scheduled notification. Pure data — no plugin imports, so the
/// templates can be unit-tested without a device.
class ReminderSpec {
  const ReminderSpec({
    required this.id,
    required this.title,
    required this.body,
    required this.hour,
    required this.minute,
    required this.kind,
    this.date,
    this.payload,
  });

  /// Stable per-kind id. Habit occurrences are
  /// [ReminderIds.habitOccurrenceBase] + habitId * 8 + occurrence index so
  /// they can be cancelled when the habit is deleted or archived.
  final int id;

  final String title;
  final String body;

  /// What this reminder is about — used for scope filtering.
  final ReminderKind kind;

  /// Fire time of day (0..23, 0..59).
  final int hour;
  final int minute;

  /// Local date for a one-shot reminder. Every reminder is scheduled as a
  /// one-shot now (habits roll forward over the next occurrences), so
  /// production specs always carry a date.
  final DateTime? date;

  /// go_router path to open when the notification is tapped.
  final String? payload;

  /// Kept for callers that still branch on it; all production specs are
  /// one-shot, so this is false for everything the templates build.
  bool get repeatsDaily => date == null;

  /// Identity for sync: two specs with the same signature are equivalent, so
  /// the gate only touches the OS when the set actually changed. Title and
  /// body are part of the identity — a copy change must reschedule.
  String get signature =>
      '$id|$hour:$minute|${date?.toIso8601String() ?? 'daily'}|$payload|$title|$body';
}

/// Well-known ids for the non-habit reminders. Habit occurrences start at
/// [habitOccurrenceBase] and snoozes live at 900000+ (see [snooze]).
abstract final class ReminderIds {
  static const eveningNudge = 5000;
  static const weekSummary = 6000;

  /// One id per remaining day of the month-closing window (6100 + offset).
  static const monthSummaryStart = 6100;
  static const moment = 7000;
  static const returning = 8000;

  /// First habit-occurrence id. Each habit owns a stride of 8 ids
  /// (indexes 0..7; templates use 0..6 for up to 7 rolling occurrences).
  static const habitOccurrenceBase = 100000;

  /// Snooze ids start here so they are recognisable (and preserved by the
  /// orphan cleanup) during reconciliation.
  static const snoozeBase = 900000;

  /// Id of the [index]-th upcoming occurrence of [habitId].
  static int habitOccurrence(int habitId, int index) =>
      habitOccurrenceBase + habitId * 8 + index;

  /// Id of the snooze reminder for [habitId] on [day]. The day-of-epoch
  /// modulo 8 recycles the habit's 8-id stride across days.
  static int snooze(int habitId, DateTime day) {
    final daysSinceEpoch =
        DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    return snoozeBase + habitId * 8 + (daysSinceEpoch % 8);
  }

  /// Parses a `/habit/<id>` payload into its habit id.
  static int? habitIdFromPayload(String? payload) {
    if (payload == null) return null;
    const prefix = '/habit/';
    if (!payload.startsWith(prefix)) return null;
    return int.tryParse(payload.substring(prefix.length));
  }

  /// Decodes the habit id from a habit-occurrence or snooze notification id.
  static int? habitIdFromNotificationId(int? id) {
    if (id == null) return null;
    if (id >= snoozeBase) return (id - snoozeBase) ~/ 8;
    if (id >= habitOccurrenceBase) return (id - habitOccurrenceBase) ~/ 8;
    return null;
  }
}

/// User-facing names of the platform notification channels.
///
/// Owned by domain so the platform service depends on a port, never on the
/// feature's copy or on the notification plugin.
abstract interface class ReminderChannelLabels {
  String get habits;
  String get summaries;
  String get reflection;

  /// Label of the inline «mark done» notification action.
  String get doneAction;

  /// Label of the inline «remind later» notification action.
  String get snoozeAction;
}
