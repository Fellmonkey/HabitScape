import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/keys.dart';
import 'package:habitscape/features/settings/presentation/widgets/backup_passphrase_dialog.dart';
import 'package:material_ui/material_ui.dart';

class _PassphraseHost extends StatelessWidget {
  const _PassphraseHost({
    required this.confirmPassphrase,
    required this.onResult,
  });

  final bool confirmPassphrase;
  final ValueChanged<Future<String?>> onResult;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: TextButton(
              key: const Key('open_passphrase_dialog'),
              onPressed: () => onResult(
                showBackupPassphraseDialog(
                  ctx,
                  confirmPassphrase: confirmPassphrase,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
  }
}

Future<Future<String?>> _openDialog(
  WidgetTester tester, {
  required bool confirmPassphrase,
}) async {
  Future<String?>? result;
  await tester.pumpWidget(
    _PassphraseHost(
      confirmPassphrase: confirmPassphrase,
      onResult: (future) => result = future,
    ),
  );
  await tester.tap(find.byKey(const Key('open_passphrase_dialog')));
  await tester.pumpAndSettle();
  return result!;
}

void main() {
  testWidgets('create mode: mismatch blocks and keeps the dialog open', (
    tester,
  ) async {
    final result = await _openDialog(tester, confirmPassphrase: true);

    expect(find.byKey(K.backupPassphraseField), findsOneWidget);
    expect(find.byKey(K.backupPassphraseConfirmField), findsOneWidget);

    await tester.enterText(
      find.byKey(K.backupPassphraseField),
      'long-passphrase',
    );
    await tester.enterText(
      find.byKey(K.backupPassphraseConfirmField),
      'different-passphrase',
    );
    await tester.tap(find.byKey(K.backupPassphraseConfirm));
    await tester.pumpAndSettle();

    // Still open, with the mismatch error visible.
    expect(find.byKey(K.backupPassphraseField), findsOneWidget);
    expect(find.text('Пароли не совпадают'), findsOneWidget);

    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  });

  testWidgets('create mode: short passphrase is rejected', (tester) async {
    final result = await _openDialog(tester, confirmPassphrase: true);

    await tester.enterText(find.byKey(K.backupPassphraseField), 'short');
    await tester.enterText(find.byKey(K.backupPassphraseConfirmField), 'short');
    await tester.tap(find.byKey(K.backupPassphraseConfirm));
    await tester.pumpAndSettle();

    expect(
      find.text('Пароль должен быть не короче 8 символов'),
      findsOneWidget,
    );

    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  });

  testWidgets('create mode: matching passphrase is returned', (tester) async {
    final result = await _openDialog(tester, confirmPassphrase: true);

    await tester.enterText(
      find.byKey(K.backupPassphraseField),
      'long-passphrase',
    );
    await tester.enterText(
      find.byKey(K.backupPassphraseConfirmField),
      'long-passphrase',
    );
    await tester.tap(find.byKey(K.backupPassphraseConfirm));
    await tester.pumpAndSettle();

    expect(await result, 'long-passphrase');
  });

  testWidgets('create mode: «Без шифрования» returns an empty string', (
    tester,
  ) async {
    final result = await _openDialog(tester, confirmPassphrase: true);

    await tester.tap(find.text('Без шифрования'));
    await tester.pumpAndSettle();

    expect(await result, '');
  });

  testWidgets('unlock mode: single field, returns the passphrase', (
    tester,
  ) async {
    final result = await _openDialog(tester, confirmPassphrase: false);

    expect(find.byKey(K.backupPassphraseField), findsOneWidget);
    expect(find.byKey(K.backupPassphraseConfirmField), findsNothing);
    expect(find.text('Без шифрования'), findsNothing);

    await tester.enterText(
      find.byKey(K.backupPassphraseField),
      'unlock-passphrase',
    );
    await tester.tap(find.byKey(K.backupPassphraseConfirm));
    await tester.pumpAndSettle();

    expect(await result, 'unlock-passphrase');
  });
}
