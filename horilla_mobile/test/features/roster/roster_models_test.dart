import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/roster/data/roster_models.dart';

void main() {
  group('RosterDay.fromJson', () {
    test('reads a working day with its shift and timing', () {
      final day = RosterDay.fromJson({
        'date': '2031-03-03',
        'kind': 'working',
        'shift': 'Night',
        'start': '22:00',
        'end': '06:00',
        'min_hours': '08:00',
        'is_night': true,
      })!;
      expect(day.isWorking, isTrue);
      expect(day.date, DateTime(2031, 3, 3));
      expect(day.timing, '22:00 – 06:00');
      expect(day.isNight, isTrue);
    });

    test('reads a week off and a holiday with no timing', () {
      final off = RosterDay.fromJson({'date': '2031-03-08', 'kind': 'week_off'})!;
      expect(off.kind, RosterKind.weekOff);
      expect(off.timing, isNull);

      final holiday = RosterDay.fromJson({
        'date': '2031-03-10',
        'kind': 'holiday',
        'holiday_name': 'Founders Day',
      })!;
      expect(holiday.holidayName, 'Founders Day');
    });

    test('reads a company leave as a week off', () {
      final day = RosterDay.fromJson({
        'date': '2031-03-08',
        'kind': 'company_leave',
      })!;
      expect(day.kind, RosterKind.weekOff);
    });

    test('drops an entry it cannot read', () {
      expect(RosterDay.fromJson({'date': 'x', 'kind': 'working'}), isNull);
      expect(RosterDay.fromJson({'date': '2031-03-03', 'kind': 'nope'}), isNull);
      expect(RosterDay.fromJson('x'), isNull);
    });
  });

  test('RosterWindow finds a day by date and rejects a bad body', () {
    final window = RosterWindow.fromJson({
      'days': [
        {'date': '2031-03-03', 'kind': 'working', 'start': '09:00', 'end': '18:00'},
      ],
    })!;
    expect(window.on(DateTime(2031, 3, 3, 15))?.start, '09:00');
    expect(window.on(DateTime(2031, 3, 4)), isNull);
    expect(RosterWindow.fromJson({'nope': 1}), isNull);
  });
}
