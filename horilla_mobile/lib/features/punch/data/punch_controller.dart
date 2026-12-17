/// Preparing and submitting a punch.
///
/// The whole flow lives here rather than in the widget so it can be tested
/// without hardware: read a position, work out where that is relative to the
/// fence, then submit. Only [LocationService] touches the device, and it is
/// injected.
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/auth/session.dart';
import '../../attendance/data/attendance_api.dart';
import '../../facedetection/data/face_models.dart';
import '../../home/data/home_api.dart';
import '../../home/data/home_models.dart';
import 'geofence.dart';
import 'location_service.dart';

/// What the confirm screen knows before anyone taps.
@immutable
class PunchPreparation {
  const PunchPreparation({
    required this.isClockingIn,
    this.coordinates,
    this.fence,
    this.locationFailure,
    this.geofence,
    this.face = FaceStatus.off,
  });

  /// Whether this punch needs a face check, as the server said when the screen opened.
  final FaceStatus face;

  /// The fence the server described when the screen opened, which may differ
  /// from what Home last showed: an administrator can change it at any time.
  final GeofenceState? geofence;

  final bool isClockingIn;
  final Coordinates? coordinates;
  final FencePosition? fence;
  final LocationFailure? locationFailure;

  /// Whether the punch button should be live.
  ///
  /// The handoff requires the fence state to be resolved before the button
  /// enables. Where a fence is enforced and the person is outside it, the app
  /// does not offer a button that the server will refuse -- being told "no"
  /// before tapping is better than after.
  bool get canSubmit {
    if (locationFailure != null) return false;
    if (fence == null) return true; // no fence configured, or not required
    return fence!.isInside;
  }

  String? get blockedReason {
    if (locationFailure != null) return locationFailure!.message;
    if (fence != null && !fence!.isInside) {
      final action = isClockingIn ? 'in' : 'out';
      if (fence!.severalSites && fence!.siteName != null) {
        return 'You are ${formatDistance(fence!.metresOutside)} from the '
            'nearest place you can clock $action from (${fence!.siteName}). '
            'Move closer to clock $action.';
      }
      return 'You are ${formatDistance(fence!.metresOutside)} outside your '
          'workplace. Move closer to clock $action.';
    }
    return null;
  }
}

class PunchController {
  PunchController(this._ref);

  final Ref _ref;

  /// Reads a position and evaluates it against the fence.
  ///
  /// A location failure is returned rather than thrown: the screen still has
  /// something to render, and the person still needs to be told which of the
  /// several location problems they have.
  Future<PunchPreparation> prepare({
    required bool isClockingIn,
    required GeofenceState geofence,
  }) async {
    // Home's copy may be minutes old and the fence may have changed since:
    // ask again now, and fall back to it only when the server cannot be asked.
    final current = await _currentHome(geofence);
    geofence = current.geofence;
    final face = current.face;
    final places = geofence.placesFor(clockingIn: isClockingIn);
    if (places.isEmpty) {
      // No fence, so no reason to ask for a location the server will not use.
      return PunchPreparation(
        isClockingIn: isClockingIn,
        geofence: geofence,
        face: face,
      );
    }

    try {
      final coordinates = await _ref.read(locationServiceProvider).current();
      return PunchPreparation(
        isClockingIn: isClockingIn,
        coordinates: coordinates,
        geofence: geofence,
        face: face,
        fence: evaluateSites(
          sites: places,
          latitude: coordinates.latitude,
          longitude: coordinates.longitude,
        ),
      );
    } on LocationFailure catch (failure) {
      return PunchPreparation(
        isClockingIn: isClockingIn,
        locationFailure: failure,
        geofence: geofence,
        face: face,
      );
    }
  }

  Future<({GeofenceState geofence, FaceStatus face})> _currentHome(
    GeofenceState fallback,
  ) async {
    try {
      final home = await _ref.read(homeApiProvider).fetch();
      return (geofence: home.geofence, face: home.face);
    } catch (_) {
      return (geofence: fallback, face: FaceStatus.off);
    }
  }

  /// Sends the punch, then drops the screens whose data it just changed.
  ///
  /// [face] is the live check's two photos when the server wants one; they go
  /// with the punch and the server alone decides whether they pass.
  Future<void> submit(PunchPreparation preparation, {FaceFrames? face}) async {
    final dio = _ref.read(apiClientProvider).dio;
    final path = preparation.isClockingIn
        ? '/attendance/clock-in/'
        : '/attendance/clock-out/';

    try {
      final fields = <String, dynamic>{
        // Sent when there is a fence; the server re-checks them and is the
        // authority. Omitted entirely when there is no fence, rather than
        // sent as nulls the server would have to interpret.
        if (preparation.coordinates != null) ...{
          'latitude': preparation.coordinates!.latitude,
          'longitude': preparation.coordinates!.longitude,
        },
      };
      final response = await dio.post<dynamic>(
        path,
        data: face == null
            ? fields
            : FormData.fromMap({
                ...fields,
                'face_image': MultipartFile.fromBytes(
                  face.neutral,
                  filename: 'face.jpg',
                ),
                'face_image_turn': MultipartFile.fromBytes(
                  face.turned,
                  filename: 'face_turn.jpg',
                ),
                'face_challenge': face.challenge,
              }),
      );
      // Clock-in answers 200 with {"error": "..."} when the employee has no
      // work information. That is a refusal, not a saved punch.
      final body = response.data;
      final refused = body is Map ? body['error'] : null;
      if (refused is String && refused.trim().isNotEmpty) {
        throw ApiUnknown(refused.trim());
      }
    } on DioException catch (e) {
      final refusal = FaceRefusal.fromResponse(e.response);
      if (refusal != null && refusal.code.startsWith('face_')) throw refusal;
      final failure = e.error;
      final apiFailure = failure is ApiFailure ? failure : const ApiUnknown();
      // Clock-out's API calls the web view. That view writes the punch, then
      // renders an HTML fragment on a request that has no cookies, and the
      // render throws. The API reports that throw as 400 "Already clocked-out"
      // even though the punch was just saved — which is the banner people see
      // when the hold finishes. Whether they are still clocked in is the fact.
      final savedDespiteError =
          !preparation.isClockingIn &&
          apiFailure.message == 'Already clocked-out' &&
          !await _stillClockedIn();
      if (!savedDespiteError) throw apiFailure;
    }

    // Home and attendance both show punch state; neither is right any more.
    _ref.invalidate(homeProvider);
    _ref.invalidate(attendanceOverviewProvider);
  }

  /// True when a fresh home read still has an open punch.
  ///
  /// A failed read stays "still in": claiming a checkout we could not confirm
  /// is worse than leaving the error on screen.
  Future<bool> _stillClockedIn() async {
    try {
      final home = await _ref.read(homeApiProvider).fetch();
      return home.punch.isClockedIn;
    } on ApiFailure {
      return true;
    }
  }
}

final punchControllerProvider = Provider<PunchController>(PunchController.new);
