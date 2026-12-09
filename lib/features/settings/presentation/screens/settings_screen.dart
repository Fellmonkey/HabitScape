import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/config/app_constants.dart';
import '../../../../core/keys.dart';
import '../../../../core/settings/diagnostics_log.dart';
import '../../../../core/settings/haptics.dart';
import '../../../../domain/use_cases/backup_flow.dart';
import '../../../../features/capsule/providers/letter_providers.dart';
import '../../../../features/onboarding/presentation/app_tours.dart';
import '../../../../features/onboarding/presentation/feature_intro_trigger.dart';
import '../../../../features/onboarding/presentation/hint_tour.dart';
import '../../../../features/onboarding/providers/onboarding_actions.dart';
import '../../../../shared/widgets/app_section_header.dart';
import '../../../../shared/widgets/error_feedback.dart';
import '../../providers/settings_providers.dart';
import '../widgets/about_card.dart';
import '../widgets/backup_passphrase_dialog.dart';
import '../widgets/erase_confirm_dialog.dart';
import '../widgets/haptics_tile.dart';
import '../widgets/import_confirm_dialog.dart';
import '../widgets/last_backup_card.dart';
import '../widgets/notifications_tile.dart';
import '../widgets/restore_confirm_dialog.dart';
import '../widgets/settings_tiles.dart';
import '../widgets/text_scale_tile.dart';
import '../widgets/theme_tile.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with OnboardingTourMixin<SettingsScreen> {
  @override
  String get tourScope => AppTourIds.settings;

  @override
  Widget build(BuildContext context) {
    // The settings entry for capsules gets its own intro once the user has
    // actually opened a letter (the feature surfaced on the Greenhouse first).
    final openedAnyCapsule =
        ref.watch(capsuleFeedProvider).value?.opened.isNotEmpty ?? false;
    final snapshotAt = ref.watch(preImportSnapshotProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          // ── Backup section ──────────────────────────────────────
          AppSectionHeader(title: 'Резервное копирование'),
          const SizedBox(height: 8),
          // The export suggestion appears only once the user has data worth
          // saving (4+ days — one day after the echo intro, so the two
          // spotlights never land on the same day).
          FeatureIntroTrigger(
            targetId: 'settings-export',
            hintKey: 'settings-export',
            minDays: 4,
            title: 'Экспорт данных',
            description: 'Твои данные живут только на устройстве. Советуем сохранять резервную копию в файл — хотя бы раз в месяц.',
            child: tourTarget(
              AppHintIds.settingsExport,
              SettingsTile(
                key: K.settingsExport,
                icon: Icons.upload_file,
                title: 'Экспорт данных',
                subtitle: 'Сохранить все привычки в файл',
                onTap: () => _exportBackup(context, ref),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SettingsTile(
            key: K.settingsImport,
            icon: Icons.download,
            title: 'Импорт данных',
            subtitle: 'Восстановить из файла (заменит текущие данные)',
            onTap: () => _importBackup(context, ref),
          ),
          const SizedBox(height: 8),
          SettingsTile(
            key: K.settingsCsvExport,
            icon: Icons.description_outlined,
            title: 'Экспорт истории (CSV)',
            subtitle: 'Скачать журнал привычек в CSV',
            onTap: () => _exportCsv(context, ref),
          ),

          const SizedBox(height: 16),

          // ── Archive section ─────────────────────────────────────
          LastBackupCard(),

          // The snapshot restore only exists once an import has actually
          // taken a snapshot of the replaced data.
          if (snapshotAt != null) ...[
            const SizedBox(height: 8),
            SettingsTile(
              key: K.settingsRestoreSnapshot,
              icon: Icons.history_outlined,
              title: 'Восстановить снимок',
              subtitle: 'Вернуть данные перед последним импортом',
              onTap: () => _restoreSnapshot(context, ref),
            ),
          ],

          AppSectionHeader(title: 'Архив'),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.inventory_2_outlined,
            title: 'Архивные привычки',
            subtitle: 'Просмотр и восстановление архивированных привычек',
            onTap: () => context.push('/archive'),
          ),
          const SizedBox(height: 8),
          FeatureIntroTrigger(
            targetId: 'capsules-settings-entry',
            hintKey: 'capsules-settings-entry',
            minDays: 30,
            enabled: openedAnyCapsule,
            title: 'Капсулы времени',
            description: 'Ты уже открывал письма из прошлого — здесь быстрый вход к ним.',
            child: tourTarget(
              'capsules-settings-entry',
              SettingsTile(
                key: K.capsulesSettingsEntry,
                icon: Icons.markunread_mailbox_outlined,
                title: 'Капсулы времени',
                subtitle: 'Письма себе в будущее',
                onTap: () => context.push('/capsules'),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // ── Appearance section ─────────────────────────────────
          AppSectionHeader(title: 'Внешний вид'),
          const SizedBox(height: 8),
          ThemeTile(),
          const SizedBox(height: 8),
          TextScaleTile(),

          const SizedBox(height: 16),

          // ── Experience section ───────────────────────────────────
          AppSectionHeader(title: 'Ощущения'),
          const SizedBox(height: 8),
          // Haptics exist only on native builds — on web explain why the
          // tile is absent instead of letting the section disappear silently.
          if (kIsWeb) ...[
            SettingsTile(
              icon: Icons.vibration_rounded,
              title: 'Вибрация',
              subtitle: 'Недоступна в браузере — есть в мобильном приложении.',
            ),
            const SizedBox(height: 8),
            SettingsTile(
              key: K.settingsInstallPwa,
              icon: Icons.install_desktop_rounded,
              title: 'Установить как приложение',
              subtitle: 'Полноэкранный режим и иконка на рабочем столе — как нативное приложение.',
              onTap: () => _showSnackBar(
                context,
                'В Chrome: меню ⋮ → «Установить приложение». В Safari: Поделиться → «На экран “Домой”».',
              ),
            ),
            const SizedBox(height: 8),
          ] else ...[
            HapticsTile(),
            const SizedBox(height: 8),
          ],
          SettingsTile(
            key: K.settingsShowHints,
            icon: Icons.tips_and_updates_outlined,
            title: 'Показать подсказки снова',
            subtitle: 'Показывать обучающие подсказки при открытии экранов',
            onTap: () => _resetOnboarding(ref),
          ),

          const SizedBox(height: 16),

          // ── Reminders section ────────────────────────────────────
          // Local notifications exist only on native builds — on web show an
          // honest explanation instead of hiding the section entirely.
          AppSectionHeader(title: 'Напоминания'),
          const SizedBox(height: 8),
          if (kIsWeb) ...[
            SettingsTile(
              icon: Icons.notifications_none_rounded,
              title: 'Напоминания',
              subtitle: 'Локальные уведомления доступны в мобильном приложении. На Web установите PWA для полноэкранного режима.',
            ),
          ] else ...[
            const NotificationsTile(),
          ],
          const SizedBox(height: 16),

          // ── Data section ────────────────────────────────────────
          AppSectionHeader(title: 'Данные'),
          const SizedBox(height: 8),
          SettingsTile(
            key: K.settingsEraseAll,
            icon: Icons.delete_forever_outlined,
            iconColor: Theme.of(context).colorScheme.error,
            title: 'Стереть все данные',
            subtitle: 'Удалить все данные и снимок восстановления',
            onTap: () => _eraseAllData(context, ref),
          ),

          const SizedBox(height: 16),

          // ── About section ───────────────────────────────────────
          AppSectionHeader(title: 'О приложении'),
          const SizedBox(height: 8),
          SettingsTile(
            key: K.settingsDiagnosticsExport,
            icon: Icons.bug_report_outlined,
            title: 'Журнал ошибок',
            subtitle: 'Экспорт диагностики для отчёта об ошибке (без данных привычек)',
            onTap: () => _exportDiagnostics(context, ref),
          ),
          const SizedBox(height: 8),
          AboutCard(
            onOpenSource: () => _openSource(context),
            onOpenChangelog: () => context.push('/changelog'),
          ),

          const SizedBox(height: 32),
        ],
      ),
    );
  }

  // ── Export backup ─────────────────────────────────────────────

  Future<void> _exportBackup(BuildContext context, WidgetRef ref) async {
    // Null = dialog dismissed (abort); '' = user chose «Без шифрования».
    final passphrase = await showBackupPassphraseDialog(
      context,
      confirmPassphrase: true,
    );
    if (passphrase == null || !context.mounted) return;

    final outcome = await ref
        .read(backupActionsProvider.notifier)
        .export(passphrase: passphrase);
    if (!context.mounted) return;

    switch (outcome) {
      case BackupExported():
        Haptics.medium(ref.read(hapticsEnabledProvider));
      case BackupExportFailed(:final error):
        _showSnackBar(context, 'Ошибка экспорта: $error');
    }
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    final outcome = await ref.read(backupActionsProvider.notifier).exportCsv();
    if (!context.mounted) return;

    switch (outcome) {
      case BackupExported():
        Haptics.medium(ref.read(hapticsEnabledProvider));
      case BackupExportFailed(:final error):
        _showSnackBar(context, 'Ошибка экспорта: $error');
    }
  }

  // ── Import backup ─────────────────────────────────────────────

  Future<void> _importBackup(BuildContext context, WidgetRef ref) async {
    final confirmed = await showImportConfirmDialog(context);
    if (confirmed != true || !context.mounted) return;

    final actions = ref.read(backupActionsProvider.notifier);
    final pick = await actions.pickBackup();
    if (!context.mounted) return;

    final bytes = switch (pick) {
      BackupPickCancelled() => null,
      BackupPickUnreadable() => null,
      BackupPickReady(:final bytes) => bytes,
    };
    if (pick is BackupPickUnreadable) {
      _showSnackBar(context, 'Не удалось прочитать файл');
      return;
    }
    if (bytes == null) return;

    // Encrypted backups need their passphrase before the import starts.
    String? passphrase;
    if (isEncryptedBackup(bytes)) {
      passphrase = await showBackupPassphraseDialog(
        context,
        confirmPassphrase: false,
      );
      if (passphrase == null || !context.mounted) return;
    }

    final outcome = await actions.importPicked(bytes, passphrase: passphrase);
    if (!context.mounted) return;

    switch (outcome) {
      case BackupImported(:final habitCount):
        Haptics.medium(ref.read(hapticsEnabledProvider));
        _showSnackBar(context, 'Импортировано привычек: $habitCount');
      case BackupImportCancelled():
        break;
      case BackupImportUnreadable():
        _showSnackBar(context, 'Не удалось прочитать файл');
      case BackupImportWrongPassphrase():
        _showSnackBar(context, 'Неверный пароль — импорт отменён');
      case BackupImportFailed(:final error):
        _showSnackBar(context, 'Ошибка импорта: $error');
    }
  }

  Future<void> _restoreSnapshot(BuildContext context, WidgetRef ref) async {
    final confirmed = await showRestoreConfirmDialog(context);
    if (confirmed != true || !context.mounted) return;

    final outcome = await ref
        .read(backupActionsProvider.notifier)
        .restoreSnapshot();
    if (!context.mounted) return;

    switch (outcome) {
      case BackupImported(:final habitCount):
        Haptics.medium(ref.read(hapticsEnabledProvider));
        _showSnackBar(context, 'Восстановлено привычек: $habitCount');
      case BackupImportWrongPassphrase():
        _showSnackBar(context, 'Неверный пароль — импорт отменён');
      case BackupImportFailed(:final error):
        _showSnackBar(context, 'Ошибка восстановления: $error');
      case BackupImportCancelled():
      case BackupImportUnreadable():
        break;
    }
  }

  Future<void> _eraseAllData(BuildContext context, WidgetRef ref) async {
    final confirmed = await showEraseConfirmDialog(context);
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(backupActionsProvider.notifier).eraseAllData();
    } catch (error) {
      if (context.mounted) {
        _showSnackBar(context, 'Ошибка удаления: $error');
      }
      return;
    }
    if (!context.mounted) return;
    _showSnackBar(context, 'Все данные удалены');
  }

  Future<void> _resetOnboarding(WidgetRef ref) async {
    await ref.read(onboardingActionsProvider.notifier).resetAllHints();
    if (mounted) {
      _showSnackBar(context, 'Подсказки появятся снова при открытии экранов');
    }
  }

  Future<void> _openSource(BuildContext context) async {
    try {
      final opened = await ref
          .read(externalLinkLauncherProvider)
          .open(AppConstants.projectUrl);
      if (!opened && context.mounted) {
        _showSnackBar(context, 'Не удалось открыть ссылку');
      }
    } catch (error) {
      if (context.mounted) {
        showErrorSnackBar(
          context,
          error,
          prefix: 'Не удалось открыть ссылку',
          diagnostics: ref.read(diagnosticsLogProvider),
          source: 'settings_open_link',
        );
      }
    }
  }

  Future<void> _exportDiagnostics(BuildContext context, WidgetRef ref) async {
    final log = ref.read(diagnosticsLogProvider);
    if (log == null) {
      _showSnackBar(context, 'Диагностика недоступна');
      return;
    }
    final entries = log.entries();
    final body = StringBuffer()
      ..writeln('HabitScape diagnostics')
      ..writeln('version: ${AppConstants.appVersion}')
      ..writeln('platform: ${kIsWeb ? 'web' : defaultTargetPlatform.name}')
      ..writeln('entries: ${entries.length}')
      ..writeln();
    for (final entry in entries) {
      body
        ..writeln('[${entry.ts.toIso8601String()}] ${entry.source}')
        ..writeln(entry.message);
      if (entry.stack.isNotEmpty) body.writeln(entry.stack);
      body.writeln();
    }
    final text = body.toString();
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              utf8.encode(text),
              name: 'habitscape-diagnostics.txt',
              mimeType: 'text/plain',
            ),
          ],
        ),
      );
    } catch (_) {
      // No share sheet (some web/desktop contexts): clipboard still lets
      // the user paste the log into a bug report.
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        _showSnackBar(context, 'Диагностика скопирована в буфер обмена');
      }
    }
  }

  void _showSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
