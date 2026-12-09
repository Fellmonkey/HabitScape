import 'package:material_ui/material_ui.dart';

import '../../core/settings/diagnostics_log.dart';

/// The one place that turns a failed command into user-visible feedback.
/// Commands keep their own rollback logic; widgets call this instead of
/// swallowing errors with an empty `catch (_)`.
void showErrorSnackBar(
  BuildContext context,
  Object error, {
  String prefix = 'Ошибка',
  DiagnosticsLog? diagnostics,
  String source = 'snackbar',
}) {
  // Recording is best-effort diagnostics: never let it break (or delay) the
  // user-visible feedback, and never surface its failure as a new error.
  if (diagnostics != null) {
    try {
      diagnostics.record(source, error).catchError((Object _) {});
    } catch (_) {
      // Swallow: the snackbar below is the feedback that matters.
    }
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content: Text('$prefix: $error')));
}
