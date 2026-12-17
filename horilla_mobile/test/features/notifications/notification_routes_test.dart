import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/notifications/data/notification_routes.dart';

void main() {
  test('a ticket link opens that ticket on top of the current screen', () {
    final route = appRouteFor('/helpdesk/ticket-detail/42/');
    expect(route?.path, '/requests/helpdesk/42');
    expect(route?.push, isTrue);
  });

  test('the ticket list link opens the helpdesk', () {
    final route = appRouteFor('/helpdesk/ticket-view/');
    expect(route?.path, '/requests/helpdesk');
    expect(route?.push, isFalse);
  });

  test('a query string or missing slash does not matter', () {
    expect(
      appRouteFor('/helpdesk/ticket-detail/7?x=1')?.path,
      '/requests/helpdesk/7',
    );
  });

  test('a face request link takes a manager to the requests', () {
    final route = appRouteFor('/attendance/face-detection-settings/');
    expect(route?.path, '/me/face-approvals');
    expect(route?.push, isTrue);
  });

  test('the employee\'s own face link takes them to their registration', () {
    final route = appRouteFor(
      '/attendance/face-detection-settings/?registration=1',
    );
    expect(route?.path, '/me/face-registration');
  });

  test('links the app has no screen for are left alone', () {
    expect(appRouteFor('/leave/request-view/'), isNull);
    expect(appRouteFor('/helpdesk/ticket-detail/abc/'), isNull);
    expect(appRouteFor(null), isNull);
  });
}
