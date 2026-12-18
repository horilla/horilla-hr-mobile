/// What the face endpoints say, parsed: the status block, a refusal's code, pending requests.
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/features/facedetection/data/face_models.dart';

void main() {
  group('FaceStatus', () {
    test('anything but an enabled block reads as off', () {
      expect(FaceStatus.fromJson(null).enabled, isFalse);
      expect(FaceStatus.fromJson({'enabled': false}).enabled, isFalse);
      expect(FaceStatus.fromJson('nonsense').enabled, isFalse);
    });

    test('reads the server\'s answer as it is', () {
      final status = FaceStatus.fromJson({
        'enabled': true,
        'required': true,
        'status': 'in_progress',
        'status_label': 'Registration In Progress',
        'can_register': true,
        'authorization_required': true,
        'authorization_method': 'request',
        'web_blocked': true,
        'bypass': false,
        'can_authorize': true,
      });
      expect(status.registration, FaceRegistration.inProgress);
      expect(status.required, isTrue);
      expect(status.canRegister, isTrue);
      expect(status.assisted, isFalse);
      expect(status.webBlocked, isTrue);
      expect(status.canAuthorize, isTrue);
      expect(status.isRegistered, isFalse);
    });

    test('an unknown state is not a registered face', () {
      final status = FaceStatus.fromJson({'enabled': true, 'status': 'new'});
      expect(status.registration, FaceRegistration.notRegistered);
      expect(status.isRegistered, isFalse);
    });

    test('manager sign-in is the default method', () {
      expect(FaceStatus.fromJson({'enabled': true}).assisted, isTrue);
    });

    test(
      'a scan waiting for a manager is read, and approval defaults to the app',
      () {
        final plain = FaceStatus.fromJson({'enabled': true});
        expect(plain.pendingVerificationId, isNull);
        expect(plain.approveOnMobile, isTrue);
        final waiting = FaceStatus.fromJson({
          'enabled': true,
          'pending_verification': {'id': 7, 'expires_in': 900},
          'approve_on_mobile': false,
        });
        expect(waiting.pendingVerificationId, 7);
        expect(waiting.approveOnMobile, isFalse);
      },
    );

    test('a manager check ends in a grant or a finished registration', () {
      expect(FaceAuthorization.fromJson({'grant': 'abc'})?.grant, 'abc');
      expect(
        FaceAuthorization.fromJson({'registered': true})?.registered,
        isTrue,
      );
      expect(FaceAuthorization.fromJson({'detail': 'x'}), isNull);
    });

    test('a manager may authorize by password and by face unless told not', () {
      final both = FaceStatus.fromJson({'enabled': true});
      expect(both.authorizePassword && both.authorizeFace, isTrue);
      final faceOnly = FaceStatus.fromJson({
        'enabled': true,
        'authorize_password': false,
        'authorize_face': true,
      });
      expect(faceOnly.authorizePassword, isFalse);
      expect(faceOnly.authorizeFace, isTrue);
    });
  });

  group('FaceRefusal', () {
    Response<dynamic> body(Object? data) => Response<dynamic>(
      requestOptions: RequestOptions(path: '/x'),
      data: data,
    );

    test('is read from the code and message of a failed response', () {
      final refusal = FaceRefusal.fromResponse(
        body({'error': 'No match.', 'code': 'face_mismatch'}),
      );
      expect(refusal!.code, 'face_mismatch');
      expect(refusal.message, 'No match.');
      expect(refusal.notRegistered, isFalse);
    });

    test('knows when the face is not registered', () {
      final refusal = FaceRefusal.fromResponse(
        body({'message': 'Register first.', 'code': 'face_not_registered'}),
      );
      expect(refusal!.notRegistered, isTrue);
    });

    test('a response with no code is not a face refusal', () {
      expect(FaceRefusal.fromResponse(body({'error': 'Nope'})), isNull);
      expect(FaceRefusal.fromResponse(body('text')), isNull);
      expect(FaceRefusal.fromResponse(null), isNull);
    });
  });

  test('a pending request needs an id', () {
    expect(PendingRegistration.fromJson({'employee': 'A'}), isNull);
    final item = PendingRegistration.fromJson({
      'id': 4,
      'employee': 'Alice Doe',
      'requested_at': '2026-12-16T10:00:00Z',
    });
    expect(item!.id, 4);
    expect(item.employee, 'Alice Doe');
    expect(item.requestedAt, isNotNull);
    expect(item.hasPhoto, isFalse);
  });

  test('a pending request says when it carries a face photo', () {
    final item = PendingRegistration.fromJson({
      'id': 5,
      'employee': 'Emily Carter',
      'has_photo': true,
    });
    expect(item!.hasPhoto, isTrue);
  });

  group('FaceProbe', () {
    test('reads what the server saw', () {
      final probe = FaceProbe.fromJson({
        'faces': 1,
        'size': 0.4,
        'x': 0.45,
        'y': 0.55,
        'yaw': -18.5,
        'rotation': 270,
      })!;
      expect(probe.faces, 1);
      expect(probe.size, 0.4);
      expect(probe.yaw, -18.5);
      expect(probe.rotation, 270);
    });

    test('a frame with no face reads as none, and junk as nothing', () {
      expect(FaceProbe.fromJson({'faces': 0})!.faces, 0);
      expect(FaceProbe.fromJson({'faces': 'x'}), isNull);
      expect(FaceProbe.fromJson(null), isNull);
    });
  });
}
