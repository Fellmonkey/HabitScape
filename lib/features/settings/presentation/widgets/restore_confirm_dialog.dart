import 'package:material_ui/material_ui.dart';

import '../../../../core/keys.dart';
import '../../../../core/theme/app_theme.dart';

/// Asks the user to confirm replacing current data with the pre-import
/// snapshot. Returns true when the restore should proceed.
Future<bool?> showRestoreConfirmDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Theme.of(ctx).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.borderL),
      title: const Text('Восстановить снимок?'),
      content: const Text(
        'Текущие данные будут заменены снимком, сохранённым автоматически '
        'перед последним импортом. Продолжить?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Отмена'),
        ),
        TextButton(
          key: K.restoreConfirmButton,
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Восстановить'),
        ),
      ],
    ),
  );
}
