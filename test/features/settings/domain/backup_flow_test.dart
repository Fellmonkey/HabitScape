import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/database/app_database.dart' show AppDatabase;
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/data/repositories/backup_repository.dart';
import 'package:habitscape/data/services/backup_io.dart';
import 'package:habitscape/domain/models/backup_status.dart';
import 'package:habitscape/domain/use_cases/backup_flow.dart';

import '../../../fixtures/test_db.dart';
import '../../../fixtures/test_factories.dart';

class _FakePicker implements BackupFilePicker {
  _FakePicker(this.result);

  final BackupPick result;
  int calls = 0;

  @override
  Future<BackupPick> pick() async {
    calls++;
    return result;
  }
}

class _FakeSharer implements BackupSharer {
  Uint8List? shared;
  String? fileName;
  String? mimeType;

  @override
  Future<void> share(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
  }) async {
    shared = bytes;
    this.fileName = fileName;
    this.mimeType = mimeType;
  }
}

class _FakeBackupPort implements BackupPort {
  Uint8List exportBytes = Uint8List.fromList([1]);
  Uint8List csvBytes = Uint8List.fromList([2]);
  Object? importError;
  int importCount = 3;
  String? exportPassphrase;
  String? importPassphrase;
  Uint8List? importBytes;
  bool erased = false;

  @override
  Future<Uint8List> exportBackup({String? passphrase}) async {
    exportPassphrase = passphrase;
    return exportBytes;
  }

  @override
  Future<int> importBackup(Uint8List bytes, {String? passphrase}) async {
    importBytes = bytes;
    importPassphrase = passphrase;
    final error = importError;
    if (error != null) throw error;
    return importCount;
  }

  @override
  Future<int> restoreLatestSnapshot() async => importCount;

  @override
  Future<DateTime?> latestSnapshotAt() async => null;

  @override
  Future<Uint8List> exportHabitLogsCsv() async => csvBytes;

  @override
  Future<void> eraseAllData() async {
    erased = true;
  }
}

class _FakeStatusStore implements BackupStatusStore {
  DateTime? markedAt;

  @override
  Future<BackupStatus> read() async {
    return BackupStatus(lastBackup: markedAt);
  }

  @override
  Future<void> markExported(DateTime date) async {
    markedAt = date;
  }
}

class _FailingBackupRepository extends BackupRepository {
  _FailingBackupRepository(super.db);

  @override
  Future<Uint8List> exportBackup({String? passphrase}) async {
    throw StateError('export failed');
  }

  @override
  Future<int> importBackup(Uint8List bytes, {String? passphrase}) async {
    throw StateError('import failed');
  }
}

void main() {
  late AppDatabase db;
  late BackupRepository service;
  late _FakeSharer sharer;
  late _FakeStatusStore statusStore;
  final today = DateTime.utc(2026, 10, 9);

  setUp(() {
    db = createTestDatabase();
    service = BackupRepository(db);
    sharer = _FakeSharer();
    statusStore = _FakeStatusStore();
  });

  tearDown(() async {
    await db.close();
  });

  BackupFlow flow({
    BackupPort? backupService,
    BackupPick pick = const BackupPickCancelled(),
  }) {
    return BackupFlow(
      service: backupService ?? service,
      picker: _FakePicker(pick),
      sharer: sharer,
      statusStore: statusStore,
      clock: () => today,
    );
  }

  test('export shares the bytes and marks the export date', () async {
    await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Бег'));

    final outcome = await flow().exportBackup();

    expect(outcome, isA<BackupExported>());
    final data =
        jsonDecode(utf8.decode(sharer.shared!)) as Map<String, dynamic>;
    expect(data['habits'], hasLength(1));
    expect(statusStore.markedAt, today);
    expect(sharer.fileName, 'habitscape_backup.json');
    expect(sharer.mimeType, 'application/json');
  });

  test('encrypted export uses the encrypted file name', () async {
    final port = _FakeBackupPort();

    final outcome = await flow(backupService: port)
        .exportBackup(passphrase: 'long passphrase');

    expect(outcome, isA<BackupExported>());
    expect(port.exportPassphrase, 'long passphrase');
    expect(sharer.fileName, 'habitscape_backup_encrypted.json');
    expect(sharer.mimeType, 'application/json');
    expect(statusStore.markedAt, today);
  });

  test('CSV export shares habit_logs.csv without marking', () async {
    final outcome = await flow().exportCsv();

    expect(outcome, isA<BackupExported>());
    expect(sharer.shared, isNotNull);
    expect(sharer.fileName, 'habit_logs.csv');
    expect(sharer.mimeType, 'text/csv');
    expect(statusStore.markedAt, isNull);
  });

  test('export failure is reported without marking the date', () async {
    final outcome = await flow(backupService: _FailingBackupRepository(db))
        .exportBackup();

    expect(outcome, isA<BackupExportFailed>());
    expect(statusStore.markedAt, isNull);
    expect(sharer.shared, isNull);
  });

  test('import replaces the database and reports the habit count', () async {
    await db.habitsDao.insertHabit(makeHabitCompanion(name: 'Бег'));
    final bytes = await service.exportBackup();

    final target = createTestDatabase();
    addTearDown(target.close);
    final outcome = await flow(
      backupService: BackupRepository(target),
      pick: BackupPickReady(bytes),
    ).importBackup();

    expect(outcome, isA<BackupImported>());
    expect((outcome as BackupImported).habitCount, 1);
    expect(await target.habitsDao.getAllHabits(), hasLength(1));
  });

  test('cancelled picker reports a cancelled import', () async {
    final outcome = await flow().importBackup();

    expect(outcome, isA<BackupImportCancelled>());
  });

  test('unreadable file reports an unreadable import', () async {
    final outcome = await flow(pick: const BackupPickUnreadable())
        .importBackup();

    expect(outcome, isA<BackupImportUnreadable>());
  });

  test('import failure is reported', () async {
    final outcome = await flow(
      backupService: _FailingBackupRepository(db),
      pick: BackupPickReady(Uint8List.fromList([1, 2, 3])),
    ).importBackup();

    expect(outcome, isA<BackupImportFailed>());
  });

  test('pickBackup passes the picker outcome through', () async {
    final bytes = Uint8List.fromList([1, 2, 3]);

    final pick = await flow(pick: BackupPickReady(bytes)).pickBackup();

    expect(pick, isA<BackupPickReady>());
    expect((pick as BackupPickReady).bytes, bytes);
  });

  test('importPicked imports picked bytes with the passphrase', () async {
    final port = _FakeBackupPort();
    final bytes = Uint8List.fromList([9, 9]);

    final outcome = await flow(backupService: port)
        .importPicked(bytes, passphrase: 'secret-passphrase');

    expect(outcome, isA<BackupImported>());
    expect((outcome as BackupImported).habitCount, 3);
    expect(port.importBytes, bytes);
    expect(port.importPassphrase, 'secret-passphrase');
  });

  test('decrypt failure maps to the wrong-passphrase outcome', () async {
    final port = _FakeBackupPort()
      ..importError = const BackupDecryptException();

    final outcome = await flow(backupService: port)
        .importPicked(Uint8List.fromList([1]));

    expect(outcome, isA<BackupImportWrongPassphrase>());
  });

  test('isEncryptedBackup peeks at the JSON header', () {
    final encrypted = Uint8List.fromList(
      utf8.encode(jsonEncode({'encrypted': true, 'version': 4})),
    );
    final plain = Uint8List.fromList(
      utf8.encode(jsonEncode({'version': 3, 'habits': []})),
    );

    expect(isEncryptedBackup(encrypted), isTrue);
    expect(isEncryptedBackup(plain), isFalse);
    expect(isEncryptedBackup(Uint8List.fromList([0, 159, 255])), isFalse);
  });

  test('last backup key and stale threshold stay in one place', () {
    final status = BackupStatus.fromUnixSeconds(
      DateTime.utc(2026, 9, 1).unixSeconds,
    );

    expect(lastBackupKey, 'last_backup_date');
    expect(backupStaleAfterDays, 30);
    expect(status.isStale(DateTime.utc(2026, 10, 2)), isTrue);
    expect(status.isStale(DateTime.utc(2026, 10, 1)), isFalse);
  });
}
