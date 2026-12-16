/// Forgets everything fetched for the signed-in person.
///
/// Riverpod keeps what a provider fetched until it is told otherwise. Without
/// this, signing out and signing in as someone else showed the first person's
/// Home, attendance, leave, payslips and the rest until each was refreshed.
/// Every provider that holds a person's own data belongs in this list: a new
/// one that is left out will show the previous account's data after a new
/// sign-in.
library;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/announcements/data/announcements_api.dart';
import '../../features/approvals/data/approvals_controller.dart';
import '../../features/attendance/data/attendance_api.dart';
import '../../features/employee/data/employee_api.dart';
import '../../features/employee/data/profile_api.dart';
import '../../features/helpdesk/data/helpdesk_api.dart';
import '../../features/home/data/home_api.dart';
import '../../features/leave/data/leave_api.dart';
import '../../features/notifications/data/notifications_api.dart';
import '../../features/payroll/data/payroll_api.dart';
import '../../features/requests/data/requests_api.dart';
import '../../features/team/data/team_api.dart';

void resetUserData(Ref ref) {
  // Through the container, not `ref`: the session provider calls this, and in
  // debug builds `ref.invalidate` refuses any provider that depends on the
  // caller (Home watches the session), which made sign-in throw "circular
  // dependency" outside release builds.
  final container = ref.container;
  container.invalidate(homeProvider);
  container.invalidate(attendanceOverviewProvider);
  container.invalidate(attendanceMonthProvider);
  container.invalidate(leaveOverviewProvider);
  container.invalidate(approvalsProvider);
  container.invalidate(requestInboxProvider);
  container.invalidate(shiftOptionsProvider);
  container.invalidate(workTypeOptionsProvider);
  container.invalidate(assetCategoryOptionsProvider);
  container.invalidate(notificationInboxProvider);
  container.invalidate(announcementsProvider);
  container.invalidate(announcementProvider);
  container.invalidate(attachmentBytesProvider);
  container.invalidate(directoryProvider);
  container.invalidate(directorySearchProvider);
  container.invalidate(personalInfoProvider);
  container.invalidate(payslipsProvider);
  container.invalidate(payslipSearchProvider);
  container.invalidate(payslipProvider);
  container.invalidate(teamTodayProvider);
  container.invalidate(ticketsProvider);
  container.invalidate(ticketProvider);
  container.invalidate(ticketCommentsProvider);
  container.invalidate(ticketOptionsProvider);
}

/// [resetUserData] once the screen that was showing the data has left.
///
/// Used on sign-out: invalidating while Home is still on screen would make it
/// fetch again at once, with no token.
void resetUserDataAfterFrame(Ref ref) {
  final binding = SchedulerBinding.instance;
  binding.addPostFrameCallback((_) {
    try {
      resetUserData(ref);
    } catch (_) {
      // The container was disposed meanwhile: nothing is left to reset.
    }
  });
  binding.scheduleFrame();
}
