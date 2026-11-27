/// The plumbing that lets one app talk to Horilla 1 and Horilla 2: which API
/// prefix a session uses, that the choice survives a restart with the token,
/// and that a Horilla 1 server's expired-token 403 ends the session instead
/// of masquerading as a permission error.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:horilla_mobile/core/api/api_client.dart';
import 'package:horilla_mobile/core/api/api_failure.dart';
import 'package:horilla_mobile/core/api/auth_interceptor.dart';
import 'package:horilla_mobile/core/api/error_interceptor.dart';
import 'package:horilla_mobile/core/api/server_mode.dart';
import 'package:horilla_mobile/core/auth/token_store.dart';

class _MemoryTokenStore implements TokenStore {
  _MemoryTokenStore(this._session);
  StoredSession? _session;

  @override
  Future<StoredSession?> read() async => _session;
  @override
  Future<void> write(StoredSession session) async => _session = session;
  @override
  Future<void> clear() async => _session = null;
}

/// Answers every request with one canned response, and records the paths it
/// was asked for.
class _CannedAdapter implements HttpClientAdapter {
  _CannedAdapter(this.status, this.body);
  final int status;
  final Map<String, dynamic> body;
  final List<String> paths = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.toString());
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

Response<dynamic> _response(int status, Object? body) => Response<dynamic>(
  requestOptions: RequestOptions(path: '/x'),
  statusCode: status,
  data: body,
);

// What Horilla 1.6.1 actually sends: simplejwt's InvalidToken detail, behind
// a 403 because RejectBasicAuthentication sends no WWW-Authenticate header.
const _v1Expired = {
  'detail': 'Given token not valid for any token type',
  'code': 'token_not_valid',
  'messages': [
    {
      'token_class': 'AccessToken',
      'token_type': 'access',
      'message': 'Token is invalid or expired',
    },
  ],
};

void main() {
  group('ServerMode', () {
    test('each mode maps to the prefix its servers mount', () {
      expect(ServerMode.full.prefix, '/api/v1');
      expect(ServerMode.compat.prefix, '/api');
    });

    test('a missing or unknown stored value reads as full', () {
      expect(ServerMode.fromWire('compat'), ServerMode.compat);
      expect(ServerMode.fromWire('full'), ServerMode.full);
      expect(ServerMode.fromWire(null), ServerMode.full);
      expect(ServerMode.fromWire('something-new'), ServerMode.full);
    });
  });

  group('StoredSession', () {
    test('the mode is stored with the token and survives a round trip', () {
      const session = StoredSession(
        host: 'https://hr.example.com',
        accessToken: 'a',
        refreshToken: '',
        mode: ServerMode.compat,
      );
      final restored = StoredSession.fromJson(
        jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>,
      );
      expect(restored?.mode, ServerMode.compat);
      expect(restored?.refreshToken, '');
    });

    test('a session saved before modes existed restores as full', () {
      // The exact record every installed copy of the app holds today.
      final restored = StoredSession.fromJson({
        'host': 'https://hr.example.com',
        'access': 'a',
        'refresh': 'r',
      });
      expect(restored?.mode, ServerMode.full);
    });

    test('refreshing a token keeps the mode', () {
      const session = StoredSession(
        host: 'https://hr.example.com',
        accessToken: 'a',
        refreshToken: 'r',
        mode: ServerMode.compat,
      );
      expect(session.copyWith(accessToken: 'b').mode, ServerMode.compat);
    });
  });

  group('ApiClient.useServer', () {
    ApiClient client() =>
        ApiClient(tokenStore: _MemoryTokenStore(null), onSessionLost: () {});

    test('full mode talks to /api/v1', () {
      final c = client()..useServer('https://hr.example.com', ServerMode.full);
      expect(c.dio.options.baseUrl, 'https://hr.example.com/api/v1');
    });

    test('compat mode talks to /api', () {
      final c = client()
        ..useServer('https://hr.example.com', ServerMode.compat);
      expect(c.dio.options.baseUrl, 'https://hr.example.com/api');
    });
  });

  group('isSessionRejected', () {
    test('401 always means the session is gone', () {
      expect(isSessionRejected(_response(401, {'detail': 'x'})), isTrue);
    });

    test('a v1 expired-token 403 means the session is gone', () {
      expect(isSessionRejected(_response(403, _v1Expired)), isTrue);
      expect(
        isSessionRejected(
          _response(403, {
            'detail': 'Authentication credentials were not provided.',
          }),
        ),
        isTrue,
      );
    });

    test('an ordinary permission 403 is not a session problem', () {
      expect(
        isSessionRejected(
          _response(403, {
            'detail': 'You do not have permission to perform this action.',
          }),
        ),
        isFalse,
      );
      expect(
        isSessionRejected(
          _response(403, {
            'detail': 'This account is not assigned to a company',
          }),
        ),
        isFalse,
      );
      expect(isSessionRejected(_response(403, ['nope'])), isFalse);
      expect(isSessionRejected(_response(200, _v1Expired)), isFalse);
      expect(isSessionRejected(null), isFalse);
    });
  });

  group('ErrorInterceptor', () {
    ApiFailure map(int status, Object? body) => ErrorInterceptor().mapFailure(
      DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.badResponse,
        response: _response(status, body),
      ),
    );

    test('a v1 expired-token 403 maps to unauthenticated', () {
      expect(map(403, _v1Expired), isA<ApiUnauthenticated>());
    });

    test('a real permission 403 still maps to forbidden', () {
      expect(
        map(403, {'detail': 'You do not have permission to perform this.'}),
        isA<ApiForbidden>(),
      );
    });
  });

  group('AuthInterceptor on a compat session', () {
    Future<(Object?, int)> request(int status, Map<String, dynamic> body) {
      final store = _MemoryTokenStore(
        const StoredSession(
          host: 'https://hr.example.com',
          accessToken: 'expired',
          refreshToken: '',
          mode: ServerMode.compat,
        ),
      );
      var lost = 0;
      final adapter = _CannedAdapter(status, body);
      final dio = Dio(BaseOptions(baseUrl: 'https://hr.example.com/api'))
        ..httpClientAdapter = adapter;
      final refresh = Dio()..httpClientAdapter = adapter;
      dio.interceptors.add(
        AuthInterceptor(
          tokenStore: store,
          refreshClient: refresh,
          onSessionLost: () => lost++,
        ),
      );
      return dio
          .get<dynamic>('/leave/user-request/')
          .then<(Object?, int)>((_) => (null, lost))
          .catchError((Object e) {
            // No refresh endpoint exists on these servers; none may be called.
            expect(adapter.paths.where((p) => p.contains('refresh')), isEmpty);
            return ((e as DioException).error, lost);
          });
    }

    test('an expired v1 token ends the session, once', () async {
      final (error, lost) = await request(403, _v1Expired);
      expect(lost, 1);
      expect(error, isA<ApiUnauthenticated>());
    });

    test('a permission 403 leaves the session alone', () async {
      final (_, lost) = await request(403, {
        'detail': 'You do not have permission to perform this action.',
      });
      expect(lost, 0);
    });
  });

  test('a full session refreshes under /api/v1', () async {
    final store = _MemoryTokenStore(
      const StoredSession(
        host: 'https://hr.example.com',
        accessToken: 'expired',
        refreshToken: 'r',
      ),
    );
    final refreshAdapter = _CannedAdapter(401, {'detail': 'invalid'});
    final dio = Dio(BaseOptions(baseUrl: 'https://hr.example.com/api/v1'))
      ..httpClientAdapter = _CannedAdapter(401, {'detail': 'expired'});
    dio.interceptors.add(
      AuthInterceptor(
        tokenStore: store,
        refreshClient: Dio()..httpClientAdapter = refreshAdapter,
        onSessionLost: () {},
      ),
    );
    await dio
        .get<dynamic>('/x')
        .catchError(
          (_) => Response<dynamic>(requestOptions: RequestOptions(path: '/x')),
        );
    expect(refreshAdapter.paths, [
      'https://hr.example.com/api/v1/auth/refresh/',
    ]);
  });
}
