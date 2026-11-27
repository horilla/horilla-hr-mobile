import 'package:dio/dio.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/auth_interceptor.dart';
import '../../../core/api/server_mode.dart';
import 'auth_models.dart';

/// Which Horilla servers the app talks to, and how it tells them apart.
///
/// Two modes (see [ServerMode]). Horilla 2.1.8 and later carry the mobile API
/// -- refresh tokens, a capabilities manifest, /mobile/home/ -- and run in
/// full mode. Everything older that still speaks the REST API runs in compat
/// mode: Horilla 1.4 to 1.6.1, and 2.0.0 to 2.1.7, which lack the same three
/// things. The app does not need to know which of those it has reached; it
/// only needs to know which mode to use.
///
/// Lowest `/health/` API contract the app can talk to in full mode.
///
/// `/health/` deliberately does not report the release string. It is
/// unauthenticated, and published advisories name exact patched versions, so
/// handing the patch level to anyone who asks turns a scan into a list of
/// which advisories apply to that host. `product` answers "is this Horilla"
/// and `api` answers "can I talk to it"; neither narrows an install to a
/// patch level. The exact version arrives after sign-in, in capabilities.
const int kMinimumApiContract = 1;

class AuthApi {
  AuthApi(this._client);

  final ApiClient _client;

  /// Confirms a host is a Horilla server, and decides which mode it needs,
  /// *before* any credentials are sent.
  ///
  /// The reason this runs first: without it a typo'd hostname comes back as
  /// "invalid credentials", which sends people off checking a password when
  /// the address is what is wrong.
  ///
  /// Every Horilla release from 1.3 on answers `/health/` with
  /// `{"status": "ok"}`; 2.1.8 and later add `product` and `api`. So the pair
  /// is what separates full mode from compat, and no second probe is needed:
  /// Horilla 1 and early Horilla 2 are handled the same way.
  Future<ServerMode> probe(String host) async {
    final body = await _get(host, '/health/');

    if (body is! Map || body['status'] != 'ok') {
      throw const ApiIncompatibleServer();
    }

    final info = body is Map<String, dynamic>
        ? ServerInfo.fromJson(body)
        : null;
    if (info == null) return ServerMode.compat;
    if (info.apiContract < kMinimumApiContract) {
      throw ApiIncompatibleServer(
        'This server speaks Horilla API contract ${info.apiContract}. The app '
        'needs contract $kMinimumApiContract or newer.',
      );
    }
    return ServerMode.full;
  }

  /// Turns away compat-mode servers too old to run the app's screens.
  ///
  /// Horilla 1.3 is the one release that answers sign-in correctly but has no
  /// personal attendance list (`attendance/my-attendance/` arrived in 1.4.0).
  /// Checked with the new token, before anything is stored, so a rejection
  /// leaves no half-session behind. Only a 404 rejects: any other failure
  /// here is a reason to try the app, not to refuse it.
  Future<void> checkCompatMinimum(String host, String accessToken) async {
    final Response<dynamic> response;
    try {
      response = await _client.dio.get<dynamic>(
        '$host${ServerMode.compat.prefix}/attendance/my-attendance/',
        options: Options(
          extra: {AuthInterceptor.skipAuthKey: true},
          headers: {'Authorization': 'Bearer $accessToken'},
          validateStatus: (_) => true,
        ),
      );
    } on DioException {
      return;
    }
    if (response.statusCode == 404) {
      throw const ApiIncompatibleServer(
        'This server runs a Horilla release older than 1.4. The app needs '
        'Horilla 1.4 or newer.',
      );
    }
  }

  /// Builds [Capabilities] for a compat-mode server, which has no manifest.
  ///
  /// Mirrors the server-side rules full mode uses (horilla_api's
  /// capabilities.py), so one person gets the same role and permissions
  /// whichever kind of server they sign in to:
  ///
  /// * `hrexec` -- superuser or `employee.change_employee`. `check-user-level`
  ///   calls `has_perm`, which is true for a superuser, so one probe covers
  ///   both halves.
  /// * `manager` -- has direct reports: `employee/manager-check/` is v1's
  ///   form of `is_reportingmanager`.
  /// * permissions -- the same permission strings, asked one at a time.
  ///
  /// Every probe that does not answer 200 reads as "not allowed", including
  /// one missing from an older release. Hiding a screen costs less than
  /// showing one whose every action fails.
  Future<Capabilities> compatCapabilities(
    String host,
    String accessToken,
  ) async {
    final base = '$host${ServerMode.compat.prefix}';
    Future<bool> allowed(String path, [Map<String, dynamic>? query]) async {
      try {
        final response = await _client.dio.get<dynamic>(
          '$base$path',
          queryParameters: query,
          options: Options(
            extra: {AuthInterceptor.skipAuthKey: true},
            headers: {'Authorization': 'Bearer $accessToken'},
            validateStatus: (_) => true,
          ),
        );
        return response.statusCode == 200;
      } on DioException {
        return false;
      }
    }

    Future<bool> has(String perm) =>
        allowed('/base/check-user-level', {'perm': perm});

    final checks = await Future.wait([
      allowed('/employee/manager-check/'),
      has('employee.change_employee'),
      has('leave.change_leaverequest'),
      has('attendance.change_attendance'),
      has('base.change_shiftrequest'),
      has('payroll.view_payslip'),
    ]);
    final [
      isManager,
      editEmployee,
      approveLeave,
      approveAttendance,
      approveShift,
      viewPayslip,
    ] = checks;

    return Capabilities(
      role: editEmployee
          ? 'hrexec'
          : isManager
          ? 'manager'
          : 'employee',
      permissions: {
        'approve_leave': approveLeave,
        'approve_attendance': approveAttendance,
        'approve_shift_request': approveShift,
        'view_team': isManager,
        'edit_employee': editEmployee,
        'view_payslip': viewPayslip,
        // These servers have the admin's "allow profile edit" switch but no
        // API to read it, and their employee API does not enforce it. Off,
        // as in full mode's default, so the app cannot quietly bypass a lock
        // the web respects.
        'edit_own_profile': false,
      },
      features: const {},
    );
  }

  Future<Object?> _get(String host, String path) async {
    try {
      final response = await _client.dio.get<dynamic>(
        '$host$path',
        options: Options(
          extra: {AuthInterceptor.skipAuthKey: true},
          // A wrong host often answers with something; inspect it rather than
          // letting the status alone raise.
          validateStatus: (_) => true,
        ),
      );
      return response.data;
    } on DioException catch (e) {
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiNetwork();
    }
  }

  Future<SignInResult> signIn({
    required String host,
    required ServerMode mode,
    required String username,
    required String password,
  }) async {
    try {
      final response = await _client.dio.post<dynamic>(
        '$host${mode.prefix}/auth/login/',
        data: {'username': username, 'password': password},
        options: Options(extra: {AuthInterceptor.skipAuthKey: true}),
      );

      final body = response.data;
      final result = body is Map<String, dynamic>
          ? SignInResult.fromJson(body)
          : null;
      if (result == null) throw const ApiIncompatibleServer();
      return result;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      // No login route here: /health/ answered like Horilla, but this is not
      // a Horilla API. Say so, rather than an unexplained "not found".
      if (status == 404) throw const ApiIncompatibleServer();
      // Horilla 1.6.0 shipped its login view without AllowAny, so a sign-in
      // -- which by definition carries no token -- is refused with DRF's
      // "credentials were not provided". 1.6.1 fixed it. Left alone this
      // would read as a wrong password, which it is not.
      final body = e.response?.data;
      final detail = body is Map ? body['detail'] : null;
      if (status == 403 &&
          detail is String &&
          detail.contains('credentials were not provided')) {
        throw const ApiIncompatibleServer(
          'This server runs Horilla 1.6.0, which has a sign-in bug. Update '
          'it to 1.6.1 or newer to use the app.',
        );
      }
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }
}
