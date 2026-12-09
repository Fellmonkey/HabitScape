import 'dart:typed_data';

import '../../domain/enums.dart';
import '../utils/date_helpers.dart';

/// Immutable domain entities. These are the types the rest of the app works
/// with — and, via `@UseRowClass` on the Drift tables, they ARE the row classes.
/// Drift reads and writes them directly, so no mapper layer is needed.
///
/// Hand-written value objects (no freezed dependency): `const`, `final`
/// fields, structural `==`/`hashCode` and `copyWith`.

class Habit {
  const Habit({
    required this.id,
    required this.name,
    required this.icon,
    required this.frequencyType,
    required this.frequencyValue,
    required this.timeOfDay,
    required this.isFocus,
    required this.isArchived,
    required this.createdAt,
    this.targetValue,
    this.targetUnit,
    this.stepValue = 1,
    this.sortOrder = 0,
    this.reminderMinutes,
  });

  final int id;
  final String name;
  final String icon;
  final String frequencyType;
  final String frequencyValue;
  final String timeOfDay;
  final bool isFocus;
  final bool isArchived;
  final int createdAt;

  /// Quantified target per expected day; null = binary habit.
  final int? targetValue;
  final String? targetUnit;

  /// Amount one increment adds to today's logged value.
  final int stepValue;

  /// Manual board order within a day-group (tie-break: createdAt, id).
  final int sortOrder;

  /// Exact reminder time, minutes since midnight; null = time-of-day bucket.
  final int? reminderMinutes;

  bool get isQuantified => targetValue != null && targetValue! > 0;

  /// Storage seconds are an implementation detail; consumers that need a
  /// calendar value read this instead of converting the raw field themselves.
  DateTime get createdDate => dateFromUnix(createdAt);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Habit &&
          id == other.id &&
          name == other.name &&
          icon == other.icon &&
          frequencyType == other.frequencyType &&
          frequencyValue == other.frequencyValue &&
          timeOfDay == other.timeOfDay &&
          isFocus == other.isFocus &&
          isArchived == other.isArchived &&
          createdAt == other.createdAt &&
          targetValue == other.targetValue &&
          targetUnit == other.targetUnit &&
          stepValue == other.stepValue &&
          sortOrder == other.sortOrder &&
          reminderMinutes == other.reminderMinutes;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    icon,
    frequencyType,
    frequencyValue,
    timeOfDay,
    isFocus,
    isArchived,
    createdAt,
    targetValue,
    targetUnit,
    stepValue,
    sortOrder,
    reminderMinutes,
  );

  Habit copyWith({
    int? id,
    String? name,
    String? icon,
    String? frequencyType,
    String? frequencyValue,
    String? timeOfDay,
    bool? isFocus,
    bool? isArchived,
    int? createdAt,
    int? targetValue,
    String? targetUnit,
    int? stepValue,
    int? sortOrder,
    int? reminderMinutes,
  }) {
    return Habit(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      frequencyType: frequencyType ?? this.frequencyType,
      frequencyValue: frequencyValue ?? this.frequencyValue,
      timeOfDay: timeOfDay ?? this.timeOfDay,
      isFocus: isFocus ?? this.isFocus,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt ?? this.createdAt,
      targetValue: targetValue ?? this.targetValue,
      targetUnit: targetUnit ?? this.targetUnit,
      stepValue: stepValue ?? this.stepValue,
      sortOrder: sortOrder ?? this.sortOrder,
      reminderMinutes: reminderMinutes ?? this.reminderMinutes,
    );
  }
}

class HabitLog {
  const HabitLog({
    required this.id,
    required this.habitId,
    required this.date,
    required this.status,
    this.loggedHour,
    this.loggedValue,
    this.note,
  });

  final int id;
  final int habitId;
  final int date;
  final LogStatus status;
  final int? loggedHour;

  /// Accumulated value for quantified habits; null for binary logs.
  final int? loggedValue;

  /// Free-form comment on this day's entry.
  final String? note;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HabitLog &&
          id == other.id &&
          habitId == other.habitId &&
          date == other.date &&
          status == other.status &&
          loggedHour == other.loggedHour &&
          loggedValue == other.loggedValue &&
          note == other.note;

  @override
  int get hashCode =>
      Object.hash(id, habitId, date, status, loggedHour, loggedValue, note);

  HabitLog copyWith({
    int? id,
    int? habitId,
    int? date,
    LogStatus? status,
    int? loggedHour,
    int? loggedValue,
    String? note,
  }) {
    return HabitLog(
      id: id ?? this.id,
      habitId: habitId ?? this.habitId,
      date: date ?? this.date,
      status: status ?? this.status,
      loggedHour: loggedHour ?? this.loggedHour,
      loggedValue: loggedValue ?? this.loggedValue,
      note: note ?? this.note,
    );
  }
}

class DayNote {
  const DayNote({
    required this.id,
    required this.date,
    this.moment,
    this.mood,
    this.timeQuality,
  });

  final int id;
  final int date;
  final String? moment;
  final DayMood? mood;
  final int? timeQuality;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DayNote &&
          id == other.id &&
          date == other.date &&
          moment == other.moment &&
          mood == other.mood &&
          timeQuality == other.timeQuality;

  @override
  int get hashCode => Object.hash(id, date, moment, mood, timeQuality);

  DayNote copyWith({
    int? id,
    int? date,
    String? moment,
    DayMood? mood,
    int? timeQuality,
  }) {
    return DayNote(
      id: id ?? this.id,
      date: date ?? this.date,
      moment: moment ?? this.moment,
      mood: mood ?? this.mood,
      timeQuality: timeQuality ?? this.timeQuality,
    );
  }
}

class MonthlyGoal {
  const MonthlyGoal({
    required this.id,
    required this.month,
    required this.title,
    required this.isDone,
  });

  final int id;
  final int month;
  final String title;
  final bool isDone;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MonthlyGoal &&
          id == other.id &&
          month == other.month &&
          title == other.title &&
          isDone == other.isDone;

  @override
  int get hashCode => Object.hash(id, month, title, isDone);

  MonthlyGoal copyWith({int? id, int? month, String? title, bool? isDone}) {
    return MonthlyGoal(
      id: id ?? this.id,
      month: month ?? this.month,
      title: title ?? this.title,
      isDone: isDone ?? this.isDone,
    );
  }
}

class Letter {
  const Letter({
    required this.id,
    required this.createdAt,
    required this.deliverAt,
    required this.body,
    required this.isOpened,
    this.openedAt,
    this.reaction,
    this.reply,
  });

  final int id;
  final int createdAt;
  final int deliverAt;
  final String body;
  final bool isOpened;
  final int? openedAt;
  final String? reaction;
  final String? reply;

  /// Calendar views of the storage timestamps.
  DateTime get createdDate => dateFromUnix(createdAt);
  DateTime get deliveryDate => dateFromUnix(deliverAt);
  DateTime? get openedDate => openedAt == null ? null : dateFromUnix(openedAt!);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Letter &&
          id == other.id &&
          createdAt == other.createdAt &&
          deliverAt == other.deliverAt &&
          body == other.body &&
          isOpened == other.isOpened &&
          openedAt == other.openedAt &&
          reaction == other.reaction &&
          reply == other.reply;

  @override
  int get hashCode => Object.hash(
    id,
    createdAt,
    deliverAt,
    body,
    isOpened,
    openedAt,
    reaction,
    reply,
  );

  Letter copyWith({
    int? id,
    int? createdAt,
    int? deliverAt,
    String? body,
    bool? isOpened,
    int? openedAt,
    String? reaction,
    String? reply,
  }) {
    return Letter(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      deliverAt: deliverAt ?? this.deliverAt,
      body: body ?? this.body,
      isOpened: isOpened ?? this.isOpened,
      openedAt: openedAt ?? this.openedAt,
      reaction: reaction ?? this.reaction,
      reply: reply ?? this.reply,
    );
  }
}

/// One pre-import snapshot row: the whole database as backup-payload bytes.
/// Equality deliberately ignores payload bytes (nothing in domain compares
/// snapshots); id + createdAt + payload length identify a snapshot.
class BackupSnapshot {
  const BackupSnapshot({
    required this.id,
    required this.createdAt,
    required this.payload,
  });

  final int id;
  final int createdAt;
  final Uint8List payload;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BackupSnapshot &&
          id == other.id &&
          createdAt == other.createdAt &&
          payload.length == other.payload.length;

  @override
  int get hashCode => Object.hash(id, createdAt, payload.length);

  BackupSnapshot copyWith({int? id, int? createdAt, Uint8List? payload}) {
    return BackupSnapshot(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      payload: payload ?? this.payload,
    );
  }
}

class WeeklyIntention {
  const WeeklyIntention({
    required this.id,
    required this.weekStart,
    this.intention,
  });

  final int id;
  final int weekStart;
  final String? intention;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WeeklyIntention &&
          id == other.id &&
          weekStart == other.weekStart &&
          intention == other.intention;

  @override
  int get hashCode => Object.hash(id, weekStart, intention);

  WeeklyIntention copyWith({int? id, int? weekStart, String? intention}) {
    return WeeklyIntention(
      id: id ?? this.id,
      weekStart: weekStart ?? this.weekStart,
      intention: intention ?? this.intention,
    );
  }
}
