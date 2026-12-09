import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/theme/app_colors.dart';
import 'package:habitscape/core/utils/calendar_grid.dart';
import 'package:habitscape/features/stats/presentation/widgets/heatmap_layout.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('HeatmapLayout', () {
    const layout = HeatmapLayout();

    test('cellOffset and hit-testing agree on every cell', () {
      for (var week = 0; week < 20; week++) {
        for (var dow = 0; dow < 7; dow++) {
          final offset = layout.cellOffset(week, dow);
          expect(layout.weekHit(offset.dx), week);
          expect(layout.dowHit(offset.dy), dow);
        }
      }
    });

    test('hit-testing rejects the label gutter and out-of-grid taps', () {
      expect(layout.weekHit(layout.labelWidth - 1), isNull);
      expect(
        layout.dowHit(layout.monthLabelHeight + layout.labelGap - 1),
        isNull,
      );
      expect(layout.dowHit(layout.cellOffset(0, 6).dy + layout.stride), isNull);
    });

    test('sizeFor matches the cell math', () {
      const weeks = 12;
      final size = layout.sizeFor(weeks);
      expect(size.width, layout.labelWidth + weeks * layout.stride);
      expect(
        size.height,
        layout.monthLabelHeight + layout.labelGap + 7 * layout.stride,
      );
    });

    test('heatmapIntensityTiers is the shared five-step scale', () {
      expect(heatmapIntensityTiers, hasLength(5));
      expect(heatmapIntensityTiers.map((s) => s.alpha), [
        0.08,
        0.35,
        0.6,
        0.85,
        1.0,
      ]);
      expect(heatmapIntensityTiers.map((s) => s.upTo), [
        0.0,
        0.25,
        0.5,
        0.75,
        1.0,
      ]);
    });
  });

  group('heatmapCellColor', () {
    const onSurface = Colors.black;
    const doneColor = AppColors.emeraldGlow;
    const sageColor = AppColors.sageGreen;

    test('thresholds map to the five tiers', () {
      expect(
        heatmapCellColor(
          0.0,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        onSurface.withValues(alpha: 0.08),
      );
      expect(
        heatmapCellColor(
          0.2,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        AppColors.sageGreen.withValues(alpha: 0.35),
      );
      expect(
        heatmapCellColor(
          0.4,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        AppColors.sageGreen.withValues(alpha: 0.6),
      );
      expect(
        heatmapCellColor(
          0.7,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        AppColors.sageGreen.withValues(alpha: 0.85),
      );
      expect(
        heatmapCellColor(
          1.0,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        AppColors.emeraldGlow,
      );
    });

    test('band boundaries land on the next tier, not the previous one', () {
      expect(
        heatmapCellColor(
          0.25,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        AppColors.sageGreen.withValues(alpha: 0.6),
      );
      expect(
        heatmapCellColor(
          0.5,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        AppColors.sageGreen.withValues(alpha: 0.85),
      );
      expect(
        heatmapCellColor(
          0.75,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        AppColors.emeraldGlow,
      );
      expect(
        heatmapCellColor(
          0.1,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        AppColors.sageGreen.withValues(alpha: 0.35),
      );
    });

    test('negative ratios read as empty (first tier)', () {
      expect(
        heatmapCellColor(
          -0.5,
          onSurface: onSurface,
          doneColor: doneColor,
          sageColor: sageColor,
        ),
        onSurface.withValues(alpha: 0.08),
      );
    });
  });

  group('monthRects', () {
    test('spans the weeks each month occupies, oldest first', () {
      final grid = CalendarGrid.range(
        first: DateTime.utc(2026, 1, 15),
        last: DateTime.utc(2026, 3, 10),
        today: DateTime.utc(2026, 3, 10),
      );
      const layout = HeatmapLayout();

      final rects = monthRects(layout, grid.weeks);

      expect(rects.map((r) => r.month), [
        DateTime.utc(2026, 1, 1),
        DateTime.utc(2026, 2, 1),
        DateTime.utc(2026, 3, 1),
      ]);
      // Every rect covers all seven weekday rows.
      for (final entry in rects) {
        expect(entry.rect.top, layout.cellOffset(0, 0).dy);
        expect(entry.rect.bottom, layout.cellOffset(0, 6).dy + layout.cellSize);
      }
      // Lefts strictly increase, starting at the first week column. (A
      // month boundary falls mid-week, so neighbouring rects share that
      // one column — they do not tile.)
      expect(rects.first.rect.left, layout.cellOffset(0, 0).dx);
      for (var i = 1; i < rects.length; i++) {
        expect(rects[i].rect.left, greaterThan(rects[i - 1].rect.left));
      }
      expect(
        rects.last.rect.right,
        layout.cellOffset(grid.weeks.length - 1, 0).dx + layout.cellSize,
      );
    });
  });
}
