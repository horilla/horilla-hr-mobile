/// Keeping what the app shows in step with what the server holds.
///
/// Riverpod keeps what a provider fetched until it is told otherwise. Leave
/// approved, a payslip generated or a request decided all happen on the
/// server while the app sits open, so a screen opened a second time showed the
/// first answer ("Pending", "No payslips yet") until someone pulled to refresh.
///
/// The data stays on screen while the new copy loads, so a refresh never blanks
/// a screen. Providers nobody has read yet are left alone: their first read
/// already fetches fresh data.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../features/approvals/data/approvals_controller.dart';
import '../features/attendance/data/attendance_api.dart';
import '../features/home/data/home_api.dart';
import '../features/leave/data/leave_api.dart';
import '../features/notifications/data/notifications_api.dart';
import '../features/payroll/data/payroll_api.dart';
import '../features/requests/data/requests_api.dart';
import '../features/team/data/team_api.dart';

/// How long the app may be away before coming back counts as a fresh start.
///
/// A tab opened inside the app always reloads, whatever the time; this only
/// spares a quick glance at another app from refetching everything.
const staleAfter = Duration(seconds: 30);

/// Data that changes on the server, per tab, in router order: Home, Time,
/// Requests, Team, Me.
List<List<ProviderOrFamily>> get _byTab => [
  [homeProvider, notificationInboxProvider],
  [attendanceOverviewProvider, leaveOverviewProvider],
  [requestInboxProvider, payslipsProvider],
  [teamTodayProvider, approvalsProvider],
  const [],
];

/// Everything that can change while the app is closed: used on coming back.
void refreshAll(WidgetRef ref) {
  for (final tab in _byTab) {
    for (final provider in tab) {
      ref.invalidate(provider);
    }
  }
}

/// What one tab shows: used when its tab is opened.
void refreshTab(WidgetRef ref, int tab) {
  if (tab < 0 || tab >= _byTab.length) return;
  for (final provider in _byTab[tab]) {
    ref.invalidate(provider);
  }
}

/// Wrap a screen that is pushed over another so that opening it again shows
/// current data, not whatever was loaded the last time.
class RefreshOnOpen extends ConsumerStatefulWidget {
  const RefreshOnOpen({super.key, required this.providers, required this.child});

  final List<ProviderBase<Object?>> providers;
  final Widget child;

  @override
  ConsumerState<RefreshOnOpen> createState() => _RefreshOnOpenState();
}

class _RefreshOnOpenState extends ConsumerState<RefreshOnOpen> {
  @override
  void initState() {
    super.initState();
    // Decided before the screen reads anything: a provider that is not cached
    // yet is about to be fetched by the screen itself.
    final cached = [
      for (final provider in widget.providers)
        if (ref.exists(provider)) provider,
    ];
    if (cached.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final provider in cached) {
        ref.invalidate(provider);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
