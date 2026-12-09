import 'package:material_ui/material_ui.dart';

import '../../../../core/keys.dart';
import '../../../../core/theme/app_theme.dart';

/// Asks the user to confirm erasing everything, snapshot included.
/// Returns true when the erase should proceed.
Future<bool?> showEraseConfirmDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Theme.of(ctx).colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.borderL),
      title: const Text('Стереть все данные?'),
      content: const Text(
        'Все привычки, история и прочие данные будут удалены безвозвратно. '
        'Снимок восстановления перед импортом тоже будет удалён. '
        'Это действие нельзя отменить. Продолжить?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Отмена'),
        ),
        TextButton(
          key: K.eraseConfirmButton,
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(ctx).colorScheme.error,
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Стереть всё'),
        ),
      ],
    ),
  );
}
