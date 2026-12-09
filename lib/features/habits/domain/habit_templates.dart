import '../../../domain/enums.dart';
import '../../../domain/scheduling.dart';

/// Ready-made habit templates so a new habit can be created in two taps.
class HabitTemplate {
  const HabitTemplate({
    required this.name,
    required this.icon,
    required this.frequency,
    this.timeOfDay = TimeOfDay.anytime,
    this.targetValue,
    this.targetUnit,
    this.stepValue,
  });

  final String name;
  final HabitIcon icon;
  final HabitFrequency frequency;
  final TimeOfDay timeOfDay;

  /// Quantified target per day; null = binary template.
  final int? targetValue;
  final String? targetUnit;

  /// Amount one card increment adds; null defaults to 1 in the draft.
  final int? stepValue;
}

final habitTemplates = List<HabitTemplate>.unmodifiable(<HabitTemplate>[
  const HabitTemplate(
    name: 'Выпить воду',
    icon: HabitIcon.water,
    frequency: DailyFrequency(),
    timeOfDay: TimeOfDay.morning,
    targetValue: 8,
    targetUnit: 'стаканов',
    stepValue: 1,
  ),
  const HabitTemplate(
    name: 'Прогулка 20 минут',
    icon: HabitIcon.walk,
    frequency: DailyFrequency(),
    timeOfDay: TimeOfDay.afternoon,
    targetValue: 20,
    targetUnit: 'мин',
    stepValue: 5,
  ),
  const HabitTemplate(
    name: 'Чтение 20 минут',
    icon: HabitIcon.book,
    frequency: DailyFrequency(),
    timeOfDay: TimeOfDay.evening,
    targetValue: 20,
    targetUnit: 'мин',
    stepValue: 5,
  ),
  HabitTemplate(
    name: 'Тренировка',
    icon: HabitIcon.fitness,
    frequency: WeekdaysFrequency(const [1, 3, 5]),
    timeOfDay: TimeOfDay.afternoon,
  ),
  const HabitTemplate(
    name: 'Медитация',
    icon: HabitIcon.meditation,
    frequency: DailyFrequency(),
    timeOfDay: TimeOfDay.morning,
  ),
]);
