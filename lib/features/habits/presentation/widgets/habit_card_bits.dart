import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart' hide TimeOfDay;

import '../../../../core/theme/app_palette.dart';
import '../../../../core/theme/enum_visuals.dart';
import '../../../../core/theme/motion_tokens.dart';
import '../../../../domain/enums.dart';
import '../../../../domain/models/entities.dart';
import '../../../../domain/scheduling.dart';

/// Circular check indicator with color-coded states and a water-drop ripple
/// burst on tap. The visible circle stays 28 px; the hit area is the
/// standard 48 px so daily taps don't miss.
class CheckCircle extends StatefulWidget {
  const CheckCircle({
    super.key,
    required this.isDone,
    required this.isSkip,
    required this.onTap,
    this.semanticLabel,
    this.onSkip,
  });

  final bool isDone;
  final bool isSkip;
  final VoidCallback onTap;

  /// Habit title announced by assistive tech; the status word comes from
  /// [habitCheckStatusText].
  final String? semanticLabel;

  /// Optional custom semantics action («Пропустить сегодня») for users who
  /// cannot swipe; null hides the action.
  final VoidCallback? onSkip;

  @override
  State<CheckCircle> createState() => _CheckCircleState();
}

class _CheckCircleState extends State<CheckCircle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dropController;
  late final Animation<double> _ringScale;
  late final Animation<double> _ringOpacity;

  @override
  void initState() {
    super.initState();
    _dropController = AnimationController(
      vsync: this,
      duration: AppMotion.slow,
    );
    _ringScale = Tween(begin: 0.6, end: 2.4).animate(
      CurvedAnimation(parent: _dropController, curve: AppMotion.easeOutStrong),
    );
    _ringOpacity = Tween(begin: 0.5, end: 0.0).animate(
      CurvedAnimation(parent: _dropController, curve: AppMotion.easeOutStrong),
    );
  }

  @override
  void dispose() {
    _dropController.dispose();
    super.dispose();
  }

  void _handleTap() {
    // The ring is feedback for a real change — tapping an already-done check
    // only re-fires nothing. Reduced-motion users skip the expanding ring.
    if (!widget.isDone && !AppMotion.mayDisable(context)) {
      _dropController.forward(from: 0);
    }
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    Color borderColor;
    Color? fillColor;
    IconData? icon;

    if (widget.isDone) {
      borderColor = context.palette.emerald;
      fillColor = context.palette.emerald;
      icon = Icons.check_rounded;
    } else if (widget.isSkip) {
      borderColor = context.palette.greyBlue;
      fillColor = context.palette.greyBlue.withValues(alpha: 0.3);
      icon = Icons.pause_rounded;
    } else {
      borderColor = Theme.of(context).colorScheme.onSurface
          .withValues(alpha: 0.25);
      fillColor = null;
      icon = null;
    }

    return Semantics(
      button: true,
      toggled: widget.isDone,
      label: widget.semanticLabel ?? '',
      value: habitCheckStatusText(isDone: widget.isDone, isSkip: widget.isSkip),
      onTap: _handleTap,
      customSemanticsActions: widget.onSkip == null
          ? null
          : <CustomSemanticsAction, VoidCallback>{
              const CustomSemanticsAction(label: 'Пропустить сегодня'):
                  widget.onSkip!,
            },
      excludeSemantics: true,
      child: GestureDetector(
        onTap: _handleTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _dropController,
                    builder: (context, child) {
                      return Container(
                        width: 28 * _ringScale.value,
                        height: 28 * _ringScale.value,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: context.palette.emerald.withValues(
                              alpha: _ringOpacity.value,
                            ),
                            width: 2.5,
                          ),
                        ),
                      );
                    },
                  ),
                  AnimatedContainer(
                    duration: AppMotion.base,
                    curve: AppMotion.easeOutStrong,
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: fillColor,
                      border: fillColor == null
                          ? Border.all(color: borderColor, width: 2)
                          : null,
                    ),
                    child: icon != null
                        ? Icon(icon, size: 18, color: Colors.white)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Status word announced for the check circle: done beats skip, everything
/// else is simply not done yet.
String habitCheckStatusText({required bool isDone, required bool isSkip}) {
  if (isDone) return 'выполнено';
  if (isSkip) return 'пропущено сегодня';
  return 'не выполнено';
}

/// Pure display rules for a habit card, kept out of the card's build method.
bool habitShowsFrequencyBadge(Habit habit) {
  final type = FrequencyType.fromString(habit.frequencyType);
  return type == FrequencyType.weekdays ||
      type == FrequencyType.xPerWeek ||
      type == FrequencyType.everyXDays ||
      type == FrequencyType.cycle;
}

/// Quantified subtitle: «3 / 8 стаканов» (unit omitted when the habit has
/// none). [value] is today's accumulated amount, already optimistic-folded.
String habitQuantifiedProgressText(Habit habit, int value) {
  final unit = habit.targetUnit?.trim() ?? '';
  final target = habit.targetValue ?? 0;
  return unit.isEmpty ? '$value / $target' : '$value / $target $unit';
}

/// Card title: the name plus today's cycle label when the habit uses a cycle.
String habitCardTitle(Habit habit, DateTime today) {
  if (FrequencyType.fromString(habit.frequencyType) != FrequencyType.cycle) {
    return habit.name;
  }
  final label = getCycleLabelForDate(habit, today);
  return label == null || label.isEmpty ? habit.name : '${habit.name}: $label';
}

/// Small icon representing the habit.
class HabitIconBadge extends StatelessWidget {
  const HabitIconBadge({super.key, required this.icon});

  final String icon;

  @override
  Widget build(BuildContext context) {
    final type = HabitIcon.fromString(icon);
    return Icon(
      type.visual.icon,
      size: 20,
      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.6),
    );
  }
}
