import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_primitives.dart';
import '../../../shared/widgets/error_state_card.dart';
import '../data/payroll_api.dart';
import '../data/payroll_models.dart';
import '../../../shared/widgets/app_top_bar.dart';

class PayslipDetailScreen extends ConsumerWidget {
  const PayslipDetailScreen({super.key, required this.payslipId});

  final int payslipId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payslip = ref.watch(payslipProvider(payslipId));
    final symbol = ref.watch(currencySymbolProvider);
    final loaded = payslip.value;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppTopBar(
            title: loaded == null
                ? 'Payslip'
                : DateFormat('MMMM yyyy').format(loaded.summary.endDate),
            onBack: () => context.pop(),
          ),
          Expanded(child: _body(ref, payslip, symbol)),
        ],
      ),
    );
  }

  Widget _body(
    WidgetRef ref,
    AsyncValue<PayslipDetail> payslip,
    String? symbol,
  ) {
    final data = payslip.value;
    if (data != null) return _DetailBody(detail: data, symbol: symbol);

    final error = payslip.error;
    if (error != null) {
      return ErrorStateCard(
        failure: error is ApiFailure ? error : const ApiUnknown(),
        onRetry: () => ref.invalidate(payslipProvider(payslipId)),
      );
    }
    return const _DetailSkeleton();
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({required this.detail, required this.symbol});

  final PayslipDetail detail;
  final String? symbol;

  String _money(double amount) => Money(amount, symbol: symbol).formatted;

  /// The figures the pay was worked out from, in the order the web shows them.
  List<(String, String)> get _workings {
    final summary = detail.summary;
    final partial = detail.partialPayDays ?? 0;
    return [
      if (detail.contractWage != null)
        (
          detail.hourly ? 'Hourly rate' : 'Actual basic pay',
          _money(detail.contractWage!),
        ),
      if (summary.paidDays != null)
        ('Paid days', formatDays(summary.paidDays!)),
      if (summary.unpaidDays != null)
        ('LOP days', formatDays(summary.unpaidDays!)),
      if (partial > 0) ('Partially paid days', formatDays(partial)),
      if (detail.basicPay != null)
        ('Updated basic pay', _money(detail.basicPay!)),
      if (detail.taxableGrossPay != null)
        ('Taxable gross pay', _money(detail.taxableGrossPay!)),
    ];
  }

  /// Basic pay leads the earnings, as on the web; the server keeps it out of
  /// the allowance list.
  List<PayComponent> get _earnings => [
    if (detail.basicPay != null)
      PayComponent(title: 'Basic pay', amount: detail.basicPay!),
    ...detail.earnings,
  ];

  /// Loss of pay already taken off the basic pay. It is not part of the total
  /// deductions, so the web states it in a card of its own, not as a row.
  double? get _adjustment {
    final loss = detail.lossOfPay ?? 0;
    return detail.lossInBasic && loss > 0 ? loss : null;
  }

  /// Loss of pay leads the deductions when it is a deduction of its own.
  List<PayComponent> get _deductions {
    final loss = detail.lossOfPay;
    final leave = detail.leaveDeduction ?? 0;
    return [
      if (loss != null && !detail.lossInBasic)
        PayComponent(title: 'Loss of pay', amount: loss),
      if (leave > 0)
        PayComponent(
          title: 'Leave payment reduction',
          amount: leave,
          note: 'Partially paid leave',
        ),
      ...detail.deductions,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final summary = detail.summary;
    final workings = _workings;
    final earnings = _earnings;
    final deductions = _deductions;
    final adjustment = _adjustment;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.x18,
        AppSpace.screen,
        AppSpace.scrollBottom,
      ),
      children: [
        if (summary.employeeName != null) ...[
          _EmployeeCard(summary: summary),
          const SizedBox(height: AppSpace.x16),
        ],
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EyebrowLabel('Net pay'),
              const SizedBox(height: AppSpace.x10),
              Text(_money(summary.netPay), style: AppText.heroNumber),
              if (summary.bankLast4 != null) ...[
                const SizedBox(height: AppSpace.x6),
                Text('Bank account ••${summary.bankLast4}', style: AppText.meta),
              ],
              if (workings.isNotEmpty) ...[
                const Divider(height: AppSpace.x20, color: AppColors.line2),
                _FactRows(workings),
                if (detail.basicPay != null)
                  Text(
                    'The payslip is calculated on the updated basic pay.',
                    style: AppText.meta,
                  ),
              ],
            ],
          ),
        ),

        if (earnings.isNotEmpty) ...[
          const SizedBox(height: AppSpace.x16),
          _ComponentCard(
            label: 'Earnings',
            labelColor: AppColors.success,
            components: earnings,
            total: summary.grossPay,
            totalLabel: 'Gross pay',
            symbol: symbol,
          ),
        ],

        if (adjustment != null) ...[
          const SizedBox(height: AppSpace.x12),
          _SalaryAdjustments(
            lossOfPay: _money(adjustment),
            days: summary.unpaidDays == null
                ? '—'
                : formatDays(summary.unpaidDays!),
          ),
        ],

        if (deductions.isNotEmpty) ...[
          const SizedBox(height: AppSpace.x12),
          _ComponentCard(
            label: 'Deductions',
            labelColor: AppColors.danger,
            components: deductions,
            total: summary.deduction,
            totalLabel: 'Total deductions',
            symbol: symbol,
          ),
        ],

        const SizedBox(height: AppSpace.x16),
        Text(
          'Paid days are derived from your hour account. If something looks '
          'wrong, raise it with payroll through the helpdesk rather than '
          'here.',
          style: AppText.meta,
        ),
      ],
    );
  }
}

/// What was taken off basic pay before anything else was worked out, in the
/// warning tint so it is not read as one more deduction.
class _SalaryAdjustments extends StatelessWidget {
  const _SalaryAdjustments({required this.lossOfPay, required this.days});

  /// Already formatted, with the currency symbol.
  final String lossOfPay;
  final String days;

  @override
  Widget build(BuildContext context) {
    final head = AppText.meta.copyWith(
      color: AppColors.warning,
      fontWeight: FontWeight.w600,
    );
    const gap = EdgeInsets.only(left: AppSpace.x16);

    return AppCard(
      key: const Key('salaryAdjustments'),
      background: AppColors.warningBg,
      borderColor: AppColors.warningBorder,
      shadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.calendar_month_outlined,
                size: 14,
                color: AppColors.warning,
              ),
              const SizedBox(width: AppSpace.x6),
              const EyebrowLabel(
                'Salary adjustments',
                color: AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.x12),
          Table(
            columnWidths: const {
              0: FlexColumnWidth(),
              1: IntrinsicColumnWidth(),
              2: IntrinsicColumnWidth(),
            },
            children: [
              TableRow(
                children: [
                  Text('Description', style: head),
                  Padding(
                    padding: gap,
                    child: Text('Days', textAlign: TextAlign.end, style: head),
                  ),
                  Padding(
                    padding: gap,
                    child: Text(
                      'Amount',
                      textAlign: TextAlign.end,
                      style: head,
                    ),
                  ),
                ],
              ),
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.x8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Loss of pay (LOP)', style: AppText.body),
                        Text('Deducted from basic pay', style: AppText.meta),
                      ],
                    ),
                  ),
                  Padding(
                    padding: gap.copyWith(top: AppSpace.x8),
                    child: Text(
                      days,
                      textAlign: TextAlign.end,
                      style: AppText.mono.copyWith(fontSize: 12.5),
                    ),
                  ),
                  Padding(
                    padding: gap.copyWith(top: AppSpace.x8),
                    child: Text(
                      lossOfPay,
                      textAlign: TextAlign.end,
                      style: AppText.mono.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Label on the left, value on the right, one pair per line.
class _FactRows extends StatelessWidget {
  const _FactRows(this.rows);

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.x6),
            child: Row(
              children: [
                Expanded(child: Text(label, style: AppText.meta)),
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: AppText.body.copyWith(fontSize: 13.5),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Whose payslip this is, and the period it covers.
class _EmployeeCard extends StatelessWidget {
  const _EmployeeCard({required this.summary});

  final PayslipSummary summary;

  String get _period {
    final start = summary.startDate;
    final end = summary.endDate;
    final from = DateFormat(start.year == end.year ? 'd MMM' : 'd MMM yyyy');
    return '${from.format(start)} – ${DateFormat('d MMM yyyy').format(end)}';
  }

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      if (summary.badgeId != null) ('Badge ID', summary.badgeId!),
      if (summary.department != null) ('Department', summary.department!),
      ('Period', _period),
    ];

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EyebrowLabel('Employee'),
          const SizedBox(height: AppSpace.x8),
          Text(
            summary.employeeName!,
            style: AppText.cardTitle.copyWith(fontSize: 16),
          ),
          const SizedBox(height: AppSpace.x12),
          _FactRows(rows),
        ],
      ),
    );
  }
}

class _ComponentCard extends StatelessWidget {
  const _ComponentCard({
    required this.label,
    required this.labelColor,
    required this.components,
    required this.total,
    required this.totalLabel,
    required this.symbol,
  });

  final String label;
  final Color labelColor;
  final List<PayComponent> components;
  final double total;
  final String totalLabel;
  final String? symbol;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EyebrowLabel(label, color: labelColor),
          const SizedBox(height: AppSpace.x12),
          for (final component in components)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.x10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(component.title, style: AppText.body),
                        if (component.note != null)
                          Text(component.note!, style: AppText.meta),
                      ],
                    ),
                  ),
                  Text(
                    Money(component.amount, symbol: symbol).formatted,
                    style: AppText.mono.copyWith(fontSize: 12.5),
                  ),
                ],
              ),
            ),
          const Divider(height: AppSpace.x12, color: AppColors.line2),
          Row(
            children: [
              Expanded(
                child: Text(
                  totalLabel,
                  style: AppText.cardTitle.copyWith(fontSize: 13.5),
                ),
              ),
              Text(
                Money(total, symbol: symbol).formatted,
                style: AppText.mono.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.x18,
        AppSpace.screen,
        AppSpace.scrollBottom,
      ),
      children: const [
        AppCard.skeleton(height: 130),
        SizedBox(height: AppSpace.x16),
        AppCard.skeleton(height: 180),
      ],
    );
  }
}
