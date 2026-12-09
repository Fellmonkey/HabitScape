import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One recorded diagnostic entry: when it happened, where it came from, and
/// the (truncated) error + stack text. Serialized as pure JSON so it can be
/// exported verbatim for a diagnostics bundle.
class DiagnosticEntry {
  const DiagnosticEntry({
    required this.ts,
    required this.source,
    required this.message,
    this.stack = '',
  });

  final DateTime ts;
  final String source;
  final String message;
  final String stack;

  Map<String, Object?> toJson() => {
    'ts': ts.toUtc().toIso8601String(),
    'source': source,
    'message': message,
    'stack': stack,
  };

  factory DiagnosticEntry.fromJson(Map<String, dynamic> json) {
    final rawTs = json['ts'];
    final ts = switch (rawTs) {
      int() => DateTime.fromMillisecondsSinceEpoch(rawTs, isUtc: true),
      String() =>
        DateTime.tryParse(rawTs) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      _ => DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    };
    return DiagnosticEntry(
      ts: ts,
      source: json['source']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      stack: json['stack']?.toString() ?? '',
    );
  }
}

/// Ring-buffer diagnostics store persisted in SharedPreferences as a JSON
/// list under [key]. Mirrors the injected-prefs pattern of
/// `PrefsBackupStatusStore`: construct with an already-loaded
/// [SharedPreferences] and every read/write is synchronous JSON over that
/// instance (writes return futures only because the prefs API does).
class DiagnosticsLog {
  DiagnosticsLog(this._prefs, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const key = 'diagnostics_entries_v1';
  static const maxEntries = 200;
  static const maxMessageLength = 500;
  static const maxStackLength = 2000;

  final SharedPreferences _prefs;
  final DateTime Function() _clock;

  /// All recorded entries, oldest first. Corrupt or missing storage reads as
  /// an empty log rather than throwing into an error handler.
  List<DiagnosticEntry> entries() {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return List.unmodifiable([
        for (final item in decoded)
          if (item is Map<String, dynamic>) DiagnosticEntry.fromJson(item),
      ]);
    } catch (_) {
      return const [];
    }
  }

  /// Appends an entry, keeping only the newest [maxEntries] (oldest are
  /// evicted). [error] is stringified and truncated to [maxMessageLength]
  /// chars; [stack] to [maxStackLength].
  Future<void> record(String source, Object error, [StackTrace? stack]) async {
    final next = [
      ...entries(),
      DiagnosticEntry(
        ts: _clock().toUtc(),
        source: source,
        message: _truncate(error.toString(), maxMessageLength),
        stack: _truncate(stack?.toString() ?? '', maxStackLength),
      ),
    ];
    final trimmed = next.length > maxEntries
        ? next.sublist(next.length - maxEntries)
        : next;
    await _prefs.setString(
      key,
      jsonEncode([for (final entry in trimmed) entry.toJson()]),
    );
  }

  /// Drops every recorded entry.
  Future<void> clear() async {
    await _prefs.remove(key);
  }

  static String _truncate(String value, int maxLength) =>
      value.length <= maxLength ? value : value.substring(0, maxLength);
}

/// Process-wide diagnostics log, installed by `main` (which owns the
/// already-loaded SharedPreferences) via a `ProviderScope` override.
/// Null elsewhere — callers pass it to `showErrorSnackBar` optionally and
/// simply skip recording when it is absent (tests, previews).
final diagnosticsLogProvider = Provider<DiagnosticsLog?>((ref) => null);
