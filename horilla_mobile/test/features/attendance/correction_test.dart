/// Attendance corrections.
///
/// The payload is the interesting part: the server's form requires fields a
/// correction is not changing, and an overnight shift needs its clock-out
/// dated to the following day or the record reads as a negative day.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/attendance/data/correction_models.dart';

AttendanceCorrection correction({
  String clockIn = '09:00',
  String? clockOut = '18:00',
  String reason = 'Forgot to clock out',
  int? shiftId = 3,
  int? workTypeId = 4,
  DateTime? date,
  String? currentClockIn,
  String? currentClockOut,
}) => AttendanceCorrection(
  attendanceId: 11,
  employeeId: 42,
  attendanceDate: date ?? DateTime(2026, 9, 22),
  clockIn: clockIn,
  clockOut: clockOut,
  reason: reason,
  shiftId: shiftId,
  workTypeId: workTypeId,
  currentClockIn: currentClockIn,
  currentClockOut: currentClockOut,
);

void main() {
  group('validity', () {
    test('times and a reason make a request', () {
      expect(correction().isValid, isTrue);
    });

    test('no reason is not a request', () {
      expect(correction(reason: '').isValid, isFalse);
      expect(correction(reason: '   ').isValid, isFalse);
    });

    test('no start time is not a request', () {
      expect(correction(clockIn: '').isValid, isFalse);
    });

    test('an open day with no finish time is still a valid request', () {
      // Someone correcting a day they are still working should be able to.
      expect(correction(clockOut: null).isValid, isTrue);
      expect(correction(clockOut: '').isValid, isTrue);
    });
  });

  group('a change', () {
    test('a different finish or start is a change', () {
      expect(
        correction(
          clockIn: '09:00',
          currentClockIn: '09:00:00',
          clockOut: '17:30',
          currentClockOut: '17:00:00',
        ).changesTimes,
        isTrue,
      );
      expect(
        correction(
          clockIn: '08:45',
          currentClockIn: '09:00:00',
          clockOut: '17:00',
          currentClockOut: '17:00:00',
        ).changesTimes,
        isTrue,
      );
    });

    test('the same times, with or without seconds, are not', () {
      expect(
        correction(
          clockIn: '09:00',
          currentClockIn: '09:00:00',
          clockOut: '17:00',
          currentClockOut: '17:00:00',
        ).changesTimes,
        isFalse,
      );
      expect(
        correction(
          clockIn: '09:00:45',
          currentClockIn: '09:00:00',
          clockOut: '17:00:10',
          currentClockOut: '17:00:00',
        ).changesTimes,
        isFalse,
      );
    });

    test('an open day left open is not a change; closing it is', () {
      expect(
        correction(
          clockIn: '09:00',
          currentClockIn: '09:00:00',
          clockOut: '',
          currentClockOut: null,
        ).changesTimes,
        isFalse,
      );
      expect(
        correction(
          clockIn: '09:00',
          currentClockIn: '09:00:00',
          clockOut: '17:00',
          currentClockOut: null,
        ).changesTimes,
        isTrue,
      );
    });

    test('with no times known for the day there is nothing to compare', () {
      expect(
        correction(clockIn: '09:00', currentClockIn: null).changesTimes,
        isTrue,
      );
    });
  });

  group('the times', () {
    test('the server\'s own HH:MM:SS is read as HH:MM', () {
      expect(AttendanceCorrection.hhmm('09:00:00'), '09:00');
      expect(AttendanceCorrection.hhmm('17:30:45'), '17:30');
      expect(AttendanceCorrection.hhmm('09:00:00.250'), '09:00');
    });

    test('what is typed is padded and trimmed', () {
      expect(AttendanceCorrection.hhmm('9:05'), '09:05');
      expect(AttendanceCorrection.hhmm('  18:00 '), '18:00');
      expect(AttendanceCorrection.hhmm('00:00'), '00:00');
      expect(AttendanceCorrection.hhmm('23:59'), '23:59');
    });

    test('anything that is not a time of day is none', () {
      for (final bad in [
        '',
        null,
        'abc',
        '24:00',
        '09:60',
        '9',
        '09:5',
        '9am',
      ]) {
        expect(AttendanceCorrection.hhmm(bad), isNull, reason: '$bad');
      }
    });

    test('a valid start and finish, or an open day, are valid times', () {
      expect(correction().timesValid, isTrue);
      expect(
        correction(clockIn: '09:00:00', clockOut: '17:30:00').timesValid,
        isTrue,
      );
      expect(correction(clockOut: null).timesValid, isTrue);
      expect(correction(clockOut: '').timesValid, isTrue);
    });

    test('a start or a finish that is not a time is not', () {
      expect(correction(clockIn: 'abc').timesValid, isFalse);
      expect(correction(clockIn: '').timesValid, isFalse);
      expect(correction(clockOut: '25:00').timesValid, isFalse);
    });
  });

  group('payload', () {
    test('times are sent as HH:MM, which is all the server\'s form takes', () {
      // The day comes back as 09:00:00 and goes back to the form as it was
      // read; the form rejects seconds with "Enter a valid time".
      final json = correction(
        clockIn: '09:00:00',
        clockOut: '17:30:00',
      ).toJson();
      expect(json['attendance_clock_in'], '09:00');
      expect(json['attendance_clock_out'], '17:30');
    });

    test('a time typed as 9:05 is sent as 09:05', () {
      expect(
        correction(clockIn: '9:05').toJson()['attendance_clock_in'],
        '09:05',
      );
    });

    test('seconds do not turn an overnight finish into a same-day one', () {
      final json = correction(
        clockIn: '22:00:00',
        clockOut: '06:00:00',
      ).toJson();
      expect(json['attendance_clock_out'], '06:00');
      expect(json['attendance_clock_out_date'], '2026-09-23');
    });

    test('carries the day, the times and the reason', () {
      final json = correction().toJson();

      expect(json['employee_id'], 42);
      expect(json['attendance_date'], '2026-09-22');
      expect(json['attendance_clock_in'], '09:00');
      expect(json['attendance_clock_out'], '18:00');
      expect(json['request_description'], 'Forgot to clock out');
    });

    test('dates are zero-padded', () {
      final json = correction(date: DateTime(2026, 1, 5)).toJson();
      expect(json['attendance_date'], '2026-01-05');
    });

    test('the reason is trimmed', () {
      final json = correction(reason: '  Missed the terminal  ').toJson();
      expect(json['request_description'], 'Missed the terminal');
    });

    test('shift and work type are carried back unchanged', () {
      // The form requires them. They are echoed rather than edited: letting a
      // correction re-assign a shift would make it a different request than
      // the one being approved.
      final json = correction().toJson();
      expect(json['shift_id'], 3);
      expect(json['work_type_id'], 4);
    });

    test('an absent shift or work type is omitted, not sent as null', () {
      final json = correction(shiftId: null, workTypeId: null).toJson();
      expect(json.containsKey('shift_id'), isFalse);
      expect(json.containsKey('work_type_id'), isFalse);
    });

    // Live on hr.demo.horilla.com the form answered
    // {"attendance_worked_hour": ["This field is required."],
    //  "minimum_hour": ["This field is required."]} to every correction
    // the app had ever sent.
    test('sends the worked and minimum hours the form requires', () {
      final json = AttendanceCorrection(
        attendanceId: 11,
        employeeId: 42,
        attendanceDate: DateTime(2026, 9, 22),
        clockIn: '09:15',
        clockOut: '18:00',
        reason: 'x',
        minimumHour: '08:30',
      ).toJson();
      expect(json['attendance_worked_hour'], '08:45');
      expect(json['minimum_hour'], '08:30');
    });

    test('worked hours cross midnight; unknown minimum is 00:00', () {
      final json = correction(clockIn: '22:00', clockOut: '06:30').toJson();
      expect(json['attendance_worked_hour'], '08:30');
      expect(json['minimum_hour'], '00:00');
      expect(
        correction(clockOut: null).toJson()['attendance_worked_hour'],
        '00:00',
      );
    });

    test('an open day sends no clock-out at all', () {
      final json = correction(clockOut: null).toJson();
      expect(json.containsKey('attendance_clock_out'), isFalse);
      expect(json.containsKey('attendance_clock_out_date'), isFalse);
    });
  });

  // Requesting a correction without changing anything used to replace the
  // day's worked hours: 00:37 became 00:00 on an open day, and a closed day
  // lost the break time the server had already taken off.
  group('what is not changed is carried back as it was', () {
    AttendanceCorrection day({
      String clockIn = '14:41:00',
      String? clockOut,
      String? currentClockIn = '14:41:00',
      String? currentClockOut,
      String? currentWorkedHour = '00:37',
    }) => AttendanceCorrection(
      attendanceId: 11,
      employeeId: 42,
      attendanceDate: DateTime(2026, 12, 5),
      clockIn: clockIn,
      clockOut: clockOut,
      reason: 'kd',
      currentClockIn: currentClockIn,
      currentClockOut: currentClockOut,
      currentWorkedHour: currentWorkedHour,
    );

    test('an open day left as it is keeps the hours worked so far', () {
      expect(day().toJson()['attendance_worked_hour'], '00:37');
    });

    test('a closed day left as it is keeps the server\'s own figure', () {
      // 09:00 to 18:00 is nine hours; the server counted 08:30 after breaks.
      final json = day(
        clockIn: '09:00',
        clockOut: '18:00',
        currentClockIn: '09:00:00',
        currentClockOut: '18:00:00',
        currentWorkedHour: '08:30',
      ).toJson();
      expect(json['attendance_worked_hour'], '08:30');
    });

    test('seconds do not count as a change', () {
      expect(
        day(clockIn: '14:41', currentClockIn: '14:41:59').toJson(),
        containsPair('attendance_worked_hour', '00:37'),
      );
    });

    test('a changed finish time is worked out again', () {
      final json = day(
        clockIn: '09:00',
        clockOut: '17:00',
        currentClockIn: '09:00',
        currentClockOut: '18:00',
        currentWorkedHour: '08:30',
      ).toJson();
      expect(json['attendance_worked_hour'], '08:00');
    });

    test(
      'an open day with a new start keeps its hours, as none can be worked out',
      () {
        final json = day(clockIn: '14:00').toJson();
        expect(json['attendance_worked_hour'], '00:37');
        expect(json.containsKey('attendance_clock_out'), isFalse);
      },
    );

    test('with nothing known about the day an open one is 00:00', () {
      final json = day(currentWorkedHour: null).toJson();
      expect(json['attendance_worked_hour'], '00:00');
    });
  });

  group('overnight shifts', () {
    test('a normal day clocks out on the same date', () {
      final json = correction(clockIn: '09:00', clockOut: '18:00').toJson();
      expect(json['attendance_clock_out_date'], '2026-09-22');
    });

    test('finishing earlier than starting rolls to the next day', () {
      // 22:00 to 06:00 is a night shift, not eight hours of negative time.
      final json = correction(clockIn: '22:00', clockOut: '06:00').toJson();
      expect(json['attendance_clock_in_date'], '2026-09-22');
      expect(json['attendance_clock_out_date'], '2026-09-23');
    });

    test('rolling over a month end lands on the first', () {
      final json = correction(
        clockIn: '22:00',
        clockOut: '06:00',
        date: DateTime(2026, 9, 30),
      ).toJson();
      expect(json['attendance_clock_out_date'], '2026-10-01');
    });

    test('equal times are treated as same-day, not overnight', () {
      final json = correction(clockIn: '09:00', clockOut: '09:00').toJson();
      expect(json['attendance_clock_out_date'], '2026-09-22');
    });
  });
}
