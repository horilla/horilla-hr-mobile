/// Leave models.
library;

import '../../../core/api/attachment.dart';

/// Half-day handling, as the server names it.
enum LeaveBreakdown {
  fullDay('full_day', 'Full day'),
  firstHalf('first_half', 'First half'),
  secondHalf('second_half', 'Second half');

  const LeaveBreakdown(this.wire, this.label);

  final String wire;
  final String label;

  static LeaveBreakdown fromWire(Object? value) => LeaveBreakdown.values
      .firstWhere((b) => b.wire == value, orElse: () => LeaveBreakdown.fullDay);
}

/// Where a request has got to. Unknown values fall back to [requested] rather
/// than throwing: a server that adds a status should not break the screen.
enum LeaveStatus {
  requested('requested', 'Pending'),
  approved('approved', 'Approved'),
  // The leave is still approved and still in force -- the server keeps it in
  // LEAVE_IN_EFFECT_STATUSES until a manager decides on the cancellation.
  // Falling back to `requested` here (as any unknown status does) would have
  // told the employee the opposite of the truth.
  cancelRequested('cancel_requested', 'Cancellation requested'),
  cancelled('cancelled', 'Cancelled'),
  rejected('rejected', 'Rejected');

  const LeaveStatus(this.wire, this.label);

  final String wire;
  final String label;

  static LeaveStatus fromWire(Object? value) => LeaveStatus.values.firstWhere(
    (s) => s.wire == value,
    orElse: () => LeaveStatus.requested,
  );
}

class LeaveType {
  const LeaveType({
    required this.id,
    required this.name,
    this.requiresAttachment,
  });

  final int id;
  final String name;

  /// Whether the server wants a file with this type. Null when the server does
  /// not say (Horilla 1), in which case the file stays optional and the
  /// server's answer decides.
  final bool? requiresAttachment;

  static LeaveType? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final name = value['name'];
    if (name is! String || name.isEmpty) return null;
    return LeaveType(
      id: value['id'] is int ? value['id'] as int : 0,
      name: name,
      requiresAttachment: switch (value['require_attachment']) {
        'yes' => true,
        'no' => false,
        _ => null,
      },
    );
  }
}

/// One row of the balance grid.
class LeaveBalance {
  const LeaveBalance({
    required this.id,
    required this.type,
    required this.availableDays,
    required this.carryforwardDays,
  });

  final int id;
  final LeaveType type;
  final double availableDays;
  final double carryforwardDays;

  /// What the employee can actually take. The server sends this too, but it
  /// is derived, so it is recomputed rather than trusted to be present.
  double get totalDays => availableDays + carryforwardDays;

  static LeaveBalance? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final type = LeaveType.fromJson(value['leave_type_id']);
    if (type == null) return null;
    return LeaveBalance(
      id: value['id'] is int ? value['id'] as int : 0,
      type: type,
      availableDays: _toDouble(value['available_days']) ?? 0,
      carryforwardDays: _toDouble(value['carryforward_days']) ?? 0,
    );
  }
}

class LeaveRequestSummary {
  const LeaveRequestSummary({
    required this.id,
    required this.type,
    required this.startDate,
    required this.status,
    required this.requestedDays,
    this.endDate,
  });

  final int id;
  final LeaveType? type;
  final DateTime startDate;
  final DateTime? endDate;
  final LeaveStatus status;
  final double requestedDays;

  static LeaveRequestSummary? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final start = value['start_date'];
    final startDate = start is String ? DateTime.tryParse(start) : null;
    if (startDate == null) return null;

    final end = value['end_date'];
    return LeaveRequestSummary(
      id: value['id'] is int ? value['id'] as int : 0,
      type: LeaveType.fromJson(value['leave_type_id']),
      startDate: startDate,
      endDate: end is String ? DateTime.tryParse(end) : null,
      status: LeaveStatus.fromWire(value['status']),
      requestedDays: _toDouble(value['requested_days']) ?? 0,
    );
  }
}

class Holiday {
  const Holiday({
    required this.id,
    required this.name,
    required this.startDate,
  });

  final int id;
  final String name;
  final DateTime startDate;

  static Holiday? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final name = value['name'];
    final start = value['start_date'];
    final startDate = start is String ? DateTime.tryParse(start) : null;
    if (name is! String || name.isEmpty || startDate == null) return null;
    return Holiday(
      id: value['id'] is int ? value['id'] as int : 0,
      name: name,
      startDate: startDate,
    );
  }
}

class LeaveOverview {
  const LeaveOverview({
    required this.balances,
    required this.requests,
    required this.holidays,
  });

  final List<LeaveBalance> balances;
  final List<LeaveRequestSummary> requests;
  final List<Holiday> holidays;
}

/// What the apply form sends.
class LeaveApplication {
  const LeaveApplication({
    required this.leaveTypeId,
    required this.startDate,
    required this.endDate,
    required this.startBreakdown,
    required this.endBreakdown,
    required this.reason,
    this.attachment,
  });

  final int leaveTypeId;
  final DateTime startDate;
  final DateTime endDate;
  final LeaveBreakdown startBreakdown;
  final LeaveBreakdown endBreakdown;
  final String reason;

  /// A supporting document, such as a medical certificate.
  final PickedAttachment? attachment;

  /// Days this request consumes.
  ///
  /// Calendar days, adjusted for half-days at either end. Weekends and
  /// holidays are NOT excluded here -- the server owns that, because it knows
  /// the company's weekly-off configuration and holiday calendar. This is a
  /// preview to set expectations, and the screen says so rather than
  /// presenting it as the final figure.
  double get estimatedDays {
    final span = endDate.difference(startDate).inDays + 1;
    if (span <= 0) return 0;
    if (span == 1) {
      return startBreakdown == LeaveBreakdown.fullDay ? 1 : 0.5;
    }
    var days = span.toDouble();
    if (startBreakdown != LeaveBreakdown.fullDay) days -= 0.5;
    if (endBreakdown != LeaveBreakdown.fullDay) days -= 0.5;
    return days;
  }

  Map<String, dynamic> toJson(int employeeId) => {
    'employee_id': employeeId,
    'leave_type_id': leaveTypeId,
    'start_date': _date(startDate),
    'end_date': _date(endDate),
    'start_date_breakdown': startBreakdown.wire,
    'end_date_breakdown': endBreakdown.wire,
    'description': reason,
  };

  /// What to ask the server to judge this leave by.
  LeaveForecastQuery get forecastQuery => LeaveForecastQuery(
    leaveTypeId: leaveTypeId,
    startDate: _date(startDate),
    endDate: _date(endDate),
    startBreakdown: startBreakdown,
    endBreakdown: endBreakdown,
  );

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

/// A leave to be judged, as the server's forecast takes it. Equal queries are
/// the same question, which is what lets a provider cache by it.
class LeaveForecastQuery {
  const LeaveForecastQuery({
    required this.leaveTypeId,
    required this.startDate,
    required this.endDate,
    required this.startBreakdown,
    required this.endBreakdown,
  });

  final int leaveTypeId;

  /// `YYYY-MM-DD`.
  final String startDate;
  final String endDate;
  final LeaveBreakdown startBreakdown;
  final LeaveBreakdown endBreakdown;

  Map<String, String> toParams() => {
    'leave_type_id': '$leaveTypeId',
    'start_date': startDate,
    'end_date': endDate,
    'start_date_breakdown': startBreakdown.wire,
    'end_date_breakdown': endBreakdown.wire,
  };

  @override
  bool operator ==(Object other) =>
      other is LeaveForecastQuery &&
      other.leaveTypeId == leaveTypeId &&
      other.startDate == startDate &&
      other.endDate == endDate &&
      other.startBreakdown == startBreakdown &&
      other.endBreakdown == endBreakdown;

  @override
  int get hashCode =>
      Object.hash(leaveTypeId, startDate, endDate, startBreakdown, endBreakdown);
}

/// Where a leave lands against the balance.
enum LeaveForecastKind {
  /// Fits the balance held today.
  okNow('ok_now'),

  /// Falls short today but fits the balance after a reset that comes before
  /// its last day: it is taken from that later cycle, and approving it brings
  /// the balance forward to that reset.
  okForecast('ok_forecast'),

  /// Does not fit, even after the resets on the way.
  short('short');

  const LeaveForecastKind(this.wire);

  final String wire;

  static LeaveForecastKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// The server's verdict on one leave: the same one the request gets.
class LeaveForecast {
  const LeaveForecast({
    required this.kind,
    required this.requestedDays,
    required this.balanceNow,
    required this.available,
    required this.pending,
    required this.shortBy,
    required this.limited,
    this.left,
    this.leftNow,
    this.resetOn,
    this.refilledOn,
    this.report,
  });

  final LeaveForecastKind kind;

  /// Days the leave takes, after the weekends and holidays the leave type
  /// leaves out. The server's figure, not the form's estimate.
  final double requestedDays;

  /// What is held today.
  final double balanceNow;

  /// What is held on those dates, before waiting requests and this one come
  /// off. Differs from [balanceNow] only when a reset comes first.
  final double available;

  /// Days held by the person's other requests still waiting for a decision,
  /// in the same cycle.
  final double pending;

  final double shortBy;

  /// False for a leave type with no day limit; there is nothing to run short of.
  final bool limited;

  /// What remains after this leave; negative when short. Null when unlimited.
  final double? left;

  /// What remains straight after the leave comes off today's balance, before
  /// any reset refills it. Differs from [left] only when [refilledOn] is set.
  final double? leftNow;

  /// The reset the leave is taken after; only for [LeaveForecastKind.okForecast].
  final DateTime? resetOn;

  /// For a leave today's balance covers: the last reset before it ends, which
  /// refills what is left and which [left] counts. Null when none comes first.
  final DateTime? refilledOn;

  /// The working behind the verdict. Only HR and managers are sent it, as the
  /// web shows its forecast table to them alone; null for everyone else.
  final LeaveForecastReport? report;

  /// Null when the answer is missing or unreadable, so the screen can say
  /// nothing rather than something wrong.
  static LeaveForecast? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final kind = LeaveForecastKind.fromWire(value['kind']);
    final days = _toDouble(value['requested_days']);
    if (kind == null || days == null) return null;
    final reset = value['reset_on'];
    final refilled = value['refilled_on'];
    return LeaveForecast(
      kind: kind,
      requestedDays: days,
      balanceNow: _toDouble(value['balance_now']) ?? 0,
      available: _toDouble(value['available']) ?? 0,
      pending: _toDouble(value['pending']) ?? 0,
      shortBy: _toDouble(value['short_by']) ?? 0,
      limited: value['limit_leave'] != false,
      left: _toDouble(value['left']),
      leftNow: _toDouble(value['left_now']),
      resetOn: reset is String ? DateTime.tryParse(reset) : null,
      refilledOn: refilled is String ? DateTime.tryParse(refilled) : null,
      report: LeaveForecastReport.fromJson(value['report']),
    );
  }
}

/// What a row of the working stands for.
enum ForecastEvent {
  /// The balance held today.
  now('now'),

  /// A reset of the balance.
  reset('reset'),

  /// Carried-forward days expiring.
  expiry('expiry');

  const ForecastEvent(this.wire);

  final String wire;

  static ForecastEvent? fromWire(Object? value) {
    for (final event in values) {
      if (event.wire == value) return event;
    }
    return null;
  }
}

/// One row of the working: the balance on a date, right after what happened
/// that day.
class ForecastStep {
  const ForecastStep({
    required this.date,
    required this.event,
    required this.allowance,
    required this.carryforward,
    required this.balance,
    this.dueNow = false,
    this.scheduled,
  });

  final DateTime date;
  final ForecastEvent event;

  /// The days a cycle gives.
  final double allowance;
  final double carryforward;
  final double balance;

  /// A reset whose date has passed and which the scheduler applies at its next
  /// run, so it is dated today rather than on the day it was missed.
  final bool dueNow;

  /// The day a late reset was meant for; null when it is on its own date.
  final DateTime? scheduled;

  static ForecastStep? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final date = value['date'];
    final parsed = date is String ? DateTime.tryParse(date) : null;
    final event = ForecastEvent.fromWire(value['event']);
    final balance = _toDouble(value['balance']);
    if (parsed == null || event == null || balance == null) return null;
    final scheduled = value['scheduled'];
    final meant = scheduled is String ? DateTime.tryParse(scheduled) : null;
    return ForecastStep(
      date: parsed,
      event: event,
      allowance: _toDouble(value['allowance']) ?? 0,
      carryforward: _toDouble(value['carryforward']) ?? 0,
      balance: balance,
      dueNow: value['due_now'] == true,
      scheduled: meant == null || meant == parsed ? null : meant,
    );
  }
}

/// Leave of the same type already asked for or approved, which counts against
/// the same balance.
class BookedLeave {
  const BookedLeave({
    required this.startDate,
    required this.endDate,
    required this.days,
    required this.status,
    required this.forecasted,
  });

  final DateTime startDate;
  final DateTime endDate;
  final double days;
  final LeaveStatus status;

  /// Approved ahead of its cycle, which brought the balance forward.
  final bool forecasted;

  static BookedLeave? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final start = value['start_date'];
    final end = value['end_date'];
    final startDate = start is String ? DateTime.tryParse(start) : null;
    if (startDate == null) return null;
    return BookedLeave(
      startDate: startDate,
      endDate: (end is String ? DateTime.tryParse(end) : null) ?? startDate,
      days: _toDouble(value['days']) ?? 0,
      status: LeaveStatus.fromWire(value['status']),
      forecasted: value['forecasted'] == true,
    );
  }
}

/// The computation behind a verdict, as the web's forecast table shows it.
class LeaveForecastReport {
  const LeaveForecastReport({required this.steps, required this.booked});

  final List<ForecastStep> steps;
  final List<BookedLeave> booked;

  static LeaveForecastReport? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    List<T> list<T>(Object? raw, T? Function(Object?) item) =>
        raw is List ? raw.map(item).whereType<T>().toList() : <T>[];
    final steps = list(value['steps'], ForecastStep.fromJson);
    if (steps.isEmpty) return null;
    return LeaveForecastReport(
      steps: steps,
      booked: list(value['booked'], BookedLeave.fromJson),
    );
  }
}

double? _toDouble(Object? value) => switch (value) {
  final double d => d,
  final int i => i.toDouble(),
  final String s => double.tryParse(s),
  _ => null,
};

/// Asking HR for more days of a leave type.
///
/// Distinct from applying for leave: this does not book time off, it asks for
/// the balance itself to be increased. The handoff notes it is HR-approved
/// rather than manager-approved, which is why the screen says so -- someone
/// expecting their manager to action it would otherwise wait on the wrong
/// person.
class LeaveAllocationRequest {
  const LeaveAllocationRequest({
    required this.leaveTypeId,
    required this.requestedDays,
    required this.reason,
  });

  final int leaveTypeId;
  final double requestedDays;
  final String reason;

  bool get isValid => requestedDays > 0 && reason.trim().isNotEmpty;

  Map<String, dynamic> toJson(int employeeId) => {
    'employee_id': employeeId,
    'leave_type_id': leaveTypeId,
    'requested_days': requestedDays,
    'description': reason.trim(),
  };
}
