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
import '../../features/home/data/home_api.dart';
import '../../features/leave/data/leave_api.dart';
import '../../features/notifications/data/notifications_api.dart';
import '../../features/payroll/data/payroll_api.dart';
import '../../features/requests/data/requests_api.dart';
import '../../features/team/data/team_api.dart';

void resetUserData(Ref ref) {
  ref.invalidate(homeProvider);
  ref.invalidate(attendanceOverviewProvider);
  ref.invalidate(attendanceMonthProvider);
  ref.invalidate(leaveOverviewProvider);
  ref.invalidate(approvalsProvider);
  ref.invalidate(requestInboxProvider);
  ref.invalidate(shiftOptionsProvider);
  ref.invalidate(workTypeOptionsProvider);
  ref.invalidate(assetCategoryOptionsProvider);
  ref.invalidate(notificationInboxProvider);
  ref.invalidate(announcementsProvider);
  ref.invalidate(announcementProvider);
  ref.invalidate(attachmentBytesProvider);
  ref.invalidate(directoryProvider);
  ref.invalidate(directorySearchProvider);
  ref.invalidate(personalInfoProvider);
  ref.invalidate(payslipsProvider);
  ref.invalidate(payslipSearchProvider);
  ref.invalidate(payslipProvider);
  ref.invalidate(teamTodayProvider);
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
