/// Which app screen a notification's web link stands for.
library;

/// Where to go, and whether to stack it over the current screen.
typedef AppRoute = ({String path, bool push});

final _ticketDetail = RegExp(r'^/helpdesk/ticket-detail/(\d+)/?$');
final _ticketList = RegExp(r'^/helpdesk/ticket-(view|pipeline)/?$');
final _faceSettings = RegExp(r'/face-detection-settings/?$');

/// The app screen for a server-side [redirect] path, or null when the app has none.
AppRoute? appRouteFor(String? redirect) {
  if (redirect == null) return null;
  final parts = redirect.split('?');
  final path = parts.first;
  if (_faceSettings.hasMatch(path)) {
    // The employee is told their request was decided; a manager is told one is waiting.
    final own = parts.length > 1 && parts[1].contains('registration=1');
    return (
      path: own ? '/me/face-registration' : '/me/face-approvals',
      push: true,
    );
  }
  final ticket = _ticketDetail.firstMatch(path);
  if (ticket != null) {
    return (path: '/requests/helpdesk/${ticket.group(1)}', push: true);
  }
  if (_ticketList.hasMatch(path)) {
    return (path: '/requests/helpdesk', push: false);
  }
  return null;
}
