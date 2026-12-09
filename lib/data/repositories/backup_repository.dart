import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/database/app_database.dart';
import '../../core/database/daos/day_notes_dao.dart';
import '../../core/database/daos/habit_logs_dao.dart';
import '../../core/database/daos/habits_dao.dart';
import '../../core/database/daos/letters_dao.dart';
import '../../core/database/daos/monthly_goals_dao.dart';
import '../../core/database/daos/weekly_intentions_dao.dart';
import '../../core/database/database_reset.dart';
import '../../core/database/enums.dart';
import '../../core/settings/today.dart';
import '../../core/utils/date_helpers.dart';
import '../../domain/habit_log_csv.dart';
import '../../domain/models/entities.dart';
import '../../domain/use_cases/backup_flow.dart';
import '../services/backup_crypto.dart';

// Backup payload format version for forward compatibility.
// v2 adds the `letters` collection (time capsules).
// v3 adds quantified habits (target/step), manual sort order, per-habit
// exact reminder time and per-log value/note; the dead `category` key is
// no longer written (old files carrying it are tolerated on import).
// Encrypted exports wrap this payload in the v4 envelope (see
// `data/services/backup_crypto.dart`).
const backupVersion = 3;

/// Largest accepted import file. The whole payload is decoded in memory,
/// so anything bigger is rejected before decoding starts.
const _maxBackupBytes = 32 * 1024 * 1024;

/// Owns all backup persistence: encoding, the collection list, the old→new
/// habit-id map and the all-or-nothing import transaction.
///
/// Sits at the persistence seam: it owns encoding, the collection list, the
/// old→new habit-id map, and the all-or-nothing import transaction. Callers
/// only choose a file and report the result.
class BackupRepository implements BackupPort {
  BackupRepository(this._db, {Clock? clock, BackupCrypto? crypto})
    : _clock = clock ?? const SystemClock(),
      _crypto = crypto ?? BackupCrypto();

  final AppDatabase _db;

  /// The clock seam — used for export/import timestamps so tests can pin
  /// them instead of silently using the wall clock.
  final Clock _clock;

  final BackupCrypto _crypto;

  HabitsDao get _habitsDao => _db.habitsDao;
  HabitLogsDao get _habitLogsDao => _db.habitLogsDao;
  DayNotesDao get _dayNotesDao => _db.dayNotesDao;
  MonthlyGoalsDao get _monthlyGoalsDao => _db.monthlyGoalsDao;
  LettersDao get _lettersDao => _db.lettersDao;
  WeeklyIntentionsDao get _weeklyIntentionsDao => _db.weeklyIntentionsDao;

  /// The whole database as a backup payload map (plaintext, v3).
  Future<Map<String, dynamic>> _exportPayloadMap() async {
    final habits = await _habitsDao.getAllHabits();
    final logs = await _habitLogsDao.getAllLogs();
    final notes = await _dayNotesDao.getAllNotes();
    final goals = await _monthlyGoalsDao.getAllGoals();
    final letters = await _lettersDao.getAllLetters();
    final intentions = await _weeklyIntentionsDao.getAllIntentions();

    return {
      'version': backupVersion,
      'exportedAt': _clock.now().toIso8601String(),
      'habits': habits.map(_habitToMap).toList(),
      'habitLogs': logs.map(_logToMap).toList(),
      'dayNotes': notes.map(_noteToMap).toList(),
      'monthlyGoals': goals.map(_goalToMap).toList(),
      'letters': letters.map(_letterToMap).toList(),
      'weeklyIntentions': intentions.map(_intentionToMap).toList(),
    };
  }

  /// Exports the entire database as UTF-8 encoded JSON bytes. With a
  /// non-empty [passphrase] the payload is wrapped in the v4 encrypted
  /// envelope instead; the caller picks the file name for each shape.
  @override
  Future<Uint8List> exportBackup({String? passphrase}) async {
    final payloadBytes = Uint8List.fromList(
      utf8.encode(jsonEncode(await _exportPayloadMap())),
    );
    if (passphrase == null || passphrase.isEmpty) return payloadBytes;
    final envelope = await _crypto.encrypt(payloadBytes, passphrase);
    return Uint8List.fromList(utf8.encode(jsonEncode(envelope.toJson())));
  }

  /// Imports a full backup from UTF-8 bytes, replacing all existing data in a
  /// single transaction. Returns the number of habits imported.
  ///
  /// Decoding (including decryption) happens before anything is mutated.
  /// When the current database holds data, its payload is kept as the
  /// pre-import snapshot; the snapshot is only stored once the replace has
  /// succeeded, so a failed import leaves any prior snapshot untouched.
  @override
  Future<int> importBackup(Uint8List bytes, {String? passphrase}) async {
    if (bytes.length > _maxBackupBytes) {
      throw FormatException(
        'Backup file is too large (${bytes.length} bytes, '
        'max $_maxBackupBytes)',
      );
    }
    final data = await _decode(bytes, passphrase: passphrase);

    final currentPayload = await _exportPayloadMap();
    final hasCurrentData = _collectionKeys.any(
      (key) => (currentPayload[key] as List).isNotEmpty,
    );

    final count = await DatabaseReset(_db)
        .replaceWith(() => _writePayload(data));

    if (hasCurrentData) {
      await _db.backupSnapshotsDao.replaceLatest(
        createdAt: _clock.now().unixSeconds,
        payload: Uint8List.fromList(utf8.encode(jsonEncode(currentPayload))),
      );
    }
    return count;
  }

  /// Restores the pre-import snapshot without taking a new one (restoring
  /// must not overwrite the snapshot it just consumed). Throws [StateError]
  /// when no snapshot exists.
  @override
  Future<int> restoreLatestSnapshot() async {
    final snapshot = await _db.backupSnapshotsDao.getLatest();
    if (snapshot == null) {
      throw StateError('No backup snapshot available');
    }
    final decoded = jsonDecode(utf8.decode(snapshot.payload));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup snapshot root must be a JSON object');
    }
    _checkPayloadVersion(decoded);
    return DatabaseReset(_db).replaceWith(() => _writePayload(decoded));
  }

  @override
  Future<DateTime?> latestSnapshotAt() async {
    final createdAt = await _db.backupSnapshotsDao.getLatestCreatedAt();
    return createdAt == null ? null : dateFromUnix(createdAt);
  }

  /// Erases every collection and the pre-import snapshot in one transaction.
  @override
  Future<void> eraseAllData() {
    return _db.transaction(() async {
      await _db.backupSnapshotsDao.clear();
      await DatabaseReset(_db).clear();
    });
  }

  /// The habit journal as CSV bytes: UTF-8 BOM + [formatHabitLogCsv] text,
  /// so spreadsheet apps detect the encoding.
  @override
  Future<Uint8List> exportHabitLogsCsv() async {
    final habits = await _habitsDao.getAllHabits();
    final logs = await _habitLogsDao.getAllLogs();
    final csv = formatHabitLogCsv(habits, logs);
    return Uint8List.fromList(utf8.encode('\uFEFF$csv'));
  }

  static const _collectionKeys = [
    'habits',
    'habitLogs',
    'dayNotes',
    'monthlyGoals',
    'letters',
    'weeklyIntentions',
  ];

  /// Writes a decoded payload's collections. Call only inside a transaction
  /// (via `DatabaseReset.replaceWith`). Returns the habit count.
  Future<int> _writePayload(Map<String, dynamic> data) async {
    final habitsList = data['habits'] as List<dynamic>? ?? [];
    final logsList = data['habitLogs'] as List<dynamic>? ?? [];
    final notesList = data['dayNotes'] as List<dynamic>? ?? [];
    final goalsList = data['monthlyGoals'] as List<dynamic>? ?? [];
    final lettersList = data['letters'] as List<dynamic>? ?? [];
    final intentionsList = data['weeklyIntentions'] as List<dynamic>? ?? [];

    final habitIdMap = <int, int>{};
    for (var i = 0; i < habitsList.length; i++) {
      final map = habitsList[i] as Map<String, dynamic>;
      final oldId = map['id'] as int? ?? i + 1;
      final newId = await _habitsDao.insertHabit(
        HabitsCompanion(
          name: Value(map['name'] as String),
          icon: Value(
            map['icon'] as String? ??
                map['seedArchetype'] as String? ??
                'check',
          ),
          frequencyType: Value(map['frequencyType'] as String? ?? 'daily'),
          frequencyValue: Value(map['frequencyValue'] as String? ?? '{}'),
          timeOfDay: Value(map['timeOfDay'] as String? ?? 'anytime'),
          isFocus: Value(map['isFocus'] as bool? ?? false),
          isArchived: Value(map['isArchived'] as bool? ?? false),
          createdAt: Value(map['createdAt'] as int),
          targetValue: Value(map['targetValue'] as int?),
          targetUnit: Value(map['targetUnit'] as String?),
          stepValue: Value(map['stepValue'] as int? ?? 1),
          // Old backups carry no sortOrder: the loop index preserves the
          // exported order sequentially.
          sortOrder: Value(map['sortOrder'] as int? ?? i),
          reminderMinutes: Value(map['reminderMinutes'] as int?),
        ),
      );
      habitIdMap[oldId] = newId;
    }

    for (final l in logsList) {
      final map = l as Map<String, dynamic>;
      final oldHabitId = map['habitId'] as int;
      final newHabitId = habitIdMap[oldHabitId];
      if (newHabitId == null) {
        throw FormatException(
          'Backup log references unknown habit $oldHabitId',
        );
      }
      await _habitLogsDao.upsertLog(
        HabitLogsCompanion(
          habitId: Value(newHabitId),
          date: Value(map['date'] as int),
          status: Value(
            LogStatus.fromString(map['status'] as String? ?? 'pending'),
          ),
          loggedHour: Value(map['loggedHour'] as int?),
          loggedValue: Value(map['loggedValue'] as int?),
          note: Value(map['note'] as String?),
        ),
      );
    }

    for (final n in notesList) {
      final map = n as Map<String, dynamic>;
      await _dayNotesDao.upsertNote(
        map['date'] as int,
        moment: map['moment'] as String?,
        mood: map['mood'] == null
            ? null
            : DayMood.fromString(map['mood'] as String),
        timeQuality: map['timeQuality'] as int?,
      );
    }

    // Import monthly goals; the fresh id lets us set done on the same row.
    for (final g in goalsList) {
      final map = g as Map<String, dynamic>;
      final id = await _monthlyGoalsDao.addGoal(
        map['month'] as int,
        map['title'] as String,
      );
      if (map['isDone'] == true) {
        await _monthlyGoalsDao.setGoalDone(id, isDone: true);
      }
    }

    // Import capsules, preserving their open state and dates.
    for (final l in lettersList) {
      final map = l as Map<String, dynamic>;
      final id = await _lettersDao.addLetter(
        deliverAt: map['deliverAt'] as int,
        body: map['body'] as String,
        createdAt:
            map['createdAt'] as int? ?? _clock.now().toMidnight.unixSeconds,
      );
      if (map['isOpened'] == true) {
        await _lettersDao.markOpened(
          id,
          map['openedAt'] as int? ?? _clock.now().toMidnight.unixSeconds,
        );
      }
      final reaction = map['reaction'] as String?;
      if (reaction != null) {
        await _lettersDao.setReaction(id, reaction);
      }
      final reply = map['reply'] as String?;
      if (reply != null) {
        await _lettersDao.setReply(id, reply);
      }
    }

    // Import weekly intentions.
    for (final i in intentionsList) {
      final map = i as Map<String, dynamic>;
      final intention = map['intention'] as String?;
      if (intention != null && intention.isNotEmpty) {
        await _weeklyIntentionsDao.setIntention(
          map['weekStart'] as int,
          intention,
        );
      }
    }

    return habitsList.length;
  }

  /// Decodes backup bytes into a payload map. Plaintext (v1–v3) is checked
  /// against [backupVersion]; an encrypted v4 envelope is decrypted with
  /// [passphrase] first (missing/wrong passphrase →
  /// [BackupDecryptException]), then its inner payload gets the same check.
  Future<Map<String, dynamic>> _decode(
    Uint8List bytes, {
    String? passphrase,
  }) async {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup root must be a JSON object');
    }

    if (decoded['encrypted'] == true) {
      if (passphrase == null || passphrase.isEmpty) {
        throw const BackupDecryptException('Не указан пароль');
      }
      final envelope = BackupEnvelope.fromJson(decoded);
      final plainBytes = await _crypto.decrypt(envelope, passphrase);
      final payload = jsonDecode(utf8.decode(plainBytes));
      if (payload is! Map<String, dynamic>) {
        throw const FormatException('Backup root must be a JSON object');
      }
      _checkPayloadVersion(payload);
      return payload;
    }

    _checkPayloadVersion(decoded);
    return decoded;
  }

  void _checkPayloadVersion(Map<String, dynamic> payload) {
    final version = payload['version'] as int? ?? 1;
    if (version > backupVersion) {
      throw FormatException(
        'Unsupported backup version: $version (max supported: $backupVersion)',
      );
    }
  }

  // ── Serialization helpers ────────────────────────────────────

  static Map<String, dynamic> _habitToMap(Habit h) => {
    'id': h.id,
    'name': h.name,
    'icon': h.icon,
    'frequencyType': h.frequencyType,
    'frequencyValue': h.frequencyValue,
    'timeOfDay': h.timeOfDay,
    'isFocus': h.isFocus,
    'isArchived': h.isArchived,
    'createdAt': h.createdAt,
    'targetValue': h.targetValue,
    'targetUnit': h.targetUnit,
    'stepValue': h.stepValue,
    'sortOrder': h.sortOrder,
    'reminderMinutes': h.reminderMinutes,
  };

  static Map<String, dynamic> _logToMap(HabitLog l) => {
    'id': l.id,
    'habitId': l.habitId,
    'date': l.date,
    'status': l.status.name,
    'loggedHour': l.loggedHour,
    'loggedValue': l.loggedValue,
    'note': l.note,
  };

  static Map<String, dynamic> _noteToMap(DayNote n) => {
    'date': n.date,
    'moment': n.moment,
    'mood': n.mood?.name,
    'timeQuality': n.timeQuality,
  };

  static Map<String, dynamic> _goalToMap(MonthlyGoal g) => {
    'month': g.month,
    'title': g.title,
    'isDone': g.isDone,
  };

  static Map<String, dynamic> _intentionToMap(WeeklyIntention i) => {
    'weekStart': i.weekStart,
    'intention': i.intention,
  };

  static Map<String, dynamic> _letterToMap(Letter l) => {
    'id': l.id,
    'createdAt': l.createdAt,
    'deliverAt': l.deliverAt,
    'body': l.body,
    'isOpened': l.isOpened,
    'openedAt': l.openedAt,
    'reaction': l.reaction,
    'reply': l.reply,
  };
}
