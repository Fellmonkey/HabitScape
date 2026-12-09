import 'package:drift/drift.dart';

import '../../domain/models/entities.dart';
import 'enums.dart';

/// The domain entity is the row class: Drift reads/writes it directly, so no
/// raw-row → domain mapper layer is needed.
@UseRowClass(Habit)
class Habits extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get icon => text().withDefault(const Constant('check'))();
  TextColumn get frequencyType => text().withDefault(const Constant('daily'))();
  TextColumn get frequencyValue => text().withDefault(const Constant('{}'))();
  TextColumn get timeOfDay => text().withDefault(const Constant('anytime'))();
  BoolColumn get isFocus => boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();

  /// Quantified-habit target per expected day; null = binary habit.
  IntColumn get targetValue => integer().nullable()();
  TextColumn get targetUnit => text().withLength(max: 30).nullable()();

  /// Amount one increment adds to today's value (≥1 by construction).
  IntColumn get stepValue => integer().withDefault(const Constant(1))();

  /// Manual board order within a day-group. All-zero legacy rows fall back
  /// to creation order via the DAO/domain tie-breaks.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Exact reminder time in minutes since midnight (0–1439); null = fall
  /// back to the [timeOfDay] bucket.
  IntColumn get reminderMinutes => integer().nullable()();
}

/// One row per day: moment + day mood + time quality (1–5).
@UseRowClass(DayNote)
class DayNotes extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get date => integer().unique()();
  TextColumn get moment => text().nullable()();
  TextColumn get mood => text().nullable().map(const DayMoodConverter())();
  IntColumn get timeQuality => integer().nullable()();
}

/// Things to achieve this month.
@UseRowClass(MonthlyGoal)
class MonthlyGoals extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// First-of-month unix timestamp.
  IntColumn get month => integer()();
  TextColumn get title => text().withLength(min: 1, max: 200)();
  BoolColumn get isDone => boolean().withDefault(const Constant(false))();
}

/// A time capsule: one message to your future self. No title, no recipient —
/// just a body and a delivery date.
@UseRowClass(Letter)
class Letters extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get createdAt => integer()();
  IntColumn get deliverAt => integer()();
  TextColumn get body => text()();
  BoolColumn get isOpened => boolean().withDefault(const Constant(false))();
  IntColumn get openedAt => integer().nullable()();

  /// The reader's verdict on an opened capsule — written confirmation of what
  /// came of the message, not a streak or a score.
  TextColumn get reaction => text().nullable()();

  /// A free-form reply to the capsule, written after opening it.
  TextColumn get reply => text().nullable()();
}

/// One intention per week («Что беру в следующую неделю?»). The summary is
/// computed on the fly; only the intention itself is stored.
@UseRowClass(WeeklyIntention)
class WeeklyIntentions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get weekStart => integer().unique()();
  TextColumn get intention => text().nullable()();
}

/// The composite index serves the (habitId, date) upsert. The second index
/// is needed because today's board and the heatmap filter on `date` alone —
/// SQLite cannot use the right-hand column of a composite index for that.
@TableIndex(
  name: 'idx_habit_logs_habit_date',
  columns: {#habitId, #date},
  unique: true,
)
@TableIndex(name: 'idx_habit_logs_date', columns: {#date})
@UseRowClass(HabitLog)
class HabitLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get habitId =>
      integer().customConstraint('REFERENCES habits (id) ON DELETE CASCADE')();
  IntColumn get date => integer()();
  TextColumn get status => text()
      .withDefault(const Constant('pending'))
      .map(const LogStatusConverter())();
  IntColumn get loggedHour => integer().nullable()();

  /// Accumulated value for quantified habits; null for binary/legacy logs.
  /// A quantified log "counts as done" when this reaches the habit target
  /// (see `logCountsAsDone` in domain/completion.dart).
  IntColumn get loggedValue => integer().nullable()();

  /// Free-form comment on this day's entry (why skipped, how it went).
  TextColumn get note => text().nullable()();
}

/// Single-slot pre-import snapshot of the whole database (plaintext backup
/// payload). Deliberately NOT cleared by `DatabaseReset`: the snapshot must
/// survive the replace-import it protects. Deleting user data erases the
/// snapshot at the repository level, in the same transaction.
@TableIndex(name: 'idx_backup_snapshots_created_at', columns: {#createdAt})
@UseRowClass(BackupSnapshot)
class BackupSnapshots extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get createdAt => integer()();
  BlobColumn get payload => blob()();
}
