/// Payroll models.
library;

/// How money is rendered.
///
/// The symbol is *not* hardcoded. `PayrollSettings.currency_symbol` defaults
/// to `$` server-side and is configured per install, so assuming any
/// particular currency would be wrong for most of them -- and a payslip
/// showing the wrong currency is worse than one showing none.
///
/// The payslip endpoints do not currently return it (only the PDF view's
/// context does), so until the API carries it this falls back to rendering
/// the number alone rather than guessing.
class Money {
  const Money(this.amount, {this.symbol});

  final double amount;
  final String? symbol;

  String get formatted {
    final value = _grouped(amount);
    return symbol == null || symbol!.isEmpty ? value : '$symbol$value';
  }

  /// Thousands separators, two decimals only when they carry information.
  ///
  /// Rounds to whole cents first; splitting the float and rounding its
  /// fraction would turn 2999.9999 into "2,999.100".
  static String _grouped(double value) {
    final cents = (value.abs() * 100).round();
    final whole = cents ~/ 100;
    final fraction = cents % 100;

    final digits = whole.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }

    final text = fraction > 0
        ? '$buffer.${fraction.toString().padLeft(2, '0')}'
        : buffer.toString();
    return cents > 0 && value < 0 ? '-$text' : text;
  }
}

/// One line of the earnings or deductions breakdown.
class PayComponent {
  const PayComponent({required this.title, required this.amount, this.note});

  final String title;
  final double amount;

  /// A short explanation shown under the title, when the line needs one.
  final String? note;

  static PayComponent? fromJson(Object? value) {
    if (value is! Map) return null;
    final title = value['title'] ?? value['name'];
    final amount = _toDouble(value['amount']);
    if (title is! String || title.isEmpty || amount == null) return null;
    return PayComponent(title: title, amount: amount);
  }
}

class PayslipSummary {
  const PayslipSummary({
    required this.id,
    required this.startDate,
    required this.endDate,
    required this.netPay,
    required this.grossPay,
    required this.deduction,
    this.status,
    this.paidDays,
    this.unpaidDays,
    this.bankLast4,
    this.employeeName,
    this.badgeId,
    this.department,
  });

  final int id;
  final DateTime startDate;
  final DateTime endDate;
  final double netPay;
  final double grossPay;
  final double deduction;
  final String? status;

  /// Whose payslip this is. Payroll staff see everyone's, so a row without a
  /// name cannot be told apart from the next one. Null when the server does
  /// not say.
  final String? employeeName;
  final String? badgeId;
  final String? department;

  /// From `pay_head_data`. Absent when the server did not compute them.
  final double? paidDays;
  final double? unpaidDays;

  /// Last four digits only. The API sends the whole account number; the rest
  /// is dropped here so a payslip never holds it.
  final String? bankLast4;

  static PayslipSummary? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final start = value['start_date'];
    final end = value['end_date'];
    final startDate = start is String ? DateTime.tryParse(start) : null;
    final endDate = end is String ? DateTime.tryParse(end) : null;
    if (startDate == null || endDate == null) return null;

    final head = value['pay_head_data'];
    final data = head is Map ? head : const {};

    return PayslipSummary(
      id: value['id'] is int ? value['id'] as int : 0,
      startDate: startDate,
      endDate: endDate,
      netPay: _toDouble(value['net_pay']) ?? 0,
      grossPay: _toDouble(value['gross_pay']) ?? 0,
      deduction: _toDouble(value['deduction']) ?? 0,
      status: value['status'] is String ? value['status'] as String : null,
      paidDays: _toDouble(data['paid_days']),
      unpaidDays: _toDouble(data['unpaid_days']),
      bankLast4: _last4(value['bank_account_check_number']),
      employeeName: _fullName(
        value['employee_first_name'],
        value['employee_last_name'],
      ),
      badgeId: _text(value['badge_id']),
      department: _text(value['department_name']),
    );
  }

  /// "Paid days 21 · LOP 0", or null when the server sent neither number.
  String? get daysLine {
    if (paidDays == null && unpaidDays == null) return null;
    final parts = <String>[
      if (paidDays != null) 'Paid days ${formatDays(paidDays!)}',
      if (unpaidDays != null) 'LOP ${formatDays(unpaidDays!)}',
    ];
    return parts.join(' · ');
  }
}

/// A payslip with its component breakdown, from `pay_head_data`.
class PayslipDetail {
  const PayslipDetail({
    required this.summary,
    required this.earnings,
    required this.deductions,
    this.basicPay,
    this.contractWage,
    this.lossOfPay,
    this.taxableGrossPay,
    this.partialPayDays,
    this.leaveDeduction,
    this.hourly = false,
    this.lossInBasic = false,
  });

  final PayslipSummary summary;

  /// Allowances only. Basic pay is not in this list; it comes as [basicPay].
  final List<PayComponent> earnings;
  final List<PayComponent> deductions;

  /// The basic pay the payslip was calculated on, after loss of pay.
  final double? basicPay;

  /// The contract wage before loss of pay. For an [hourly] contract this is
  /// the rate per hour, not a basic pay.
  final double? contractWage;
  final double? lossOfPay;
  final double? taxableGrossPay;
  final double? partialPayDays;

  /// Pay cut for days on a partially paid leave type.
  final double? leaveDeduction;
  final bool hourly;

  /// Loss of pay is already taken off [basicPay], so the total deductions do
  /// not include it again.
  final bool lossInBasic;

  static PayslipDetail? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final summary = PayslipSummary.fromJson(value);
    if (summary == null) return null;

    final head = value['pay_head_data'];
    final data = head is Map<String, dynamic> ? head : const {};

    return PayslipDetail(
      summary: summary,
      earnings: _components(data['allowances']),
      deductions: [
        ..._components(data['deductions']),
        ..._components(data['basic_pay_deductions']),
        ..._components(data['gross_pay_deductions']),
        ..._components(data['pretax_deductions']),
        ..._components(data['post_tax_deductions']),
        ..._components(data['tax_deductions']),
        ..._components(data['net_deductions']),
      ],
      basicPay: _toDouble(value['basic_pay']) ?? _toDouble(data['basic_pay']),
      contractWage:
          _toDouble(value['contract_wage']) ?? _toDouble(data['contract_wage']),
      lossOfPay: _toDouble(data['loss_of_pay']),
      taxableGrossPay: _toDouble(
        data['taxable_gross_pay'] is Map
            ? (data['taxable_gross_pay'] as Map)['taxable_gross_pay']
            : data['taxable_gross_pay'],
      ),
      partialPayDays: _toDouble(data['partial_pay_days']),
      leaveDeduction: _toDouble(data['custom_leave_deduction']),
      hourly: _text(data['regular_hours_label']) != null,
      lossInBasic: data['lop_reflected_in_basic'] == true,
    );
  }

  static List<PayComponent> _components(Object? value) {
    if (value is! List) return const [];
    return value.map(PayComponent.fromJson).whereType<PayComponent>().toList();
  }
}

/// One page of the payslip list, and whether the server has more after it.
class PayslipPage {
  const PayslipPage({required this.items, required this.hasMore, this.total});

  final List<PayslipSummary> items;
  final bool hasMore;

  /// How many payslips match in all, when the server says.
  final int? total;
}

String? _text(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

String? _fullName(Object? first, Object? last) {
  final name = [_text(first), _text(last)].whereType<String>().join(' ');
  return name.isEmpty ? null : name;
}

/// Last four digits of an account number. Anything shorter is not a mask.
String? _last4(Object? value) {
  if (value is! String) return null;
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 4) return null;
  return digits.substring(digits.length - 4);
}

/// "21" for whole days, "10.5" for a half day.
String formatDays(double value) =>
    value == value.roundToDouble() ? value.round().toString() : '$value';

double? _toDouble(Object? value) => switch (value) {
  final double d => d,
  final int i => i.toDouble(),
  final String s => double.tryParse(s),
  _ => null,
};
