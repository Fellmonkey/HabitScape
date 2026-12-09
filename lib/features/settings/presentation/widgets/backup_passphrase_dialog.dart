import 'package:material_ui/material_ui.dart';

import '../../../../core/keys.dart';
import '../../../../core/theme/app_theme.dart';

/// Asks for a backup passphrase.
///
/// Create mode ([confirmPassphrase] = true, used before an encrypted
/// export) shows two fields with validation — at least 8 characters and
/// both entries equal — plus an explicit «Без шифрования» action that
/// returns an empty string (export plaintext instead).
/// Unlock mode (one field) is used before importing an encrypted backup.
///
/// Returns the entered passphrase, `''` for "no encryption", or null when
/// the dialog is dismissed.
Future<String?> showBackupPassphraseDialog(
  BuildContext context, {
  required bool confirmPassphrase,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) =>
        _BackupPassphraseDialog(confirmPassphrase: confirmPassphrase),
  );
}

class _BackupPassphraseDialog extends StatefulWidget {
  const _BackupPassphraseDialog({required this.confirmPassphrase});

  final bool confirmPassphrase;

  @override
  State<_BackupPassphraseDialog> createState() =>
      _BackupPassphraseDialogState();
}

class _BackupPassphraseDialogState extends State<_BackupPassphraseDialog> {
  final _passphraseController = TextEditingController();
  final _confirmController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _passphraseController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _submit() {
    final passphrase = _passphraseController.text;
    if (widget.confirmPassphrase) {
      if (passphrase.length < 8) {
        setState(() => _error = 'Пароль должен быть не короче 8 символов');
        return;
      }
      if (_confirmController.text != passphrase) {
        setState(() => _error = 'Пароли не совпадают');
        return;
      }
    } else if (passphrase.isEmpty) {
      setState(() => _error = 'Введите пароль');
      return;
    }
    Navigator.pop(context, passphrase);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      backgroundColor: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.borderL),
      title: Text(
        widget.confirmPassphrase
            ? 'Пароль для резервной копии'
            : 'Введите пароль',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.confirmPassphrase
                ? 'Этот пароль защитит файл резервной копии. '
                      'Без него копию восстановить будет нельзя — запиши его заранее.'
                : 'Файл зашифрован. Введи пароль, который задавали при экспорте.',
          ),
          const SizedBox(height: 16),
          TextField(
            key: K.backupPassphraseField,
            controller: _passphraseController,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Пароль'),
            onSubmitted: (_) => _submit(),
          ),
          if (widget.confirmPassphrase) ...[
            const SizedBox(height: 12),
            TextField(
              key: K.backupPassphraseConfirmField,
              controller: _confirmController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Повторите пароль'),
              onSubmitted: (_) => _submit(),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ),
      actions: [
        if (widget.confirmPassphrase)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Без шифрования'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        TextButton(
          key: K.backupPassphraseConfirm,
          onPressed: _submit,
          child: Text(widget.confirmPassphrase ? 'Зашифровать' : 'Продолжить'),
        ),
      ],
    );
  }
}
