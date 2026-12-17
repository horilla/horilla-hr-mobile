/// A punch that carries a live face check, and what a face refusal looks like.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/api_client.dart';
import 'package:horilla_mobile/core/api/api_failure.dart';
import 'package:horilla_mobile/core/auth/session.dart';
import 'package:horilla_mobile/core/auth/token_store.dart';
import 'package:horilla_mobile/features/facedetection/data/face_models.dart';
import 'package:horilla_mobile/features/punch/data/punch_controller.dart';

class _Tokens implements TokenStore {
  @override
  Future<void> clear() async {}

  @override
  Future<StoredSession?> read() async => null;

  @override
  Future<void> write(StoredSession session) async {}
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);

  final int status;
  final String body;
  RequestOptions? seen;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen = options;
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

ProviderContainer _container(_Adapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  final container = ProviderContainer(
    overrides: [
      apiClientProvider.overrideWithValue(
        ApiClient(tokenStore: _Tokens(), onSessionLost: () {}, dio: dio),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

final _frames = FaceFrames(
  neutral: Uint8List.fromList([1, 2, 3]),
  turned: Uint8List.fromList([4, 5, 6]),
  challenge: 'one-time',
);

void main() {
  test('the two photos and the challenge go with the punch', () async {
    final adapter = _Adapter(200, '{"message":"Clocked-In"}');
    await _container(adapter)
        .read(punchControllerProvider)
        .submit(const PunchPreparation(isClockingIn: true), face: _frames);

    expect(adapter.seen!.uri.path, endsWith('/attendance/clock-in/'));
    final form = adapter.seen!.data as FormData;
    final fields = {for (final f in form.fields) f.key: f.value};
    final files = form.files.map((f) => f.key).toList();
    expect(fields['face_challenge'], 'one-time');
    expect(files, containsAll(['face_image', 'face_image_turn']));
  });

  test('a punch with no face check is sent as it always was', () async {
    final adapter = _Adapter(200, '{"message":"Clocked-In"}');
    await _container(adapter)
        .read(punchControllerProvider)
        .submit(const PunchPreparation(isClockingIn: true));

    expect(adapter.seen!.data, isA<Map>());
  });

  test('a face refusal keeps its code', () async {
    final adapter = _Adapter(
      400,
      '{"error":"Your Face Did Not Match.","code":"face_mismatch"}',
    );
    expect(
      () => _container(adapter)
          .read(punchControllerProvider)
          .submit(const PunchPreparation(isClockingIn: true), face: _frames),
      throwsA(
        isA<FaceRefusal>().having((e) => e.code, 'code', 'face_mismatch'),
      ),
    );
  });

  test('a refusal that is not about faces stays an ordinary failure', () async {
    final adapter = _Adapter(400, '{"message":"Outside the geofence"}');
    expect(
      () => _container(adapter)
          .read(punchControllerProvider)
          .submit(const PunchPreparation(isClockingIn: true)),
      throwsA(isA<ApiFailure>()),
    );
  });
}
