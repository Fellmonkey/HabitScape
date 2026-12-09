import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/settings/diagnostics_log.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DiagnosticsLog log;
  late int tick;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tick = 0;
    log = DiagnosticsLog(
      prefs,
      clock: () => DateTime.utc(2026, 6, 15, 12).add(Duration(seconds: tick++)),
    );
  });

  test('records entries in order with source, message and stack', () async {
    await log.record('first', Exception('boom'), StackTrace.current);
    await log.record('second', 'plain failure');

    final entries = log.entries();
    expect(entries, hasLength(2));
    expect(entries[0].source, 'first');
    expect(entries[0].message, contains('boom'));
    expect(entries[0].stack, isNotEmpty);
    expect(entries[1].source, 'second');
    expect(entries[1].message, 'plain failure');
    expect(entries[1].stack, '');
    expect(entries[0].ts.isBefore(entries[1].ts), isTrue);
  });

  test('persists as pure JSON under the versioned key', () async {
    await log.record('src', Exception('made it'));

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(DiagnosticsLog.key);
    expect(raw, isNotNull);
    final decoded = jsonDecode(raw!) as List<dynamic>;
    expect(decoded, hasLength(1));
    final entry = decoded.single as Map<String, dynamic>;
    expect(entry.keys, containsAll(['ts', 'source', 'message', 'stack']));
    expect(entry['source'], 'src');

    // A fresh store over the same prefs sees the same entries.
    final reopened = DiagnosticsLog(prefs);
    expect(reopened.entries().single.message, contains('made it'));
  });

  test('ring buffer evicts the oldest entries beyond the cap', () async {
    for (var i = 0; i < DiagnosticsLog.maxEntries + 25; i++) {
      await log.record('bulk', 'error-$i');
    }

    final entries = log.entries();
    expect(entries, hasLength(DiagnosticsLog.maxEntries));
    expect(entries.first.message, 'error-25');
    expect(entries.last.message, 'error-${DiagnosticsLog.maxEntries + 24}');
  });

  test('truncates message and stack to their caps', () async {
    await log.record(
      'src',
      'x' * (DiagnosticsLog.maxMessageLength + 100),
      StackTrace.fromString('y' * (DiagnosticsLog.maxStackLength + 100)),
    );

    final entry = log.entries().single;
    expect(entry.message, hasLength(DiagnosticsLog.maxMessageLength));
    expect(entry.stack, hasLength(DiagnosticsLog.maxStackLength));
  });

  test('clear empties the log and storage', () async {
    await log.record('src', Exception('gone'));
    await log.clear();

    expect(log.entries(), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(DiagnosticsLog.key), isNull);
  });

  test('corrupt storage reads as an empty log', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(DiagnosticsLog.key, 'not json {');
    expect(DiagnosticsLog(prefs).entries(), isEmpty);
  });
}
