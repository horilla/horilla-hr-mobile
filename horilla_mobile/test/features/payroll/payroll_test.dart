/// Payroll: money formatting and payslip parsing.
///
/// Money is the one place in this app where a rendering mistake is
/// immediately visible and immediately alarming, so the formatter gets the
/// most attention -- particularly the currency symbol, which is per-install
/// and must never be guessed.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/auth/data/auth_models.dart';
import 'package:horilla_mobile/features/payroll/data/payroll_models.dart';

void main() {
  group('money formatting', () {
    test('thousands are grouped', () {
      expect(const Money(86420).formatted, '86,420');
      expect(const Money(1234567).formatted, '1,234,567');
      expect(const Money(999).formatted, '999');
      expect(const Money(1000).formatted, '1,000');
    });

    test('whole amounts do not carry empty decimals', () {
      expect(const Money(4000).formatted, '4,000');
      expect(const Money(0).formatted, '0');
    });

    test('real decimals are kept', () {
      expect(const Money(1234.5).formatted, '1,234.50');
      expect(const Money(99.99).formatted, '99.99');
    });

    test('negatives keep their sign outside the digits', () {
      expect(const Money(-1500).formatted, '-1,500');
    });

    test('unrounded server floats round to cents', () {
      // pay_head_data holds raw floats such as 3333.3333333333335.
      expect(const Money(3333.3333333333335).formatted, '3,333.33');
      expect(const Money(21666.666666666668).formatted, '21,666.67');
    });

    test('a fraction that rounds up carries into the whole part', () {
      expect(const Money(2999.9999).formatted, '3,000');
      expect(const Money(100.996).formatted, '101');
      expect(const Money(-0.001).formatted, '0');
    });

    test('the symbol is used when the server provides one', () {
      expect(const Money(86420, symbol: r'$').formatted, r'$86,420');
      expect(const Money(86420, symbol: '₹').formatted, '₹86,420');
      expect(const Money(86420, symbol: '€').formatted, '€86,420');
    });

    test('an unknown currency renders the number alone, never a guess', () {
      // PayrollSettings.currency_symbol is per-install and defaults to '$'.
      // Showing a payslip in the wrong currency is worse than showing none.
      expect(const Money(86420).formatted, '86,420');
      expect(const Money(86420, symbol: '').formatted, '86,420');
    });
  });

  group('capabilities carry the currency', () {
    test('a symbol is read when present', () {
      final caps = Capabilities.fromJson({
        'role': 'employee',
        'permissions': const {},
        'features': const {},
        'currency_symbol': '₹',
      });
      expect(caps.currencySymbol, '₹');
    });

    test('absence stays null rather than defaulting', () {
      final caps = Capabilities.fromJson({
        'role': 'employee',
        'permissions': const {},
        'features': const {},
      });
      expect(caps.currencySymbol, isNull);
    });

    test('an empty string is treated as absent', () {
      final caps = Capabilities.fromJson({
        'role': 'employee',
        'permissions': const {},
        'features': const {},
        'currency_symbol': '',
      });
      expect(caps.currencySymbol, isNull);
    });
  });

  group('payslip parsing', () {
    Map<String, dynamic> body({Object? payHead}) => {
      'id': 7,
      'start_date': '2026-08-01',
      'end_date': '2026-08-31',
      'net_pay': 86420.0,
      'gross_pay': 102000.0,
      'deduction': 15580.0,
      'basic_pay': 60000.0,
      'pay_head_data': ?payHead,
    };

    test('a summary parses the money fields', () {
      final summary = PayslipSummary.fromJson(body())!;
      expect(summary.id, 7);
      expect(summary.netPay, 86420.0);
      expect(summary.grossPay, 102000.0);
    });

    test('a payslip without dates is discarded rather than half-rendered', () {
      expect(PayslipSummary.fromJson({'id': 7, 'net_pay': 100}), isNull);
    });

    test('earnings and deductions come out of pay_head_data', () {
      final detail = PayslipDetail.fromJson(
        body(
          payHead: {
            'allowances': [
              {'title': 'House rent', 'amount': 20000},
              {'title': 'Travel', 'amount': 5000},
            ],
            'deductions': [
              {'title': 'Provident fund', 'amount': 7200},
            ],
          },
        ),
      )!;

      expect(detail.earnings.length, 2);
      expect(detail.earnings.first.title, 'House rent');
      expect(detail.deductions.length, 1);
    });

    test('the several deduction buckets are merged into one list', () {
      // The server splits these by when they apply; the payslip shows one
      // list, because that is what the printed payslip shows.
      final detail = PayslipDetail.fromJson(
        body(
          payHead: {
            'deductions': [
              {'title': 'A', 'amount': 1},
            ],
            'basic_pay_deductions': [
              {'title': 'B', 'amount': 2},
            ],
            'post_tax_deductions': [
              {'title': 'C', 'amount': 3},
            ],
          },
        ),
      )!;

      expect(detail.deductions.map((d) => d.title), ['A', 'B', 'C']);
    });

    test('a missing pay_head_data yields empty lists, not a crash', () {
      final detail = PayslipDetail.fromJson(body())!;
      expect(detail.earnings, isEmpty);
      expect(detail.deductions, isEmpty);
      expect(detail.summary.netPay, 86420.0);
    });

    test('paid days, LOP and the bank mask come from the payload', () {
      final summary = PayslipSummary.fromJson(
        body(payHead: {'paid_days': 21, 'unpaid_days': 0})
          ..['bank_account_check_number'] = 'HDFC00004821',
      )!;

      expect(summary.daysLine, 'Paid days 21 · LOP 0');
      expect(summary.bankLast4, '4821');
    });

    test('a short account number is not masked into a guess', () {
      final summary = PayslipSummary.fromJson(
        body()..['bank_account_check_number'] = '12',
      )!;
      expect(summary.bankLast4, isNull);
      expect(summary.daysLine, isNull);
    });

    test('the employee comes from the payload: name, badge and department', () {
      final summary = PayslipSummary.fromJson(
        body()
          ..['employee_first_name'] = 'Priya'
          ..['employee_last_name'] = 'Raman'
          ..['badge_id'] = 'PEP001'
          ..['department_name'] = 'Finance',
      )!;

      expect(summary.employeeName, 'Priya Raman');
      expect(summary.badgeId, 'PEP001');
      expect(summary.department, 'Finance');
    });

    test('a name with only one part is still a name', () {
      final summary = PayslipSummary.fromJson(
        body()
          ..['employee_first_name'] = 'Priya'
          ..['employee_last_name'] = '',
      )!;
      expect(summary.employeeName, 'Priya');
    });

    test('no employee in the payload leaves the fields empty', () {
      final summary = PayslipSummary.fromJson(
        body()
          ..['employee_first_name'] = ' '
          ..['badge_id'] = null,
      )!;

      expect(summary.employeeName, isNull);
      expect(summary.badgeId, isNull);
      expect(summary.department, isNull);
    });

    test('tax and net deduction buckets are part of the one list', () {
      final detail = PayslipDetail.fromJson(
        body(
          payHead: {
            'tax_deductions': [
              {'title': 'Federal tax', 'amount': 9260},
            ],
            'net_deductions': [
              {'title': 'Loan', 'amount': 1000},
            ],
          },
        ),
      )!;

      expect(detail.deductions.map((d) => d.title), ['Federal tax', 'Loan']);
    });

    test('basic pay, loss of pay and the pay workings come from the payload', () {
      final detail = PayslipDetail.fromJson(
        body(
          payHead: {
            'contract_wage': 70000.0,
            'loss_of_pay': 3333.33,
            'taxable_gross_pay': 19291.67,
            'partial_pay_days': 2,
            'custom_leave_deduction': 150.0,
            'lop_reflected_in_basic': true,
          },
        ),
      )!;

      expect(detail.basicPay, 60000.0, reason: 'the payslip field wins');
      expect(detail.contractWage, 70000.0, reason: 'falls back to pay_head_data');
      expect(detail.lossOfPay, 3333.33);
      expect(detail.taxableGrossPay, 19291.67);
      expect(detail.partialPayDays, 2);
      expect(detail.leaveDeduction, 150.0);
      expect(detail.lossInBasic, isTrue);
    });

    test('taxable gross pay may arrive wrapped in a map', () {
      final detail = PayslipDetail.fromJson(
        body(
          payHead: {
            'taxable_gross_pay': {'taxable_gross_pay': 35848.5},
          },
        ),
      )!;
      expect(detail.taxableGrossPay, 35848.5);
    });

    test('an hourly contract is told apart by its regular hours label', () {
      bool hourly(Object? label) => PayslipDetail.fromJson(
        body(payHead: {'regular_hours_label': label}),
      )!.hourly;

      expect(hourly('160h 0m'), isTrue);
      expect(hourly(null), isFalse);
      expect(hourly(' '), isFalse);
    });

    test('loss of pay the server did not send stays unknown, not zero', () {
      final detail = PayslipDetail.fromJson(body(payHead: {'paid_days': 20}))!;
      expect(detail.lossOfPay, isNull);
      expect(detail.lossInBasic, isFalse);
    });

    test('a malformed component is skipped, not rendered blank', () {
      final detail = PayslipDetail.fromJson(
        body(
          payHead: {
            'allowances': [
              {'title': 'Good', 'amount': 100},
              {'amount': 50},
              {'title': 'No amount'},
              'nonsense',
            ],
          },
        ),
      )!;

      expect(detail.earnings.length, 1);
      expect(detail.earnings.single.title, 'Good');
    });
  });
}
