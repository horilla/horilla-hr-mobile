/// Roster models: the employee's own published roster, one entry per day.
library;

/// What a day is for the employee.
enum RosterKind {
  working,
  weekOff,
  holiday;

  /// A company leave is a day off like any other to the employee, so it reads
  /// as a week off rather than getting a kind of its own.
  static RosterKind? parse(Object? value) => switch (value) {
    'working' => working,
    'week_off' || 'company_leave' => weekOff,
    'holiday' => holiday,
    _ => null,
  };
}

class RosterDay {
  const RosterDay({
    required this.date,
    required this.kind,
    this.shift,
    this.start,
    this.end,
    this.minHours,
    this.isNight = false,
    this.holidayName,
    this.unscheduled = false,
  });

  /// Calendar date, with no time of day.
  final DateTime date;
  final RosterKind kind;
  final String? shift;

  /// "HH:mm" as the server sends them; null on a day with no shift.
  final String? start;
  final String? end;
  final String? minHours;

  /// The shift ends after midnight.
  final bool isNight;
  final String? holidayName;

  /// A rotation works this weekday but its shift has no schedule for it.
  final bool unscheduled;

  bool get isWorking => kind == RosterKind.working;

  /// "09:00 – 18:00", or null when the day has no times.
  String? get timing => start == null || end == null ? null : '$start – $end';

  static RosterDay? fromJson(Object? value) {
    if (value is! Map) return null;
    final date = DateTime.tryParse('${value['date']}');
    final kind = RosterKind.parse(value['kind']);
    if (date == null || kind == null) return null;

    String? text(String key) {
      final raw = value[key];
      return raw is String && raw.isNotEmpty ? raw : null;
    }

    return RosterDay(
      date: DateTime(date.year, date.month, date.day),
      kind: kind,
      shift: text('shift'),
      start: text('start'),
      end: text('end'),
      minHours: text('min_hours'),
      isNight: value['is_night'] == true,
      holidayName: text('holiday_name'),
      unscheduled: value['unscheduled'] == true,
    );
  }
}

class RosterWindow {
  const RosterWindow({required this.days});

  static const empty = RosterWindow(days: []);

  final List<RosterDay> days;

  RosterDay? on(DateTime date) {
    for (final day in days) {
      if (day.date.year == date.year &&
          day.date.month == date.month &&
          day.date.day == date.day) {
        return day;
      }
    }
    return null;
  }

  static RosterWindow? fromJson(Object? value) {
    if (value is! Map || value['days'] is! List) return null;
    return RosterWindow(
      days: (value['days'] as List)
          .map(RosterDay.fromJson)
          .whereType<RosterDay>()
          .toList(),
    );
  }
}
