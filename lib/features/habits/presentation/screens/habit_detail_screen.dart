import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide TimeOfDay;

import '../../../../core/config/app_constants.dart';
import '../../../../core/keys.dart';
import '../../../../core/settings/today.dart';
import '../../../../core/theme/app_palette.dart';
import '../../../../domain/enums.dart';
import '../../../../domain/models/entities.dart';
import '../../../../shared/widgets/app_sheets.dart';
import '../../../../shared/widgets/confirm_delete_dialog.dart';
import '../../../../shared/widgets/undo_feedback.dart';
import '../../providers/habit_actions.dart';
import '../../providers/habit_metrics_providers.dart';
import '../../providers/habit_streams.dart';
import '../widgets/habit_form_sheet.dart';
import '../widgets/habit_info_row.dart';
import '../widgets/habit_lifecycle_section.dart';
import '../widgets/history_sliver.dart';
import '../widgets/month_heatmap.dart';
import '../widgets/month_stats_section.dart';
import '../widgets/time_distribution_section.dart';

/// The actions offered on the habit-detail menu — typed verbs, so the menu
/// and its handler can never disagree on a meaning.
enum HabitDetailAction { skip, focus, unfocus, archive, delete, note }

/// Habit detail screen — stats, heatmap, streak info, time distribution.
class HabitDetailScreen extends ConsumerStatefulWidget {
  const HabitDetailScreen({required this.habitId, super.key});

  final int habitId;

  @override
  ConsumerState<HabitDetailScreen> createState() => _HabitDetailScreenState();
}

class _HabitDetailScreenState extends ConsumerState<HabitDetailScreen> {
  int _tab = 0;

  int get habitId => widget.habitId;

  @override
  Widget build(BuildContext context) {
    final habitAsync = ref.watch(habitProvider(habitId));
    final theme = Theme.of(context);
    final now = ref.watch(todayDateProvider);
    // Watch unconditionally: hooks inside `when(data:)` are skipped while the
    // habit is loading/erroring, which breaks provider subscription rules.
    final metricsAsync = ref.watch(
      habitMetricsProvider((
        habitId: habitId,
        year: now.year,
        month: now.month,
      )),
    );

    return habitAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('Ошибка: $e')),
      ),
      data: (habit) {
        return Scaffold(
          body: CustomScrollView(
            slivers: [
              // ── App Bar ──
              SliverAppBar(
                pinned: true,
                expandedHeight: 120,
                flexibleSpace: FlexibleSpaceBar(
                  title: Text(
                    habit.name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  titlePadding: const EdgeInsets.only(
                    left: 56,
                    bottom: 16,
                    right: 16,
                  ),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: 'Редактировать',
                    onPressed: () => _showEditSheet(context, ref, habit),
                  ),
                  if (habit.isFocus)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(
                        Icons.star_rounded,
                        color: context.palette.amber,
                      ),
                    ),
                  PopupMenuButton<HabitDetailAction>(
                    key: K.habitDetailMenu,
                    onSelected: (val) => _handleMenu(context, ref, val, habit),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        key: K.habitDetailSkip,
                        value: HabitDetailAction.skip,
                        child: Text('Пропустить сегодня'),
                      ),
                      const PopupMenuItem(
                        key: K.habitDetailNote,
                        value: HabitDetailAction.note,
                        child: Text('Комментарий к сегодняшней записи'),
                      ),
                      PopupMenuItem(
                        value: habit.isFocus
                            ? HabitDetailAction.unfocus
                            : HabitDetailAction.focus,
                        child: Text(
                          habit.isFocus
                              ? 'Убрать из фокуса'
                              : 'Добавить в фокус',
                        ),
                      ),
                      const PopupMenuItem(
                        value: HabitDetailAction.archive,
                        child: Text('Архивировать'),
                      ),
                      const PopupMenuItem(
                        value: HabitDetailAction.delete,
                        child: Text('Удалить'),
                      ),
                    ],
                  ),
                ],
              ),

              // ── Tabs ──
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Обзор')),
                      ButtonSegment(value: 1, label: Text('История')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (s) => setState(() => _tab = s.first),
                  ),
                ),
              ),

              // ── Body ──
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.list(
                  children: [
                    const SizedBox(height: 8),

                    // Habit info chip row
                    HabitInfoRow(habit: habit),
                    const SizedBox(height: 20),

                    if (_tab == 0) ...[
                      metricsAsync.when(
                        loading: () => const SizedBox(
                          height: 120,
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (e, _) => Text('Ошибка метрик: $e'),
                        data: (m) => MonthStatsSection(
                          metrics: m,
                          year: now.year,
                          month: now.month,
                        ),
                      ),
                      const SizedBox(height: 24),

                      Text(
                        'Активность за месяц',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      MonthHeatmap(
                        habitId: habitId,
                        year: now.year,
                        month: now.month,
                      ),
                      const SizedBox(height: 24),

                      metricsAsync.when(
                        loading: () => const SizedBox.shrink(),
                        error: (_, _) => const SizedBox.shrink(),
                        data: (m) => TimeDistributionSection(metrics: m),
                      ),
                      const SizedBox(height: 24),

                      // Life span: age, stability and totals over the whole
                      // existence — the "Привычки" card's data, at home on
                      // the habit's own screen.
                      HabitLifecycleSection(habitId: habitId),
                      const SizedBox(height: 24),
                    ],

                    if (_tab == 1) ...[
                      Text('История', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),

              if (_tab == 1)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: HistorySection(habitId: habitId),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 80)),
            ],
          ),
        );
      },
    );
  }

  void _showEditSheet(BuildContext context, WidgetRef ref, Habit habit) {
    AppSheets.show(context, builder: (_) => HabitFormSheet(habit: habit));
  }

  /// Comment on today's entry: a plain text dialog over the live log's
  /// current note; saving an empty text clears it.
  Future<void> _showNoteDialog(BuildContext context, WidgetRef ref) async {
    final initial = ref.read(todayLogForHabitProvider(habitId))?.note ?? '';
    final controller = TextEditingController(text: initial);
    final saved = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Комментарий к сегодняшней записи'),
        content: TextField(
          key: K.habitNoteField,
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Комментарий',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Отмена'),
          ),
          TextButton(
            key: K.habitNoteSave,
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (saved == null) return;
    await ref.read(habitActionsProvider.notifier).setTodayNote(habitId, saved);
  }

  Future<void> _handleMenu(
    BuildContext context,
    WidgetRef ref,
    HabitDetailAction action,
    Habit habit,
  ) async {
    final actions = ref.read(habitActionsProvider.notifier);
    final nav = Navigator.of(context);

    switch (action) {
      case HabitDetailAction.skip:
        final previous = ref.read(todayLogForHabitProvider(habitId))?.status;
        await actions.logToday([habitId], status: LogStatus.skip);
        if (context.mounted) {
          showUndoSnackBar(
            context,
            message: 'Пропуск засчитан. Ничего не сброшено.',
            onUndo: () => actions.undoTodayLog(habitId, previous: previous),
          );
        }
        return;
      case HabitDetailAction.note:
        await _showNoteDialog(context, ref);
        return;
      case HabitDetailAction.focus:
        final ok = await actions.setFocus(habitId, isFocus: true);
        if (!ok && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Максимум ${AppConstants.maxFocusHabits} фокусных привычек',
              ),
            ),
          );
        }
        return;
      case HabitDetailAction.unfocus:
        await actions.setFocus(habitId, isFocus: false);
        return;
      case HabitDetailAction.archive:
        await actions.setLifecycle(habitId, HabitLifecycleAction.archive);
        if (context.mounted) nav.pop();
        return;
      case HabitDetailAction.delete:
        final confirmed = await confirmDeleteHabit(
          context,
          habitName: habit.name,
        );
        if (confirmed == true) {
          await actions.setLifecycle(habitId, HabitLifecycleAction.delete);
          if (context.mounted) nav.pop();
        }
        return;
    }
  }
}
