/// What the face endpoints say, and the things the screens pass between them.
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Where an employee stands with their registered face.
enum FaceRegistration {
  notRegistered,
  requested,
  inProgress,
  registered,
  failed,
  reregistrationRequired;

  static FaceRegistration parse(Object? value) => switch (value) {
    'requested' => requested,
    'in_progress' => inProgress,
    'registered' => registered,
    'failed' => failed,
    'reregistration_required' => reregistrationRequired,
    _ => notRegistered,
  };
}

/// Face detection as it stands for the signed-in employee right now. The server
/// decides every field; the app only shows them and acts on them.
@immutable
class FaceStatus {
  const FaceStatus({
    this.enabled = false,
    this.required = false,
    this.registration = FaceRegistration.notRegistered,
    this.statusLabel = '',
    this.canRegister = false,
    this.authorizationRequired = false,
    this.authorizationMethod = 'assisted',
    this.webBlocked = false,
    this.bypass = false,
    this.canAuthorize = false,
    this.authorizePassword = true,
    this.authorizeFace = true,
    this.pendingVerificationId,
    this.approveOnMobile = true,
  });

  /// Face detection is off, or the server has none.
  static const off = FaceStatus();

  final bool enabled;

  /// This person must pass a face check to punch.
  final bool required;
  final FaceRegistration registration;
  final String statusLabel;

  /// Capturing a face is allowed right now (authorization, if needed, is in place).
  final bool canRegister;
  final bool authorizationRequired;

  /// `assisted` (a manager signs in on this phone) or `request` (a manager approves later).
  final String authorizationMethod;
  final bool webBlocked;

  /// A manager lifted the face check for a while.
  final bool bypass;

  /// This person may authorize or approve other people's registration.
  final bool canAuthorize;

  /// A manager may authorize with their password, their own face, or either.
  final bool authorizePassword;
  final bool authorizeFace;

  /// A scan taken here that a manager still has to verify (manager-assisted).
  final int? pendingVerificationId;

  /// The company lets requests be approved from the app.
  final bool approveOnMobile;

  bool get isRegistered => registration == FaceRegistration.registered;
  bool get assisted => authorizationMethod != 'request';

  static FaceStatus fromJson(Object? json) {
    if (json is! Map || json['enabled'] != true) return off;
    return FaceStatus(
      enabled: true,
      required: json['required'] == true,
      registration: FaceRegistration.parse(json['status']),
      statusLabel: json['status_label'] is String
          ? json['status_label'] as String
          : '',
      canRegister: json['can_register'] == true,
      authorizationRequired: json['authorization_required'] == true,
      authorizationMethod: json['authorization_method'] == 'request'
          ? 'request'
          : 'assisted',
      webBlocked: json['web_blocked'] == true,
      bypass: json['bypass'] == true,
      canAuthorize: json['can_authorize'] == true,
      authorizePassword: json['authorize_password'] != false,
      authorizeFace: json['authorize_face'] != false,
      pendingVerificationId: json['pending_verification'] is Map
          ? (json['pending_verification'] as Map)['id'] as int?
          : null,
      approveOnMobile: json['approve_on_mobile'] != false,
    );
  }
}

/// What a manager's sign-in or face check on this phone came to: a one-time
/// grant for a capture to follow, or the registration finished.
@immutable
class FaceAuthorization {
  const FaceAuthorization({this.grant, this.registered = false});

  final String? grant;
  final bool registered;

  static FaceAuthorization? fromJson(Object? json) {
    if (json is! Map) return null;
    final grant = json['grant'];
    if (grant is String) return FaceAuthorization(grant: grant);
    if (json['registered'] == true) {
      return const FaceAuthorization(registered: true);
    }
    return null;
  }
}

/// A refusal from the face endpoints, with the server's stable [code].
class FaceRefusal implements Exception {
  const FaceRefusal(this.code, this.message);

  final String code;
  final String message;

  /// The refusal in a failed response, or null when it carries none.
  static FaceRefusal? fromResponse(Response<dynamic>? response) {
    final body = response?.data;
    if (body is! Map) return null;
    final code = body['code'];
    final message = body['error'] ?? body['message'];
    if (code is! String || message is! String) return null;
    return FaceRefusal(code, message);
  }

  bool get notRegistered => code == 'face_not_registered';

  @override
  String toString() => 'FaceRefusal($code): $message';
}

/// The two photos of one live check (facing the camera, then head turned) and
/// the server's one-time challenge they answer.
@immutable
class FaceFrames {
  const FaceFrames({
    required this.neutral,
    required this.turned,
    required this.challenge,
    this.turnedOther,
  });

  final Uint8List neutral;
  final Uint8List turned;

  /// The head turned the other way; registration takes three photos.
  final Uint8List? turnedOther;
  final String challenge;
}

/// What the server saw in one camera frame, used when the phone's own
/// detector cannot be relied on.
@immutable
class FaceProbe {
  const FaceProbe({
    required this.faces,
    this.size = 0,
    this.x = 0.5,
    this.y = 0.5,
    this.yaw = 0,
    this.rotation = 0,
  });

  final int faces;

  /// Face width as a share of the frame width, and its centre, all 0..1.
  final double size;
  final double x;
  final double y;

  /// Head turn in roughly degrees, either sign.
  final double yaw;

  /// The clockwise turn that made the frame upright.
  final int rotation;

  static FaceProbe? fromJson(Object? json) {
    if (json is! Map || json['faces'] is! int) return null;
    double number(String key, double fallback) =>
        json[key] is num ? (json[key] as num).toDouble() : fallback;
    return FaceProbe(
      faces: json['faces'] as int,
      size: number('size', 0),
      x: number('x', 0.5),
      y: number('y', 0.5),
      yaw: number('yaw', 0),
      rotation: json['rotation'] is int ? json['rotation'] as int : 0,
    );
  }
}

/// A registration request waiting for a manager.
@immutable
class PendingRegistration {
  const PendingRegistration({
    required this.id,
    required this.employee,
    this.requestedAt,
    this.hasPhoto = false,
  });

  final int id;
  final String employee;
  final DateTime? requestedAt;

  /// The request carries the face the employee scanned, which the manager can look at.
  final bool hasPhoto;

  static PendingRegistration? fromJson(Object? json) {
    if (json is! Map || json['id'] is! int) return null;
    final at = json['requested_at'];
    return PendingRegistration(
      id: json['id'] as int,
      employee: json['employee'] is String ? json['employee'] as String : '',
      requestedAt: at is String ? DateTime.tryParse(at) : null,
      hasPhoto: json['has_photo'] == true,
    );
  }
}
