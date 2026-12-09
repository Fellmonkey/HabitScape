import 'package:material_ui/material_ui.dart' hide TimeOfDay;

import '../../../../core/formatting/formatting.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/enum_visuals.dart';
import '../../../../core/utils/localized_dates.dart';
import '../../../../domain/completion.dart';

/// One written-moment row in the month spread: date, mood dot, and the
/// moment text. Tap opens the day.
class MonthMomentRow extends StatelessWidget {
  const MonthMomentRow({required this.day, required this.onTap, super.key});

  final MonthSpreadDay day;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mood = day.mood;

    final semanticsLabel = [
      formatSpokenDate(day.date),
      if (mood != null) mood.localizedName.toLowerCase(),
      day.moment!,
    ].join(', ');

    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      label: semanticsLabel,
      child: InkWell(
        borderRadius: AppRadius.borderS,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 64,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${day.date.day}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      shortWeekdayNames[day.date.weekday],
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (mood != null)
                Icon(mood.icon, size: 16, color: mood.color(context))
              else
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  day.moment!,
                  style: theme.textTheme.bodyMedium,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
