import 'models/entities.dart';
import 'utils/date_helpers.dart';

/// Serializes the habit journal as CSV: one row per log, oldest first.
///
/// Format (RFC 4180): header `date,habit_name,status,logged_hour,logged_value`,
/// CRLF line endings, fields containing `,`, `"`, CR or LF are quoted with
/// internal quotes doubled. Dates render as `yyyy-MM-dd` (UTC); a missing
/// hour/value renders as an empty field. Logs whose habit no longer exists
/// are skipped (orphans are possible after partial restores). No BOM here —
/// the repository adds the UTF-8 BOM when encoding to bytes.
String formatHabitLogCsv(List<Habit> habits, List<HabitLog> logs) {
  final habitById = {for (final habit in habits) habit.id: habit};

  final rows = logs.where((log) => habitById.containsKey(log.habitId)).toList()
    ..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      final byName = habitById[a.habitId]!.name.compareTo(
        habitById[b.habitId]!.name,
      );
      if (byName != 0) return byName;
      // Deterministic tie-break for same-day rows of equally named habits.
      final byHabit = a.habitId.compareTo(b.habitId);
      return byHabit != 0 ? byHabit : a.id.compareTo(b.id);
    });

  final lines = <String>[
    'date,habit_name,status,logged_hour,logged_value',
    for (final log in rows)
      [
        _formatDate(log.date),
        _escape(habitById[log.habitId]!.name),
        log.status.name,
        log.loggedHour?.toString() ?? '',
        log.loggedValue?.toString() ?? '',
      ].join(','),
  ];

  return '${lines.join('\r\n')}\r\n';
}

String _formatDate(int unixSeconds) {
  final date = dateFromUnix(unixSeconds);
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

String _escape(String field) {
  if (!field.contains(',') &&
      !field.contains('"') &&
      !field.contains('\r') &&
      !field.contains('\n')) {
    return field;
  }
  return '"${field.replaceAll('"', '""')}"';
}
