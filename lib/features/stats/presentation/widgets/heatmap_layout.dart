import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/calendar_grid.dart';
import '../../../../core/utils/date_helpers.dart';

/// One geometry authority for the heatmap: the painter, the hit-test and
/// the scroll-size math all derive from this object instead of re-deriving
/// the same constants in three places.
class HeatmapLayout {
  const HeatmapLayout({
    this.cellSize = 14,
    this.gap = 2,
    this.labelWidth = 18,
    this.monthLabelHeight = 14,
    this.labelGap = 2,
  });

  final double cellSize;
  final double gap;
  final double labelWidth;
  final double monthLabelHeight;
  final double labelGap;

  /// One week column or one weekday row, including the gap.
  double get stride => cellSize + gap;

  /// Top-left of the cell at [week] × [dow] (0 = Monday).
  Offset cellOffset(int week, int dow) => Offset(
    labelWidth + week * stride,
    monthLabelHeight + labelGap + dow * stride,
  );

  /// Week column hit by [dx], or null when the tap lands in the label gutter.
  int? weekHit(double dx) {
    final week = ((dx - labelWidth) / stride).floor();
    return week < 0 ? null : week;
  }

  /// Weekday row hit by [dy], or null outside the 7 rows.
  int? dowHit(double dy) {
    final dow = ((dy - monthLabelHeight - labelGap) / stride).floor();
    return (dow < 0 || dow > 6) ? null : dow;
  }

  /// Full canvas size for [weekCount] week columns.
  Size sizeFor(int weekCount) => Size(
    labelWidth + weekCount * stride,
    monthLabelHeight + labelGap + 7 * stride,
  );
}

/// Rectangles covering each calendar month present on the heatmap grid,
/// oldest first. A month's rect spans the week columns that contain at
/// least one of its days (so a partial first/last month starts/ends
/// mid-grid) and all seven weekday rows. Pure geometry: the painter's
/// hit-test math stays the one authority, and the semantics overlay in
/// `github_heatmap.dart` reuses these rects instead of re-deriving them.
List<({DateTime month, Rect rect})> monthRects(
  HeatmapLayout layout,
  List<List<CalendarCell?>> weeks,
) {
  final firstWeek = <DateTime, int>{};
  final lastWeek = <DateTime, int>{};
  for (var week = 0; week < weeks.length; week++) {
    for (final cell in weeks[week]) {
      if (cell == null) continue;
      final month = firstOfMonth(cell.date);
      firstWeek.putIfAbsent(month, () => week);
      lastWeek[month] = week;
    }
  }
  final months = firstWeek.keys.toList()
    ..sort((a, b) {
      final byWeek = firstWeek[a]!.compareTo(firstWeek[b]!);
      return byWeek != 0 ? byWeek : a.compareTo(b);
    });
  final top = layout.cellOffset(0, 0).dy;
  final bottom = layout.cellOffset(0, 6).dy + layout.cellSize;
  return [
    for (final month in months)
      (
        month: month,
        rect: Rect.fromLTRB(
          layout.cellOffset(firstWeek[month]!, 0).dx,
          top,
          layout.cellOffset(lastWeek[month]!, 0).dx + layout.cellSize,
          bottom,
        ),
      ),
  ];
}

/// One heatmap intensity step: the completion-ratio band it covers and the
/// alpha of the fill it uses on its base colour.
class HeatmapIntensityStep {
  const HeatmapIntensityStep({required this.upTo, required this.alpha});

  /// Upper bound of the ratio band. Inclusive for the first (empty) step,
  /// exclusive for every later step.
  final double upTo;

  /// Fill alpha used by this step (1.0 switches to the full glow).
  final double alpha;
}

/// The five heatmap intensity tiers — the single source for both the painter
/// and the legend, so they can never disagree about how many steps exist or
/// where one band ends and the next begins.
const heatmapIntensityTiers = <HeatmapIntensityStep>[
  HeatmapIntensityStep(upTo: 0.0, alpha: 0.08),
  HeatmapIntensityStep(upTo: 0.25, alpha: 0.35),
  HeatmapIntensityStep(upTo: 0.5, alpha: 0.6),
  HeatmapIntensityStep(upTo: 0.75, alpha: 0.85),
  HeatmapIntensityStep(upTo: 1.0, alpha: 1.0),
];

/// Cell color for a day's completion [ratio] — derived from the single tier
/// list, so the painter can never disagree with the legend about how many
/// steps exist. The empty tier paints [onSurface] faintly; the top tier
/// switches to the full glow; everything in between tints the sage accent.
Color heatmapCellColor(
  double ratio, {
  required Color onSurface,
  required Color doneColor,
  required Color sageColor,
}) {
  var tierIndex = 0;
  while (tierIndex < heatmapIntensityTiers.length - 1) {
    final step = heatmapIntensityTiers[tierIndex];
    final occupies = tierIndex == 0 ? ratio <= step.upTo : ratio < step.upTo;
    if (occupies) break;
    tierIndex++;
  }
  return heatmapTierFill(
    tierIndex,
    onSurface: onSurface,
    doneColor: doneColor,
    sageColor: sageColor,
  );
}

/// The fill for one tier index — shared by the painter and the legend, so a
/// legend swatch can never disagree with the painted cell.
Color heatmapTierFill(
  int tierIndex, {
  required Color onSurface,
  required Color doneColor,
  required Color sageColor,
}) {
  final alpha = heatmapIntensityTiers[tierIndex].alpha;
  if (tierIndex == 0) return onSurface.withValues(alpha: alpha);
  if (tierIndex == heatmapIntensityTiers.length - 1) return doneColor;
  return sageColor.withValues(alpha: alpha);
}
