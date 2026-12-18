/// The face endpoints.
///
/// Routed outside /api/v1/ entirely: `facedetection/apps.py` mounts its own
/// urls.py directly onto the root urlconf as `api/facedetection/`. The app's
/// Dio instance has its base URL pinned to `<host>/api/v1`, so these calls pass
/// an absolute URL to bypass it, while still going through the same
/// auth/retry/error interceptors.
///
/// The server is the only authority: it matches faces, decides who may
/// register, and refuses punches. Nothing here is a security check.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/auth/session.dart';
import 'face_models.dart';

class FacedetectionApi {
  FacedetectionApi(this._dio, this._host);

  final Dio _dio;
  final String _host;

  String _url(String path) => '$_host/api/facedetection/$path';

  /// Runs [call], turning a face refusal into [FaceRefusal] and anything else
  /// into the app's usual [ApiFailure].
  Future<T> _run<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      final refusal = FaceRefusal.fromResponse(e.response);
      if (refusal != null) throw refusal;
      final failure = e.error;
      throw failure is ApiFailure ? failure : const ApiUnknown();
    }
  }

  Future<FaceStatus> status() => _run(() async {
    final response = await _dio.get<dynamic>(_url('status/'));
    return FaceStatus.fromJson(response.data);
  });

  /// A one-time prompt for a live check. [purpose] is `register` or `punch`.
  Future<String> challenge(String purpose) => _run(() async {
    final response = await _dio.get<dynamic>(
      _url('challenge/'),
      queryParameters: {'purpose': purpose},
    );
    final data = response.data;
    final token = data is Map ? data['challenge'] : null;
    if (token is! String) throw const ApiUnknown();
    return token;
  });

  /// Registers the face. [grant] is the one-time token from [authorize].
  Future<FaceStatus> register(FaceFrames frames, {String? grant}) =>
      _run(() async {
        final response = await _dio.post<dynamic>(
          _url('setup/'),
          data: FormData.fromMap({
            'image': MultipartFile.fromBytes(
              frames.neutral,
              filename: 'face.jpg',
            ),
            'image_turn': MultipartFile.fromBytes(
              frames.turned,
              filename: 'face_turn.jpg',
            ),
            if (frames.turnedOther != null)
              'image_turn_other': MultipartFile.fromBytes(
                frames.turnedOther!,
                filename: 'face_turn_other.jpg',
              ),
            'challenge': frames.challenge,
            'grant': ?grant,
          }),
        );
        return FaceStatus.fromJson(response.data);
      });

  /// Asks the server where the face is in one raw grey camera frame. Used only
  /// when the phone's detector fails; nothing is stored.
  Future<FaceProbe> probe(
    Uint8List gray, {
    required int width,
    required int height,
    required int rotation,
  }) => _run(() async {
    final response = await _dio.post<dynamic>(
      _url('probe/'),
      queryParameters: {'w': width, 'h': height, 'rot': rotation},
      data: gray,
      options: Options(contentType: 'application/octet-stream'),
    );
    return FaceProbe.fromJson(response.data) ?? (throw const ApiUnknown());
  });

  Future<FaceStatus> requestRegistration() => _run(() async {
    final response = await _dio.post<dynamic>(_url('registration/request/'));
    return FaceStatus.fromJson(response.data);
  });

  /// A manager signs in on this phone. The password is sent once, over the
  /// session's connection, and never kept. With [requestId] (the scan waiting
  /// for verification) the registration is finished; without it a one-time
  /// grant comes back.
  Future<FaceAuthorization> authorize({
    required String username,
    required String password,
    int? requestId,
  }) => _run(() async {
    final response = await _dio.post<dynamic>(
      _url('registration/authorize/'),
      data: {
        'username': username,
        'password': password,
        'request_id': ?requestId,
      },
    );
    return FaceAuthorization.fromJson(response.data) ??
        (throw const ApiUnknown());
  });

  /// A one-time prompt for the manager's own live check on this phone.
  Future<String> authorizeChallenge(String username) => _run(() async {
    final response = await _dio.post<dynamic>(
      _url('registration/authorize-challenge/'),
      data: {'username': username},
    );
    final data = response.data;
    final token = data is Map ? data['challenge'] : null;
    if (token is! String) throw const ApiUnknown();
    return token;
  });

  /// A manager proves who they are with their own face. The server matches it
  /// to the manager's registered face; the answer is as for [authorize].
  Future<FaceAuthorization> authorizeWithFace({
    required String username,
    required FaceFrames frames,
    int? requestId,
  }) => _run(() async {
    final response = await _dio.post<dynamic>(
      _url('registration/authorize/'),
      data: FormData.fromMap({
        'username': username,
        'face_image': MultipartFile.fromBytes(
          frames.neutral,
          filename: 'face.jpg',
        ),
        'face_image_turn': MultipartFile.fromBytes(
          frames.turned,
          filename: 'face_turn.jpg',
        ),
        'challenge': frames.challenge,
        'request_id': ?requestId,
      }),
    );
    return FaceAuthorization.fromJson(response.data) ??
        (throw const ApiUnknown());
  });

  Future<List<PendingRegistration>> pending() => _run(() async {
    final response = await _dio.get<dynamic>(_url('registration/pending/'));
    final data = response.data;
    final rows = data is Map && data['results'] is List
        ? data['results'] as List
        : const [];
    return rows
        .map(PendingRegistration.fromJson)
        .whereType<PendingRegistration>()
        .toList();
  });

  /// The face photo a request carries, for the manager deciding it.
  Future<Uint8List> requestPhoto(int id) => _run(() async {
    final response = await _dio.get<List<int>>(
      _url('registration/$id/photo/'),
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data ?? const []);
  });

  Future<void> decide(int id, {required bool approve}) => _run(() async {
    await _dio.post<dynamic>(
      _url('registration/$id/decide/'),
      data: {'approve': approve},
    );
  });
}

final facedetectionApiProvider = Provider<FacedetectionApi>((ref) {
  final session = ref.watch(sessionProvider);
  return FacedetectionApi(
    ref.watch(apiClientProvider).dio,
    session?.host ?? '',
  );
});

/// The signed-in employee's face status. Anything that goes wrong -- no
/// session, an older server without these endpoints -- reads as "off".
final faceStatusProvider = FutureProvider<FaceStatus>((ref) async {
  if (ref.watch(sessionProvider) == null) return FaceStatus.off;
  try {
    return await ref.watch(facedetectionApiProvider).status();
  } catch (_) {
    return FaceStatus.off;
  }
});

/// Registration requests waiting for the signed-in manager.
final requestPhotoProvider = FutureProvider.autoDispose.family<Uint8List, int>(
  (ref, id) => ref.watch(facedetectionApiProvider).requestPhoto(id),
);

final pendingRegistrationsProvider =
    FutureProvider.autoDispose<List<PendingRegistration>>(
      (ref) => ref.watch(facedetectionApiProvider).pending(),
    );
