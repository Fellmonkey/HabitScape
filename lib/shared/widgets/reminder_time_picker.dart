import 'package:material_ui/material_ui.dart';

import '../../core/keys.dart';

/// Formats minutes-since-midnight as a zero-padded `HH:mm` clock label.
String reminderMinutesLabel(int minutes) {
  final clamped = minutes.clamp(0, 1439);
  final hour = (clamped ~/ 60).toString().padLeft(2, '0');
  final minute = (clamped % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Shows the platform time picker seeded with [initialMinutes] (minutes
/// since midnight; null = now) and returns the picked time in the same
/// units, or null when the picker is dismissed.
Future<int?> showReminderTimePicker(
  BuildContext context, {
  int? initialMinutes,
}) async {
  final initial = initialMinutes == null
      ? TimeOfDay.now()
      : TimeOfDay(
          hour: initialMinutes.clamp(0, 1439) ~/ 60,
          minute: initialMinutes.clamp(0, 1439) % 60,
        );
  final picked = await showTimePicker(context: context, initialTime: initial);
  if (picked == null) return null;
  return picked.hour * 60 + picked.minute;
}

/// A settings/form row showing a reminder time. Tapping the tile opens the
/// picker (handled by the caller); when a time is set and [onClear] is
/// given, a clear button ([K.habitReminderTimeClear]) unsets it instead.
class ReminderTimePickerTile extends StatelessWidget {
  const ReminderTimePickerTile({
    required this.title,
    required this.minutes,
    required this.onTap,
    this.onClear,
    this.tileKey,
    super.key,
  });

  final String title;

  /// Minutes since midnight, or null when no exact time is set.
  final int? minutes;

  final VoidCallback onTap;
  final VoidCallback? onClear;

  /// Key carried by the underlying [ListTile] (e.g. [K.habitReminderTime]).
  final Key? tileKey;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: tileKey,
      title: Text(title),
      subtitle: Text(
        minutes == null ? 'Не задано' : reminderMinutesLabel(minutes!),
      ),
      trailing: minutes != null && onClear != null
          ? IconButton(
              key: K.habitReminderTimeClear,
              icon: const Icon(Icons.clear),
              tooltip: 'Очистить',
              onPressed: onClear,
            )
          : null,
      onTap: onTap,
    );
  }
}
