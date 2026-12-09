import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/keys.dart';
import '../../../../core/notifications/reminder_settings.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/reminder_time_picker.dart';
import '../../../reminders/domain/reminder_spec.dart';
import '../../../reminders/providers/reminder_actions.dart';

/// Opt-in toggle for local reminders. Enabling asks the OS for permission
/// first (Android 13+); a denial keeps reminders off with a hint.
class NotificationsTile extends ConsumerStatefulWidget {
  const NotificationsTile({super.key});

  @override
  ConsumerState<NotificationsTile> createState() => _NotificationsTileState();
}

class _NotificationsTileState extends ConsumerState<NotificationsTile> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(notificationEnabledProvider).value ?? false;
    final theme = Theme.of(context);
    final times =
        ref.watch(reminderTimesProvider).value ?? const ReminderTimes();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: AppRadius.borderL),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 2,
            ),
            dense: true,
            key: K.settingsNotifications,
            secondary: const Icon(Icons.notifications_active_outlined),
            title: Text('Напоминания', style: theme.textTheme.titleMedium),
            subtitle: Text(
              enabled
                  ? 'Уведомления о привычках и итогах включены'
                  : 'Локальные уведомления — офлайн, на устройстве',
              style: theme.textTheme.bodyMedium,
            ),
            value: enabled,
            onChanged: _busy ? null : _toggle,
          ),
        ),
        if (enabled)
          Card(
            shape: RoundedRectangleBorder(borderRadius: AppRadius.borderL),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in _kindTiles)
                  ReminderTimePickerTile(
                    tileKey: K.settingsReminderTime(entry.kind.name),
                    title: entry.title,
                    minutes: times.minutesFor(entry.kind),
                    onTap: () =>
                        _pickKind(entry.kind, times.minutesFor(entry.kind)!),
                  ),
                ReminderTimePickerTile(
                  tileKey: K.settingsQuietStart,
                  title: 'Начало тихих часов',
                  minutes: times.quietStartMinutes,
                  onTap: () => _pickQuiet(start: true, times: times),
                  onClear: () => _clearQuiet(start: true, times: times),
                ),
                ReminderTimePickerTile(
                  tileKey: K.settingsQuietEnd,
                  title: 'Конец тихих часов',
                  minutes: times.quietEndMinutes,
                  onTap: () => _pickQuiet(start: false, times: times),
                  onClear: () => _clearQuiet(start: false, times: times),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static const _kindTiles = [
    (kind: ReminderKind.nudge, title: 'Вечерний толчок'),
    (kind: ReminderKind.weekSummary, title: 'Итог недели'),
    (kind: ReminderKind.monthSummary, title: 'Итог месяца'),
    (kind: ReminderKind.moment, title: 'Момент дня'),
  ];

  Future<void> _pickKind(ReminderKind kind, int currentMinutes) async {
    final picked = await showReminderTimePicker(
      context,
      initialMinutes: currentMinutes,
    );
    if (picked == null || !mounted) return;
    final times =
        ref.read(reminderTimesProvider).value ?? const ReminderTimes();
    await ref
        .read(notificationActionsProvider.notifier)
        .setReminderTimes(times.withMinutesFor(kind, picked));
  }

  Future<void> _pickQuiet({
    required bool start,
    required ReminderTimes times,
  }) async {
    final picked = await showReminderTimePicker(
      context,
      initialMinutes: start ? times.quietStartMinutes : times.quietEndMinutes,
    );
    if (picked == null || !mounted) return;
    final current =
        ref.read(reminderTimesProvider).value ?? const ReminderTimes();
    await ref
        .read(notificationActionsProvider.notifier)
        .setReminderTimes(
          start
              ? current.copyWith(quietStartMinutes: picked)
              : current.copyWith(quietEndMinutes: picked),
        );
  }

  Future<void> _clearQuiet({
    required bool start,
    required ReminderTimes times,
  }) async {
    await ref
        .read(notificationActionsProvider.notifier)
        .setReminderTimes(
          start
              ? times.copyWith(quietStartMinutes: null)
              : times.copyWith(quietEndMinutes: null),
        );
  }

  Future<void> _toggle(bool value) async {
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(reminderActionsProvider.notifier)
          .toggle(value);
      if (result == ReminderToggleResult.permissionDenied && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Разрешение на уведомления не выдано — '
              'включите его в настройках системы',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
