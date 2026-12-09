import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/utils/date_helpers.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/domain/habit_log_csv.dart';
import 'package:habitscape/domain/models/entities.dart';

Habit _habit(int id, String name) => Habit(
  id: id,
  name: name,
  icon: 'check',
  frequencyType: 'daily',
  frequencyValue: '{}',
  timeOfDay: 'anytime',
  isFocus: false,
  isArchived: false,
  createdAt: DateTime.utc(2026, 1, 1).unixSeconds,
);

HabitLog _log(
  int id,
  int habitId,
  DateTime date, {
  LogStatus status = LogStatus.done,
  int? loggedHour,
  int? loggedValue,
}) => HabitLog(
  id: id,
  habitId: habitId,
  date: date.unixSeconds,
  status: status,
  loggedHour: loggedHour,
  loggedValue: loggedValue,
);

void main() {
  const header = 'date,habit_name,status,logged_hour,logged_value';

  test('empty input yields only the header', () {
    expect(formatHabitLogCsv([], []), '$header\r\n');
  });

  test('rows are CRLF-terminated and sorted by date then habit name', () {
    final habits = [_habit(1, 'Бег'), _habit(2, 'Чтение')];
    final logs = [
      _log(1, 2, DateTime.utc(2026, 1, 3), loggedHour: 20),
      _log(2, 2, DateTime.utc(2026, 1, 2), loggedHour: 19),
      _log(3, 1, DateTime.utc(2026, 1, 2), loggedHour: 7),
      _log(4, 1, DateTime.utc(2026, 1, 1), status: LogStatus.skip),
    ];

    final csv = formatHabitLogCsv(habits, logs);

    expect(
      csv,
      '$header\r\n'
      '2026-01-01,Бег,skip,,\r\n'
      '2026-01-02,Бег,done,7,\r\n'
      '2026-01-02,Чтение,done,19,\r\n'
      '2026-01-03,Чтение,done,20,\r\n',
    );
    // No bare LF anywhere outside the CRLF terminators.
    expect(csv.replaceAll('\r\n', ''), isNot(contains('\n')));
  });

  test('Cyrillic habit name with a comma is RFC4180-quoted', () {
    final csv = formatHabitLogCsv(
      [_habit(1, 'Утро, вечер')],
      [_log(1, 1, DateTime.utc(2026, 2, 3), loggedHour: 8)],
    );

    expect(csv, contains('2026-02-03,"Утро, вечер",done,8,\r\n'));
  });

  test('quotes inside names are doubled', () {
    final csv = formatHabitLogCsv(
      [_habit(1, 'Сказать "да"')],
      [_log(1, 1, DateTime.utc(2026, 2, 3))],
    );

    expect(csv, contains('"Сказать ""да"""'));
  });

  test('null hour/value render empty; orphan logs are skipped', () {
    final csv = formatHabitLogCsv(
      [_habit(1, 'Бег')],
      [
        _log(1, 1, DateTime.utc(2026, 1, 5), loggedValue: 3),
        _log(2, 999, DateTime.utc(2026, 1, 4), loggedHour: 9),
      ],
    );

    expect(csv, '$header\r\n2026-01-05,Бег,done,,3\r\n');
  });
}
