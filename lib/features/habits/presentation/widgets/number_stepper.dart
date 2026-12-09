import 'package:material_ui/material_ui.dart' hide TimeOfDay;

/// − / + stepper with a centered label; clamps to [min]–[max]. The buttons
/// move [value] by [step] (default 1); the label always shows [value].
class NumberStepper extends StatelessWidget {
  const NumberStepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    super.key,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Уменьшить: $label',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: value > min
                ? () {
                    final next = value - step;
                    onChanged(next < min ? min : next);
                  }
                : null,
          ),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          IconButton(
            tooltip: 'Увеличить: $label',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: value < max
                ? () {
                    final next = value + step;
                    onChanged(next > max ? max : next);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
