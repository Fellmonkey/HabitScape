import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/database/app_database.dart'
    show AppDatabase, HabitLogsCompanion;
import 'package:habitscape/core/settings/today.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/data/repositories/backup_repository.dart';
import 'package:habitscape/data/services/backup_crypto.dart';
import 'package:habitscape/domain/enums.dart';

import '../../fixtures/test_db.dart';
import '../../fixtures/test_factories.dart';

Uint8List _bytes(String json) => Uint8List.fromList(utf8.encode(json));

Map<String, dynamic> _decode(Uint8List bytes) =>
    jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;

class _FixedClock implements Clock {
  _FixedClock(this.value);

  final DateTime value;

  @override
  DateTime now() => value;
}

/// A one-habit plaintext payload, exported from a throwaway database.
Future<Uint8List> _oneHabitBackup(String name) async {
  final source = createTestDatabase();
  await source.habitsDao.insertHabit(makeHabitCompanion(name: name));
  final bytes = await BackupRepository(source).exportBackup();
  await source.close();
  return bytes;
}

void main() {
  late AppDatabase db;
  late BackupRepository service;

  setUp(() {
    db = createTestDatabase();
    service = BackupRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('BackupRepository', () {
    test(
      'empty DB export produces valid JSON with version and empty arrays',
      () async {
        final bytes = await service.exportBackup();
        final data = _decode(bytes);

        expect(data['version'], 3);
        expect(data['exportedAt'], isNotNull);
        expect(data['habits'], isEmpty);
        expect(data['habitLogs'], isEmpty);
        expect(data['letters'], isEmpty);
      },
    );

    test('full round-trip: export then import into fresh DB', () async {
      // Setup: insert habit and log
      final habitId = await db.habitsDao.insertHabit(
        makeHabitCompanion(
          name: 'Morning Run',
          icon: 'fitness',
          frequencyType: 'daily',
          frequencyValue: '{}',
          timeOfDay: 'morning',
          isFocus: true,
        ),
      );

      final logDate = DateTime.utc(2026, 1, 5).unixSeconds;
      await db.habitLogsDao.upsertLog(
        makeLogCompanion(habitId: habitId, date: logDate, loggedHour: 8),
      );

      // Day note
      await db.dayNotesDao.upsertNote(
        logDate,
        moment: 'Собеседование прошло хорошо',
        mood: DayMood.good,
        timeQuality: 5,
      );

      // Monthly goal
      final janTs = DateTime.utc(2026, 1, 1).unixSeconds;
      final goalId = await db.monthlyGoalsDao.addGoal(janTs, 'Снять 4 видео');
      await db.monthlyGoalsDao.setGoalDone(goalId, isDone: true); // done

      // Capsules: one still locked, one already opened
      final delivery = DateTime.utc(2026, 2, 1).unixSeconds;
      await db.lettersDao.addLetter(
        deliverAt: delivery,
        body: 'Надеюсь, ты бегаешь',
        createdAt: janTs,
      );
      final openedId = await db.lettersDao.addLetter(
        deliverAt: janTs,
        body: 'Старое письмо',
        createdAt: DateTime.utc(2025, 12, 1).unixSeconds,
      );
      await db.lettersDao.markOpened(openedId, janTs);
      await db.lettersDao.setReply(openedId, 'Удалось наполовину');

      // Weekly intention
      await db.weeklyIntentionsDao.setIntention(
        weekStartOf(DateTime.utc(2026, 1, 1)).unixSeconds,
        'Бег по вторникам',
      );

      // Export
      final exportedBytes = await service.exportBackup();

      // Import into a fresh database
      final db2 = createTestDatabase();
      final service2 = BackupRepository(db2);

      final count = await service2.importBackup(exportedBytes);
      expect(count, 1);

      // Verify habits
      final habits = await db2.habitsDao.getAllHabits();
      expect(habits, hasLength(1));
      expect(habits.first.name, 'Morning Run');
      expect(habits.first.icon, 'fitness');
      expect(habits.first.frequencyType, 'daily');
      expect(habits.first.timeOfDay, 'morning');
      expect(habits.first.isFocus, true);

      // Verify logs point at the imported habit
      final logs = await db2.habitLogsDao.getAllLogs();
      expect(logs, hasLength(1));
      expect(logs.first.habitId, habits.first.id);
      expect(logs.first.status, LogStatus.done);
      expect(logs.first.loggedHour, 8);

      // Verify day notes
      final notes = await db2.dayNotesDao.getAllNotes();
      expect(notes, hasLength(1));
      expect(notes.first.date, logDate);
      expect(notes.first.moment, 'Собеседование прошло хорошо');
      expect(notes.first.mood, DayMood.good);
      expect(notes.first.timeQuality, 5);

      // Verify monthly goals (including done state)
      final goals = await db2.monthlyGoalsDao.getAllGoals();
      expect(goals, hasLength(1));
      expect(goals.first.month, janTs);
      expect(goals.first.title, 'Снять 4 видео');
      expect(goals.first.isDone, isTrue);

      // Verify capsules: locked one stays locked, opened one stays opened
      final letters = await db2.lettersDao.getAllLetters();
      expect(letters, hasLength(2));

      final locked = letters.firstWhere((l) => l.body == 'Надеюсь, ты бегаешь');
      expect(locked.deliverAt, delivery);
      expect(locked.createdAt, janTs);
      expect(locked.isOpened, isFalse);
      expect(locked.openedAt, isNull);

      final opened = letters.firstWhere((l) => l.body == 'Старое письмо');
      expect(opened.isOpened, isTrue);
      expect(opened.openedAt, janTs);
      expect(opened.reply, 'Удалось наполовину');

      // Verify weekly intentions
      final intentions = await db2.weeklyIntentionsDao.getAllIntentions();
      expect(intentions, hasLength(1));
      expect(intentions.single.intention, 'Бег по вторникам');

      await db2.close();
    });

    test('Cyrillic survives UTF-8 export and import', () async {
      final habitId = await db.habitsDao.insertHabit(
        makeHabitCompanion(name: 'Бег'),
      );
      await db.habitLogsDao.upsertLog(
        makeLogCompanion(
          habitId: habitId,
          date: DateTime.utc(2026, 2, 3).unixSeconds,
          loggedHour: 8,
        ),
      );
      await db.dayNotesDao.upsertNote(
        DateTime.utc(2026, 2, 3).unixSeconds,
        moment: 'Пробежка утром',
      );
      await db.lettersDao.addLetter(
        deliverAt: DateTime.utc(2026, 3, 1).unixSeconds,
        body: 'Ты справился',
        createdAt: DateTime.utc(2026, 2, 1).unixSeconds,
      );

      final bytes = await service.exportBackup();
      // UTF-8 bytes for "Бег" must be present, not its UTF-16 code units.
      expect(utf8.decode(bytes), contains('Бег'));

      final db2 = createTestDatabase();
      final service2 = BackupRepository(db2);
      await service2.importBackup(bytes);

      final habit = (await db2.habitsDao.getAllHabits()).single;
      expect(habit.name, 'Бег');
      expect(
        (await db2.dayNotesDao.getAllNotes()).single.moment,
        'Пробежка утром',
      );
      expect(
        (await db2.lettersDao.getAllLetters()).single.body,
        'Ты справился',
      );

      await db2.close();
    });

    test('restore into a used install remaps habit ids', () async {
      final oldHabitId = await db.habitsDao.insertHabit(
        makeHabitCompanion(name: 'Imported'),
      );
      await db.habitLogsDao.upsertLog(
        makeLogCompanion(
          habitId: oldHabitId,
          date: DateTime.utc(2026, 4, 1).unixSeconds,
          loggedHour: 9,
        ),
      );
      final bytes = await service.exportBackup();

      // A used install with its own habit and log.
      final db2 = createTestDatabase();
      final usedHabitId = await db2.habitsDao.insertHabit(
        makeHabitCompanion(name: 'Existing'),
      );
      await db2.habitLogsDao.upsertLog(
        makeLogCompanion(
          habitId: usedHabitId,
          date: DateTime.utc(2026, 4, 2).unixSeconds,
          loggedHour: 10,
        ),
      );
      await db2.weeklyIntentionsDao.setIntention(
        weekStartOf(DateTime.utc(2026, 4, 1)).unixSeconds,
        'Должно исчезнуть',
      );

      await BackupRepository(db2).importBackup(bytes);

      final habits = await db2.habitsDao.getAllHabits();
      expect(habits, hasLength(1));
      expect(habits.single.name, 'Imported');

      final logs = await db2.habitLogsDao.getAllLogs();
      expect(logs, hasLength(1));
      expect(logs.single.habitId, habits.single.id);
      expect(await db2.weeklyIntentionsDao.getAllIntentions(), isEmpty);

      await db2.close();
    });

    test('failed import rolls back and keeps existing data', () async {
      final existingId = await db.habitsDao.insertHabit(
        makeHabitCompanion(name: 'Keep me'),
      );
      await db.habitLogsDao.upsertLog(
        makeLogCompanion(
          habitId: existingId,
          date: DateTime.utc(2026, 4, 1).unixSeconds,
          loggedHour: 9,
        ),
      );

      final badJson = jsonEncode({
        'version': 2,
        'habits': [
          {
            'id': 7,
            'name': 'Broken',
            'createdAt': DateTime.utc(2026, 1, 1).unixSeconds,
          },
        ],
        'habitLogs': [
          {
            'habitId': 999,
            'date': DateTime.utc(2026, 1, 2).unixSeconds,
            'status': 'done',
          },
        ],
      });

      await expectLater(
        service.importBackup(_bytes(badJson)),
        throwsA(isA<FormatException>()),
      );

      final habits = await db.habitsDao.getAllHabits();
      expect(habits, hasLength(1));
      expect(habits.single.name, 'Keep me');
      expect(await db.habitLogsDao.getAllLogs(), hasLength(1));
    });

    test('import with version=99 throws FormatException', () async {
      final badJson = jsonEncode({
        'version': 99,
        'habits': [],
        'habitLogs': [],
      });

      expect(
        () => service.importBackup(_bytes(badJson)),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'v1 backup (no letters) still imports and leaves letters empty',
      () async {
        final v1Json = jsonEncode({
          'version': 1,
          'habits': [
            {
              'name': 'New Habit',
              'category': 'general',
              'icon': 'check',
              'frequencyType': 'daily',
              'frequencyValue': '{}',
              'timeOfDay': 'anytime',
              'isFocus': false,
              'isArchived': false,
              'createdAt': DateTime.utc(2026, 1, 1).unixSeconds,
            },
          ],
          'habitLogs': [],
          'dayNotes': [],
          'monthlyGoals': [],
        });

        await service.importBackup(_bytes(v1Json));

        final habits = await db.habitsDao.getAllHabits();
        expect(habits, hasLength(1));
        expect(habits.first.name, 'New Habit');

        final letters = await db.lettersDao.getAllLetters();
        expect(letters, isEmpty);
      },
    );

    test('import replaces existing data, including capsules', () async {
      // Insert initial data
      await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Old Habit'));
      await db.lettersDao.addLetter(
        deliverAt: DateTime.utc(2026, 3, 1).unixSeconds,
        body: 'Старая капсула',
        createdAt: DateTime.utc(2026, 2, 1).unixSeconds,
      );

      // Import new data (v2 with letters)
      final importJson = jsonEncode({
        'version': 2,
        'habits': [
          {
            'name': 'New Habit',
            'category': 'general',
            'icon': 'check',
            'frequencyType': 'daily',
            'frequencyValue': '{}',
            'timeOfDay': 'anytime',
            'isFocus': false,
            'isArchived': false,
            'createdAt': DateTime.utc(2026, 1, 1).unixSeconds,
          },
        ],
        'habitLogs': [],
        'dayNotes': [],
        'monthlyGoals': [],
        'letters': [
          {
            'createdAt': DateTime.utc(2026, 1, 1).unixSeconds,
            'deliverAt': DateTime.utc(2026, 2, 1).unixSeconds,
            'body': 'Новая капсула',
            'isOpened': false,
          },
        ],
      });

      await service.importBackup(_bytes(importJson));

      final habits = await db.habitsDao.getAllHabits();
      expect(habits, hasLength(1));
      expect(habits.first.name, 'New Habit');

      final letters = await db.lettersDao.getAllLetters();
      expect(letters, hasLength(1));
      expect(letters.first.body, 'Новая капсула');
      expect(letters.first.isOpened, isFalse);
    });

    test('null loggedHour preserved through round-trip', () async {
      final habitId = await db.habitsDao.insertHabit(
        makeHabitCompanion(name: 'Test'),
      );

      // Log without loggedHour
      await db.habitLogsDao.upsertLog(
        HabitLogsCompanion(
          habitId: Value(habitId),
          date: Value(DateTime.utc(2026, 1, 1).unixSeconds),
          status: const Value(LogStatus.done),
          loggedHour: const Value(null),
        ),
      );

      final bytes = await service.exportBackup();

      final db2 = createTestDatabase();
      await BackupRepository(db2).importBackup(bytes);

      final logs = await db2.habitLogsDao.getAllLogs();
      expect(logs.first.loggedHour, isNull);

      await db2.close();
    });

    group('encrypted backups', () {
      final fastCrypto = BackupCrypto(iterations: 1000);

      test('encrypted round-trip into a fresh DB', () async {
        await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Бег'));
        final encryptedService = BackupRepository(db, crypto: fastCrypto);

        final bytes = await encryptedService.exportBackup(
          passphrase: 'long passphrase',
        );
        final envelope = _decode(bytes);
        expect(envelope['encrypted'], isTrue);
        expect(envelope['version'], 4);
        expect(utf8.decode(bytes), isNot(contains('Бег')));

        final db2 = createTestDatabase();
        addTearDown(db2.close);
        final count = await BackupRepository(
          db2,
          crypto: fastCrypto,
        ).importBackup(bytes, passphrase: 'long passphrase');

        expect(count, 1);
        expect((await db2.habitsDao.getAllHabits()).single.name, 'Бег');
      });

      test('wrong passphrase throws and leaves the DB untouched', () async {
        await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Keep me'));
        final bytes = await BackupRepository(
          db,
          crypto: fastCrypto,
        ).exportBackup(passphrase: 'long passphrase');

        await expectLater(
          service.importBackup(bytes, passphrase: 'wrong passphrase'),
          throwsA(isA<BackupDecryptException>()),
        );
        await expectLater(
          service.importBackup(bytes),
          throwsA(isA<BackupDecryptException>()),
        );

        final habits = await db.habitsDao.getAllHabits();
        expect(habits, hasLength(1));
        expect(habits.single.name, 'Keep me');
      });

      test('empty passphrase keeps the plaintext v3 payload', () async {
        final bytes = await service.exportBackup(passphrase: '');

        final data = _decode(bytes);
        expect(data['version'], 3);
        expect(data['encrypted'], isNull);
      });
    });

    group('pre-import snapshots', () {
      final fixedNow = DateTime.utc(2026, 5, 4);

      BackupRepository fixedService(AppDatabase database) =>
          BackupRepository(database, clock: _FixedClock(fixedNow));

      Future<String> snapshotHabitName(AppDatabase database) async {
        final snapshot = await database.backupSnapshotsDao.getLatest();
        expect(snapshot, isNotNull);
        final payload = _decode(snapshot!.payload);
        final habits = payload['habits'] as List<dynamic>;
        return (habits.single as Map<String, dynamic>)['name'] as String;
      }

      test('snapshot is taken when importing over existing data', () async {
        await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Before'));
        final repo = fixedService(db);

        await repo.importBackup(await _oneHabitBackup('After'));

        expect((await db.habitsDao.getAllHabits()).single.name, 'After');
        expect(await snapshotHabitName(db), 'Before');
        expect(await repo.latestSnapshotAt(), fixedNow);
      });

      test('no snapshot is taken when importing into an empty DB', () async {
        await service.importBackup(await _oneHabitBackup('First'));

        expect(await db.backupSnapshotsDao.getLatest(), isNull);
        expect(await service.latestSnapshotAt(), isNull);
      });

      test('a failed import leaves the prior snapshot untouched', () async {
        await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Before'));
        final repo = fixedService(db);
        await repo.importBackup(await _oneHabitBackup('Middle'));
        expect(await snapshotHabitName(db), 'Before');

        // Decode-level failure (unsupported version).
        final futureJson = jsonEncode({
          'version': 99,
          'habits': [],
          'habitLogs': [],
        });
        await expectLater(
          repo.importBackup(_bytes(futureJson)),
          throwsA(isA<FormatException>()),
        );

        // Write-level failure: log references an unknown habit.
        final brokenJson = jsonEncode({
          'version': 3,
          'habits': [
            {
              'id': 7,
              'name': 'Broken',
              'createdAt': DateTime.utc(2026, 1, 1).unixSeconds,
            },
          ],
          'habitLogs': [
            {
              'habitId': 999,
              'date': DateTime.utc(2026, 1, 2).unixSeconds,
              'status': 'done',
            },
          ],
        });
        await expectLater(
          repo.importBackup(_bytes(brokenJson)),
          throwsA(isA<FormatException>()),
        );

        expect((await db.habitsDao.getAllHabits()).single.name, 'Middle');
        expect(await snapshotHabitName(db), 'Before');
      });

      test(
        'restoreLatestSnapshot returns pre-import data and keeps it',
        () async {
          await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Before'));
          final repo = fixedService(db);
          await repo.importBackup(await _oneHabitBackup('After'));

          final count = await repo.restoreLatestSnapshot();

          expect(count, 1);
          expect((await db.habitsDao.getAllHabits()).single.name, 'Before');
          // Restoring must not overwrite the snapshot it consumed.
          expect(await snapshotHabitName(db), 'Before');
          expect(await repo.latestSnapshotAt(), fixedNow);
        },
      );

      test('restoreLatestSnapshot without a snapshot throws', () async {
        await expectLater(
          service.restoreLatestSnapshot(),
          throwsA(isA<StateError>()),
        );
      });

      test('eraseAllData clears collections and the snapshot', () async {
        await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Before'));
        final repo = fixedService(db);
        await repo.importBackup(await _oneHabitBackup('After'));
        expect(await db.backupSnapshotsDao.getLatest(), isNotNull);

        await repo.eraseAllData();

        expect(await db.habitsDao.getAllHabits(), isEmpty);
        expect(await db.habitLogsDao.getAllLogs(), isEmpty);
        expect(await db.backupSnapshotsDao.getLatest(), isNull);
        expect(await repo.latestSnapshotAt(), isNull);
      });
    });

    test('CSV export carries a BOM and the journal rows', () async {
      final habitId = await db.habitsDao.insertHabit(
        makeHabitCompanion(name: 'Бег, утро'),
      );
      await db.habitLogsDao.upsertLog(
        makeLogCompanion(
          habitId: habitId,
          date: DateTime.utc(2026, 2, 3).unixSeconds,
          loggedHour: 8,
        ),
      );

      final bytes = await service.exportHabitLogsCsv();

      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      final csv = utf8.decode(bytes);
      expect(
        csv,
        contains(
          'date,habit_name,status,logged_hour,logged_value\r\n'
          '2026-02-03,"Бег, утро",done,8,\r\n',
        ),
      );
    });
  });
}
