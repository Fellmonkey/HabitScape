import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/database/database_provider.dart';
import 'core/debug/debug_menu_overlay.dart';
import 'core/router/app_router.dart';
import 'core/settings/app_startup.dart';
import 'core/settings/diagnostics_log.dart';
import 'core/settings/text_scale.dart';
import 'core/settings/theme_mode.dart';
import 'core/startup/startup_gate.dart';
import 'core/theme/app_theme.dart';
import 'features/reminders/presentation/widgets/reminder_gate.dart';

void main() {
  DiagnosticsLog? diagnosticsLog;

  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      final diagnostics = DiagnosticsLog(await SharedPreferences.getInstance());
      diagnosticsLog = diagnostics;

      final previousFlutterError = FlutterError.onError;
      FlutterError.onError = (details) {
        _recordSafely(
          diagnostics,
          'flutter_error',
          details.exception,
          details.stack,
        );
        if (previousFlutterError != null) {
          previousFlutterError(details);
        } else {
          FlutterError.presentError(details);
        }
      };

      final previousPlatformOnError = PlatformDispatcher.instance.onError;
      PlatformDispatcher.instance.onError = (error, stack) {
        _recordSafely(diagnostics, 'platform_error', error, stack);
        return previousPlatformOnError?.call(error, stack) ?? false;
      };

      final container = ProviderContainer(
        overrides: [diagnosticsLogProvider.overrideWithValue(diagnostics)],
      );
      // Both cold-start side effects begin before the first frame. On web, the
      // Drift future is what downloads/compiles sqlite3.wasm and spawns the
      // worker; overlapping it with preferences avoids paying twice in sequence.
      // Created inside the zone so uncaught startup errors are recorded too.
      final startup = Future.wait<void>([
        container.read(appStartupProvider.future),
        container.read(databaseReadyProvider.future),
      ]);

      runApp(
        UncontrolledProviderScope(
          container: container,
          child: StartupGate(startup: startup, child: const RythmApp()),
        ),
      );
    },
    (error, stack) {
      _recordSafely(diagnosticsLog, 'zone_error', error, stack);
      if (kDebugMode) {
        debugPrint('Uncaught zone error: $error\n$stack');
      }
    },
  );
}

/// Fire-and-forget diagnostics recording from error handlers: a failure to
/// record must never replace the error being handled.
void _recordSafely(
  DiagnosticsLog? diagnostics,
  String source,
  Object error,
  StackTrace? stack,
) {
  if (diagnostics == null) return;
  try {
    diagnostics.record(source, error, stack).catchError((Object _) {});
  } catch (_) {
    // Swallow: reporting the failure would only add a second error.
  }
}

class RythmApp extends ConsumerWidget {
  const RythmApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final textScale = ref.watch(textScaleProvider);
    return ReminderGate(
      child: MaterialApp.router(
        title: 'HabitScape',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        routerConfig: appRouter,
        builder: (context, child) {
          Widget? result = child ?? const SizedBox.shrink();
          // In-app text scale overrides the system scale when set.
          if (textScale != TextScaleOption.system) {
            result = MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale.factor)),
              child: result,
            );
          }
          if (kDebugMode) {
            result = DebugMenuOverlay(child: result);
          }
          return result;
        },
      ),
    );
  }
}
