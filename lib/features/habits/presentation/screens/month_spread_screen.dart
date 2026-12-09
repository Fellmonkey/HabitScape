import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/keys.dart';
import '../../../../core/services/month_spread_exporter.dart';
import '../../../../core/services/png_share_contract.dart';
import '../../../../core/settings/diagnostics_log.dart';
import '../../../../core/settings/today.dart';
import '../../../../core/theme/motion_tokens.dart';
import '../../../../core/utils/date_helpers.dart';
import '../../../../core/utils/localized_dates.dart';
import '../../../../domain/result.dart';
import '../../../../features/onboarding/presentation/app_tours.dart';
import '../../../../features/onboarding/presentation/hint_tour.dart';
import '../../../../shared/widgets/app_sheets.dart';
import '../../../../shared/widgets/error_feedback.dart';
import '../../providers/month_spread_providers.dart';
import '../widgets/day_moment_sheet.dart';
import '../widgets/month_spread_view.dart';

/// Month spread — the history screen: a calendar week-grid with mood
/// colours, habit marks and the "one line about the day" feed.
class MonthSpreadScreen extends ConsumerStatefulWidget {
  const MonthSpreadScreen({super.key, this.initialDateTs});

  /// Opens the spread on the month containing this unix-seconds date
  /// (e.g. deep-linked from search). Null opens the current month.
  final int? initialDateTs;

  @override
  ConsumerState<MonthSpreadScreen> createState() => _MonthSpreadScreenState();
}

class _MonthSpreadScreenState extends ConsumerState<MonthSpreadScreen>
    with OnboardingTourMixin<MonthSpreadScreen> {
  late DateTime _month; // first-of-month of the displayed month

  /// Accumulated horizontal drag distance (for slow swipes without flick).
  double _dragDx = 0;

  /// Direction of the last month change (+1 forward, -1 back), used to slide
  /// the incoming month from the matching side.
  int _slideDir = 1;

  @override
  String get tourScope => AppTourIds.spread;

  @override
  void initState() {
    super.initState();
    _month = widget.initialDateTs != null
        ? firstOfMonth(dateFromUnix(widget.initialDateTs!))
        : ref.read(currentMonthStartProvider);
  }

  int get _monthTs => _month.unixSeconds;

  void _shiftMonth(int delta) {
    setState(() {
      _slideDir = delta;
      _month = DateTime.utc(_month.year, _month.month + delta, 1);
    });
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    _dragDx += details.delta.dx;
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    // Fast flicks win by velocity, slow drags by accumulated distance.
    final dir = velocity.abs() > 300
        ? (velocity < 0 ? 1 : -1)
        : _dragDx.abs() > 40
        ? (_dragDx < 0 ? 1 : -1)
        : 0;
    _dragDx = 0;
    if (dir != 0) _shiftMonth(dir);
  }

  void _goToToday() {
    setState(() => _month = ref.read(currentMonthStartProvider));
  }

  bool get _isCurrentMonth {
    final now = ref.read(todayDateProvider);
    return _month.year == now.year && _month.month == now.month;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(todayDateProvider); // keep «today» frame correct across midnight
    final theme = Theme.of(context);
    final daysAsync = ref.watch(monthSpreadProvider(_monthTs));
    final summary = ref.watch(monthSpreadSummaryProvider(_monthTs));

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: K.monthSpreadPrev,
              tooltip: 'Предыдущий месяц',
              onPressed: () => _shiftMonth(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Text(
              '${monthNames[_month.month]} ${_month.year}',
              key: K.monthSpreadTitle,
              style: theme.textTheme.titleLarge,
            ),
            IconButton(
              key: K.monthSpreadNext,
              tooltip: 'Следующий месяц',
              onPressed: () => _shiftMonth(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          if (!_isCurrentMonth)
            TextButton(
              key: K.monthSpreadToday,
              onPressed: _goToToday,
              child: const Text('Сегодня'),
            ),
          IconButton(
            key: K.monthSpreadExport,
            tooltip: 'Поделиться месяцем',
            onPressed: _exportMonth,
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: GestureDetector(
        // Horizontal swipes switch months; vertical scrolling stays with the list.
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: _onHorizontalDragUpdate,
        onHorizontalDragEnd: _onHorizontalDragEnd,
        // One stable hint target for the whole body: the month switcher keeps
        // the outgoing month mounted during the slide, so two targets with the
        // same id would briefly coexist — hoisting it here keeps a single
        // registration (and the tour spotlight covers the swipe gesture).
        child: tourTarget(
          AppHintIds.spreadGrid,
          AnimatedSwitcher(
            duration: AppMotion.travel,
            switchInCurve: AppMotion.easeInOutStrong,
            switchOutCurve: AppMotion.easeInOutStrong,
            transitionBuilder: (child, animation) => SlideTransition(
              position: Tween(
                begin: Offset(_slideDir * 0.18, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
            child: KeyedSubtree(
              key: ValueKey(_monthTs),
              child: daysAsync.when(
                // Hidden body avoids a layout flash while data loads.
                loading: () => const SizedBox.shrink(),
                error: (e, _) => Center(child: Text('Ошибка: $e')),
                data: (days) => MonthSpreadView(
                  days: days,
                  monthTs: _monthTs,
                  summary: summary,
                  onDayTap: _openDay,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openDay(DateTime date) async {
    await AppSheets.show(
      context,
      builder: (_) => DayMomentSheet(dateTimestamp: date.unixSeconds),
    );
    // DayNoteActions invalidates the spread data when the sheet saves.
  }

  // ── Month spread export (PNG) ───────────────────────────────

  /// Shares a PNG photo of the month.
  Future<void> _exportMonth() async {
    final days = ref
        .read(monthSpreadProvider(_monthTs))
        .whenOrNull(data: (d) => d);
    if (days == null || !mounted) return;

    final exporter = ref.read(monthSpreadExporterProvider);
    final summary = ref.read(monthSpreadSummaryProvider(_monthTs));
    final width = MediaQuery.sizeOf(context).width;
    final capture = await exporter.capturePng(
      context,
      MonthSpreadView(
        days: days,
        monthTs: _monthTs,
        summary: summary,
        onDayTap: (_) {},
        capture: true,
      ),
      width: width,
    );
    if (!mounted) return;
    final bytes = switch (capture) {
      Ok(:final value) => value,
      Err(:final error) => () {
        showErrorSnackBar(
          context,
          error,
          prefix: 'Не удалось создать изображение',
          diagnostics: ref.read(diagnosticsLogProvider),
          source: 'month_spread_export',
        );
        return null;
      }(),
    };
    if (bytes == null) return;
    final outcome = await exporter.sharePng(bytes, fileName: _exportFileName());
    if (outcome == ShareOutcome.failed && mounted) {
      _showSnackBar(context, 'Не удалось поделиться');
    }
  }

  String _exportFileName() {
    final m = _month.month.toString().padLeft(2, '0');
    return 'habitscape_${_month.year}-$m.png';
  }

  void _showSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
