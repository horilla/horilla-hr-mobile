import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_primitives.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../../../shared/widgets/error_state_card.dart';
import '../../../shared/widgets/pressable.dart';
import '../data/roster_api.dart';
import '../data/roster_models.dart';

/// The employee's published roster as a month calendar: every day coloured by
/// what it is, with the shift and its timing for the day tapped below.
class RosterScreen extends ConsumerStatefulWidget {
  const RosterScreen({super.key});

  @override
  ConsumerState<RosterScreen> createState() => _RosterScreenState();
}

class _RosterScreenState extends ConsumerState<RosterScreen> {
  DateTime? _selected;

  @override
  Widget build(BuildContext context) {
    final roster = ref.watch(rosterProvider);
    final month = ref.watch(rosterMonthProvider);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppTopBar(
            title: 'My Roster',
            subtitle: 'Published Shifts Only',
            onBack: () =>
                context.canPop() ? context.pop() : context.go('/time'),
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.brandStrong,
              onRefresh: () async => ref.refresh(rosterProvider.future),
              child: _body(roster, month),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(AsyncValue<RosterWindow> roster, DateTime month) {
    final data = roster.value;
    if (data == null && roster.error != null) {
      final error = roster.error;
      if (isRosterMissing(error)) return const _NotOnThisServer();
      return ErrorStateCard(
        failure: error is ApiFailure ? error : const ApiUnknown(),
        onRetry: () => ref.invalidate(rosterProvider),
      );
    }

    final window = data ?? RosterWindow.empty;
    final today = _dateOnly(DateTime.now());
    final selected = _selected != null && _sameMonth(_selected!, month)
        ? _selected!
        : (_sameMonth(today, month) ? today : month);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.x6,
        AppSpace.screen,
        AppSpace.scrollBottom,
      ),
      children: [
        AppCard(
          padding: const EdgeInsets.all(AppSpace.x12),
          child: Column(
            children: [
              _MonthHeader(
                month: month,
                onShift: (by) {
                  setState(() => _selected = null);
                  ref.read(rosterMonthProvider.notifier).shift(by);
                },
              ),
              const SizedBox(height: AppSpace.x10),
              const _WeekdayRow(),
              const SizedBox(height: AppSpace.x6),
              if (data == null)
                const SizedBox(
                  height: 260,
                  child: Center(
                    child: CircularProgressIndicator(
                      color: AppColors.brandStrong,
                      strokeWidth: 2.5,
                    ),
                  ),
                )
              else
                _MonthGrid(
                  month: month,
                  window: window,
                  today: today,
                  selected: selected,
                  onSelect: (day) => setState(() => _selected = day),
                ),
              const SizedBox(height: AppSpace.x10),
              const _Legend(),
            ],
          ),
        ),
        if (data != null) ...[
          const SizedBox(height: AppSpace.x12),
          _DayCard(date: selected, day: window.on(selected)),
          if (_sameMonth(today, month)) ...[
            const SizedBox(height: AppSpace.x18),
            _Upcoming(window: window, today: today),
          ],
        ],
      ],
    );
  }
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

bool _sameMonth(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month;

bool _sameDay(DateTime a, DateTime b) => _sameMonth(a, b) && a.day == b.day;

/// One colour pair per kind of day, so the grid, the legend and the lists
/// cannot disagree about which is which.
({Color fill, Color ink, String label}) _look(RosterKind kind) =>
    switch (kind) {
      RosterKind.working => (
        fill: AppColors.successBg,
        ink: AppColors.success,
        label: 'Working',
      ),
      RosterKind.weekOff => (
        fill: AppColors.bg2,
        ink: AppColors.ink3,
        label: 'Week Off',
      ),
      RosterKind.holiday => (
        fill: AppColors.warningBg,
        ink: AppColors.warningInk,
        label: 'Holiday',
      ),
    };

/// Shown when the server has no roster to give: an older Horilla than the app.
/// A message rather than an error, because trying again will not help.
class _NotOnThisServer extends StatelessWidget {
  const _NotOnThisServer();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.x18,
        AppSpace.screen,
        AppSpace.scrollBottom,
      ),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EyebrowLabel('Not Available On This Server'),
              const SizedBox(height: AppSpace.x8),
              Text(
                'This Horilla Server Does Not Have A Roster Yet. '
                'Ask Your Admin To Update It, And The Roster Will Show Here.',
                style: AppText.body,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({required this.month, required this.onShift});

  final DateTime month;
  final ValueChanged<int> onShift;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Arrow(
          icon: Icons.chevron_left,
          label: 'Previous Month',
          onTap: () => onShift(-1),
        ),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              DateFormat('MMMM yyyy').format(month),
              textAlign: TextAlign.center,
              style: AppText.cardTitle.copyWith(fontSize: 16),
            ),
          ),
        ),
        _Arrow(
          icon: Icons.chevron_right,
          label: 'Next Month',
          onTap: () => onShift(1),
        ),
      ],
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          width: kMinHitTarget,
          height: kMinHitTarget,
          child: Icon(icon, color: AppColors.ink),
        ),
      ),
    );
  }
}

class _WeekdayRow extends StatelessWidget {
  const _WeekdayRow();

  @override
  Widget build(BuildContext context) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return Row(
      children: [
        for (final name in names)
          Expanded(
            child: Text(
              name.toUpperCase(),
              textAlign: TextAlign.center,
              style: AppText.eyebrow,
            ),
          ),
      ],
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.window,
    required this.today,
    required this.selected,
    required this.onSelect,
  });

  final DateTime month;
  final RosterWindow window;
  final DateTime today;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    // Monday first: DateTime.weekday is 1 for Monday.
    final lead = DateTime(month.year, month.month, 1).weekday - 1;
    final cells = lead + daysInMonth;
    final rows = (cells / 7).ceil();

    return Column(
      children: [
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(child: _cell(row * 7 + col - lead + 1, daysInMonth)),
            ],
          ),
      ],
    );
  }

  Widget _cell(int dayNumber, int daysInMonth) {
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox(height: 56);
    }
    final date = DateTime(month.year, month.month, dayNumber);
    final day = window.on(date);
    final look = day == null ? null : _look(day.kind);
    final isSelected = _sameDay(date, selected);
    final isToday = _sameDay(date, today);

    return Semantics(
      button: true,
      selected: isSelected,
      label:
          '${DateFormat('EEEE d MMMM').format(date)}, '
          '${look?.label ?? 'No Data'}'
          '${day?.timing == null ? '' : ', ${day!.timing}'}',
      excludeSemantics: true,
      child: Pressable(
        onTap: () => onSelect(date),
        child: Container(
          height: 56,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: look?.fill ?? Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadii.tile - 4),
            border: Border.all(
              color: isSelected
                  ? AppColors.ink
                  : isToday
                  ? AppColors.brandStrong
                  : Colors.transparent,
              width: isSelected || isToday ? 1.5 : 0,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$dayNumber',
                style: AppText.mono.copyWith(
                  fontSize: 13,
                  fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                  color: look?.ink ?? AppColors.ink4,
                ),
              ),
              if (day != null && day.isWorking && day.start != null)
                Text(
                  day.start!,
                  style: AppText.mono.copyWith(
                    fontSize: 9,
                    color: look!.ink,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpace.x12,
      runSpacing: AppSpace.x6,
      children: [
        for (final kind in RosterKind.values)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: _look(kind).fill,
                  border: Border.all(color: _look(kind).ink, width: 1),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: AppSpace.x6),
              Text(_look(kind).label, style: AppText.meta),
            ],
          ),
      ],
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.date, required this.day});

  final DateTime date;
  final RosterDay? day;

  @override
  Widget build(BuildContext context) {
    final day = this.day;
    final look = day == null ? null : _look(day.kind);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  DateFormat('EEEE, d MMMM').format(date),
                  style: AppText.cardTitle,
                ),
              ),
              if (look != null) _KindChip(look: look),
            ],
          ),
          const SizedBox(height: AppSpace.x12),
          if (day == null)
            Text('Nothing Is Published For This Day.', style: AppText.body)
          else if (day.isWorking) ...[
            Text(day.shift ?? 'Shift', style: AppText.cardTitle),
            const SizedBox(height: AppSpace.x4),
            Text(
              day.timing ?? 'No Timing Set',
              style: AppText.statValue.copyWith(fontSize: 22),
            ),
            const SizedBox(height: AppSpace.x8),
            Text(
              [
                if (day.isNight) 'Night Shift, Ends The Next Morning',
                if (day.minHours != null) 'Minimum ${day.minHours} Hours',
              ].join(' · '),
              style: AppText.meta,
            ),
            if (day.unscheduled) ...[
              const SizedBox(height: AppSpace.x8),
              Text(
                'This Shift Has No Schedule For This Weekday. Check With Your Manager.',
                style: AppText.meta.copyWith(color: AppColors.warningInk),
              ),
            ],
          ] else
            Text(
              day.holidayName ?? 'You Are Not Scheduled To Work.',
              style: AppText.body,
            ),
        ],
      ),
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({required this.look});

  final ({Color fill, Color ink, String label}) look;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: look.fill,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(
        look.label.toUpperCase(),
        style: AppText.statusChip.copyWith(color: look.ink),
      ),
    );
  }
}

class _Upcoming extends StatelessWidget {
  const _Upcoming({required this.window, required this.today});

  final RosterWindow window;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final next = window.days
        .where((d) => !d.date.isBefore(today))
        .take(14)
        .toList();
    if (next.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Next 14 Days',
          style: AppText.cardTitle.copyWith(
            fontSize: 13.5,
            color: AppColors.ink2,
          ),
        ),
        const SizedBox(height: AppSpace.x10),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < next.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppColors.line2),
                _UpcomingRow(day: next[i], isToday: _sameDay(next[i].date, today)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _UpcomingRow extends StatelessWidget {
  const _UpcomingRow({required this.day, required this.isToday});

  final RosterDay day;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final look = _look(day.kind);
    final detail = day.isWorking
        ? '${day.shift ?? 'Shift'} · ${day.timing ?? 'No Timing Set'}'
        : day.holidayName ?? look.label;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.x16,
        vertical: AppSpace.x12,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isToday ? 'TODAY' : DateFormat('EEE').format(day.date).toUpperCase(),
                  style: AppText.eyebrow.copyWith(
                    color: isToday ? AppColors.brandStrong : AppColors.ink4,
                  ),
                ),
                Text(
                  DateFormat('d MMM').format(day.date),
                  style: AppText.mono.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: look.ink, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpace.x10),
          Expanded(child: Text(detail, style: AppText.body)),
        ],
      ),
    );
  }
}
