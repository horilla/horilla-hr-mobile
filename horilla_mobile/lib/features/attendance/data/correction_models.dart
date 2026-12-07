/// Asking for an attendance day to be corrected.
///
/// The server owns the hard part: `AttendanceRequestForm` rebuilds the record
/// and writes `requested_data` itself, so the app never constructs that JSON
/// blob. What it sends is the corrected day as ordinary fields, plus a reason.
///
/// Note what is *not* editable here. Shift and work type are carried back
/// unchanged from the existing record because the form requires them, not
/// because someone should be changing them in a correction -- a correction
/// fixes times, and letting it quietly re-assign a shift would make it a
/// different request than the one HR thinks it is approving.
library;

import 'package:flutter/foundation.dart';

@immutable
class AttendanceCorrection {
  const AttendanceCorrection({
    required this.attendanceId,
    required this.employeeId,
    required this.attendanceDate,
    required this.clockIn,
    required this.reason,
    this.clockOut,
    this.shiftId,
    this.workTypeId,
    this.minimumHour,
    this.currentClockIn,
    this.currentClockOut,
    this.currentWorkedHour,
  });

  final int attendanceId;
  final int employeeId;
  final DateTime attendanceDate;

  /// As typed. The server's time fields take `HH:MM` and nothing else (not
  /// even `HH:MM:SS`), so [toJson] sends [hhmm] of it.
  final String clockIn;
  final String? clockOut;

  final String reason;
  final int? shiftId;
  final int? workTypeId;

  /// The day's existing `minimum_hour`. The server's form requires it (and
  /// `attendance_worked_hour`) and rejects the correction without them.
  final String? minimumHour;

  /// The day as it stands now, so the request can tell what was changed and
  /// leave the rest as it is.
  final String? currentClockIn;
  final String? currentClockOut;
  final String? currentWorkedHour;

  bool get isValid => clockIn.isNotEmpty && reason.trim().isNotEmpty;

  /// The start or the finish differs from the day as it stands. A request that
  /// differs in neither asks for nothing, and the server refuses it. When the
  /// day's own times are not known there is nothing to compare, so it counts.
  bool get changesTimes =>
      !(_sameTime(clockIn, currentClockIn) &&
          _sameTime(clockOut, currentClockOut));

  /// The start is a time of day, and so is the finish when there is one.
  bool get timesValid {
    final out = clockOut;
    return hhmm(clockIn) != null &&
        (out == null || out.trim().isEmpty || hhmm(out) != null);
  }

  static final _timeOfDay = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2}(?:\.\d+)?)?$');

  /// `HH:MM` for a time written `H:MM`, `HH:MM` or `HH:MM:SS` (what the server
  /// returns for a stored time); null when it is not a time of day.
  static String? hhmm(String? value) {
    final match = _timeOfDay.firstMatch((value ?? '').trim());
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (hour > 23 || minute > 59) return null;
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() => {
    'employee_id': employeeId,
    'attendance_date': _date(attendanceDate),
    // The clock-in date defaults to the attendance date. An overnight
    // shift's clock-out can land on the next day, which is why only the
    // out-date is allowed to differ.
    'attendance_clock_in_date': _date(attendanceDate),
    'attendance_clock_in': hhmm(clockIn) ?? clockIn,
    if (clockOut != null && clockOut!.isNotEmpty) ...{
      'attendance_clock_out': hhmm(clockOut) ?? clockOut,
      'attendance_clock_out_date': _date(_clockOutDate),
    },
    'request_description': reason.trim(),
    'attendance_worked_hour': workedHour,
    'minimum_hour': (minimumHour?.isNotEmpty ?? false) ? minimumHour : '00:00',
    if (shiftId != null) 'shift_id': shiftId,
    if (workTypeId != null) 'work_type_id': workTypeId,
  };

  /// Rolls the clock-out to the next day when it reads earlier than the
  /// clock-in, which is what an overnight shift looks like.
  DateTime get _clockOutDate {
    final out = clockOut;
    if (out == null || out.isEmpty) return attendanceDate;
    return _minutes(out) < _minutes(clockIn)
        ? attendanceDate.add(const Duration(days: 1))
        : attendanceDate;
  }

  /// `HH:MM` between clock-in and clock-out, overnight-aware.
  ///
  /// The day's own hours stand when the times are unchanged, or when there is
  /// no clock-out to work them from: sending `00:00` for an open day, or the
  /// gross span for a closed one, would replace what the server counted.
  String get workedHour {
    final kept = currentWorkedHour;
    final hasKept = kept != null && kept.isNotEmpty;
    if (hasKept &&
        _sameTime(clockIn, currentClockIn) &&
        _sameTime(clockOut, currentClockOut)) {
      return kept;
    }
    final out = clockOut;
    if (out == null || out.isEmpty) return hasKept ? kept : '00:00';
    var span = _minutes(out) - _minutes(clockIn);
    if (span < 0) span += 24 * 60;
    return '${(span ~/ 60).toString().padLeft(2, '0')}:'
        '${(span % 60).toString().padLeft(2, '0')}';
  }

  /// Same minute on the clock; seconds are not compared, and two empty times
  /// are the same.
  static bool _sameTime(String? a, String? b) {
    final noA = a == null || a.isEmpty, noB = b == null || b.isEmpty;
    if (noA || noB) return noA && noB;
    return _minutes(a) == _minutes(b);
  }

  static int _minutes(String time) {
    final parts = time.split(':');
    if (parts.length < 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
