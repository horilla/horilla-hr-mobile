import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/tokens.dart';
import '../data/leave_models.dart';
import 'leave_screen.dart' show formatDays;

/// The working behind a leave's verdict, as the web's forecast table shows
/// it: the balance now, each reset on the way to the last day with the balance
/// right after it, what is already booked, and what is left after this leave.
///
/// Only HR and managers are sent it, so this opens only for them.
Future<void> showLeaveForecast(
  BuildContext context, {
  required LeaveForecast forecast,
  required String leaveType,
  required String range,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.88,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.hero)),
    ),
    builder: (context) => LeaveForecastSheet(
      forecast: forecast,
      leaveType: leaveType,
      range: range,
    ),
  );
}

class LeaveForecastSheet extends StatelessWidget {
  const LeaveForecastSheet({
    super.key,
    required this.forecast,
    required this.leaveType,
    required this.range,
  });

  final LeaveForecast forecast;
  final String leaveType;
  final String range;

  static String _count(double n) => '${formatDays(n)} ${n == 1 ? 'day' : 'days'}';

  @override
  Widget build(BuildContext context) {
    final report = forecast.report!;
    final short = forecast.kind == LeaveForecastKind.short;
    final left = forecast.left ?? 0;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.x20,
          0,
          AppSpace.x20,
          AppSpace.x28,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Leave forecast',
                style: AppText.appBarTitle.copyWith(fontSize: 18),
              ),
            ),
            const SizedBox(height: AppSpace.x4),
            Text(
              '$leaveType · $range · ${_count(forecast.requestedDays)}',
              style: AppText.meta,
            ),
            const SizedBox(height: AppSpace.x14),
            _StepTable(steps: report.steps),
            if (report.steps.any(
              (s) => s.event == ForecastEvent.reset && s.dueNow,
            )) ...[
              const SizedBox(height: AppSpace.x8),
              Text(
                'A reset marked "Not yet applied" has passed its date without '
                'running. It is applied the next time the leave reset job runs.',
                style: AppText.meta,
              ),
            ],
            if (report.booked.isNotEmpty) ...[
              const SizedBox(height: AppSpace.x16),
              const _Eyebrow('Already booked'),
              const SizedBox(height: AppSpace.x6),
              for (final booked in report.booked) _BookedRow(booked: booked),
            ],
            const SizedBox(height: AppSpace.x16),
            if (forecast.pending > 0)
              _SumRow(
                label: 'Waiting requests',
                value: '−${formatDays(forecast.pending)}',
              ),
            _SumRow(
              label: 'This request',
              value: '−${formatDays(forecast.requestedDays)}',
            ),
            const SizedBox(height: AppSpace.x8),
            _Result(
              label: short ? 'Short by' : 'Left after this leave',
              value: formatDays(short ? forecast.shortBy : left),
              short: short,
            ),
            const SizedBox(height: AppSpace.x6),
            Text(_note(), style: AppText.meta),
          ],
        ),
      ),
    );
  }

  String _note() {
    switch (forecast.kind) {
      case LeaveForecastKind.short:
        return 'Not enough balance even after the forecast, so this request '
            'cannot be saved.';
      case LeaveForecastKind.okForecast:
        final reset = forecast.resetOn;
        return reset == null
            ? 'Approving brings the balance forward to a later cycle.'
            : 'Approving brings the balance forward to the cycle starting on '
                  '${DateFormat('d MMM yyyy').format(reset)}.';
      case LeaveForecastKind.okNow:
        // The leave comes off the balance held now; the resets listed refill
        // what is left, and "left after this leave" is counted after them.
        final refilled = forecast.refilledOn;
        final leftNow = forecast.leftNow;
        if (refilled == null || leftNow == null) {
          return 'Counted against the current balance.';
        }
        return 'Counted against the current balance, which leaves '
            '${formatDays(leftNow < 0 ? 0 : leftNow)} for now. The balance '
            'left after this leave is counted after the reset on '
            '${DateFormat('d MMM yyyy').format(refilled)}.';
    }
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppText.cardTitle.copyWith(fontSize: 13, fontWeight: FontWeight.w800),
  );
}

/// Date, event, the cycle's days, what was carried, the balance.
class _StepTable extends StatelessWidget {
  const _StepTable({required this.steps});

  final List<ForecastStep> steps;

  static String _event(ForecastStep step) => switch (step.event) {
    ForecastEvent.now => 'Balance now',
    ForecastEvent.reset => step.dueNow ? 'Reset (due now)' : 'Reset',
    ForecastEvent.expiry => 'Carry forward expiry',
  };

  /// The event; under a late reset the day it was meant for, and under one
  /// that has not run yet a flag saying so.
  static Widget _eventCell(ForecastStep step, TextStyle cell) {
    final meant = step.scheduled;
    final notApplied = step.event == ForecastEvent.reset && step.dueNow;
    if (meant == null && !notApplied) return Text(_event(step), style: cell);
    final small = AppText.meta.copyWith(fontSize: 10.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_event(step), style: cell),
        if (meant != null)
          Text('Scheduled ${DateFormat('d MMM yyyy').format(meant)}', style: small),
        if (notApplied)
          Text(
            'Not yet applied',
            style: small.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.warningInk,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final head = AppText.meta.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      color: AppColors.ink3,
    );
    final cell = AppText.body.copyWith(fontSize: 12.5);
    final fmt = DateFormat('d MMM yyyy');

    Widget pad(Widget child, {bool end = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
      child: Align(
        alignment: end
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: child,
      ),
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.tile),
        border: Border.all(color: AppColors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(1.95),
          1: FlexColumnWidth(3),
          2: FlexColumnWidth(1),
          3: FlexColumnWidth(1.2),
          4: FlexColumnWidth(1.3),
        },
        border: const TableBorder(
          horizontalInside: BorderSide(color: AppColors.cardBorder),
        ),
        children: [
          TableRow(
            decoration: const BoxDecoration(color: AppColors.bg),
            children: [
              pad(Text('Date', style: head)),
              pad(Text('Event', style: head)),
              pad(Text('Leave', style: head), end: true),
              pad(Text('Carried', style: head), end: true),
              pad(Text('Balance', style: head), end: true),
            ],
          ),
          for (final step in steps)
            TableRow(
              children: [
                pad(Text(fmt.format(step.date), style: cell)),
                pad(_eventCell(step, cell)),
                pad(Text(formatDays(step.allowance), style: cell), end: true),
                pad(
                  Text(formatDays(step.carryforward), style: cell),
                  end: true,
                ),
                pad(
                  Text(
                    formatDays(step.balance),
                    style: cell.copyWith(fontWeight: FontWeight.w800),
                  ),
                  end: true,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _BookedRow extends StatelessWidget {
  const _BookedRow({required this.booked});

  final BookedLeave booked;

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM yyyy');
    final dates = booked.startDate == booked.endDate
        ? fmt.format(booked.startDate)
        : '${fmt.format(booked.startDate)} – ${fmt.format(booked.endDate)}';
    final status = [
      booked.status == LeaveStatus.approved ? 'Approved' : 'Waiting',
      if (booked.forecasted) 'Forecasted',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(dates, style: AppText.body.copyWith(fontSize: 12.5)),
          ),
          Text(
            '${LeaveForecastSheet._count(booked.days)} · $status',
            style: AppText.meta,
          ),
        ],
      ),
    );
  }
}

class _SumRow extends StatelessWidget {
  const _SumRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: AppText.body.copyWith(fontSize: 13)),
        ),
        Text(
          value,
          style: AppText.mono.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _Result extends StatelessWidget {
  const _Result({
    required this.label,
    required this.value,
    required this.short,
  });

  final String label;
  final String value;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final ink = short ? AppColors.danger : AppColors.success;
    return Semantics(
      container: true,
      label: '$label $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: short ? AppColors.dangerBg : AppColors.successBg,
          borderRadius: BorderRadius.circular(AppRadii.tile),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: AppText.cardTitle.copyWith(fontSize: 13.5, color: ink),
              ),
            ),
            Text(
              value,
              style: AppText.mono.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
