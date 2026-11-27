/// Session state, and the providers that hang off it.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/auth_api.dart';
import '../../features/auth/data/auth_models.dart';
import '../api/api_client.dart';
import '../api/api_failure.dart';
import '../api/host.dart';
import '../api/server_mode.dart';
import 'last_host_store.dart';
import 'profile_store.dart';
import 'reset_user_data.dart';
import 'token_store.dart';

/// Who is signed in, if anyone.
@immutable
class Session {
  const Session({
    required this.host,
    required this.user,
    required this.capabilities,
    required this.isCleartext,
    required this.geoFencingEnabled,
    required this.faceDetectionEnabled,
    this.mode = ServerMode.full,
  });

  final String host;
  final SignedInUser user;
  final Capabilities capabilities;

  /// Surfaced in the UI so an unencrypted connection is never invisible.
  final bool isCleartext;

  final bool geoFencingEnabled;
  final bool faceDetectionEnabled;

  /// Which API the server speaks. Read by the few data-layer classes whose
  /// behaviour differs; screens never branch on it.
  final ServerMode mode;
}

final tokenStoreProvider = Provider<TokenStore>((ref) => TokenStore());

final profileStoreProvider = Provider<ProfileStore>((ref) => ProfileStore());

final lastHostStoreProvider = Provider<LastHostStore>((ref) => LastHostStore());

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    tokenStore: ref.watch(tokenStoreProvider),
    onSessionLost: () => ref.read(sessionProvider.notifier).signOut(),
  );
});

final authApiProvider = Provider<AuthApi>(
  (ref) => AuthApi(ref.watch(apiClientProvider)),
);

final sessionProvider = NotifierProvider<SessionController, Session?>(
  SessionController.new,
);

class SessionController extends Notifier<Session?> {
  @override
  Session? build() => null;

  /// Signs in, and only then persists anything.
  ///
  /// Order matters: probe the host, then authenticate, then store. A failure
  /// at any step leaves nothing behind, so a half-finished sign-in cannot
  /// strand a token belonging to a server the user never reached.
  Future<void> signIn({
    required String rawHost,
    required String username,
    required String password,
  }) async {
    final normalised = normaliseHost(rawHost);
    if (!normalised.isValid) {
      throw ApiIncompatibleServer(normalised.error!);
    }
    final host = normalised.host;

    final api = ref.read(authApiProvider);
    final mode = await api.probe(host);

    final result = await api.signIn(
      host: host,
      mode: mode,
      username: username,
      password: password,
    );

    // Each mode has its own bar, checked before anything is stored, so a
    // rejection leaves no half-session behind.
    var capabilities = result.capabilities;
    switch (mode) {
      case ServerMode.full:
        // The server claimed the mobile API on /health/; a login that does
        // not deliver it means something between the two is wrong.
        if (!result.hasMobileApi) {
          throw const ApiIncompatibleServer(
            'Signed in, but this Horilla server is missing the mobile API. '
            'It needs updating before the app can use it.',
          );
        }
      case ServerMode.compat:
        await api.checkCompatMinimum(host, result.accessToken);
        // No manifest on these servers: work it out from their checks.
        capabilities = await api.compatCapabilities(host, result.accessToken);
    }

    await ref
        .read(tokenStoreProvider)
        .write(
          StoredSession(
            host: host,
            accessToken: result.accessToken,
            refreshToken: result.refreshToken,
            mode: mode,
          ),
        );

    final profile = StoredProfile(
      user: result.user,
      capabilities: capabilities,
      isCleartext: normalised.isCleartext,
      geoFencingEnabled: result.geoFencingEnabled,
      faceDetectionEnabled: result.faceDetectionEnabled,
    );
    await ref.read(profileStoreProvider).write(profile);

    // Remembered beyond sign-out, so the sign-in screen opens on this server.
    await ref.read(lastHostStoreProvider).write(host);

    ref.read(apiClientProvider).useServer(host, mode);
    // Nothing the previous person fetched may be shown to this one. No screen
    // is listening yet, so the data is fetched again when Home opens.
    resetUserData(ref);
    state = _sessionFrom(host, profile, mode);
  }

  /// Restores a session from storage at launch.
  ///
  /// Reads only, no network: a returning user gets their app immediately and
  /// can open it with no connection. The token is what proves the session is
  /// real -- if it has expired or been revoked, the first request refreshes
  /// it or signs out, which is the interceptor's job rather than this one's.
  ///
  /// The host is taken from the *token* record, never from the profile, so a
  /// token can only ever be sent back to the server that issued it.
  Future<void> restore() async {
    final stored = await ref.read(tokenStoreProvider).read();
    if (stored == null) {
      state = null;
      return;
    }

    ref.read(apiClientProvider).useServer(stored.host, stored.mode);

    final profile = await ref.read(profileStoreProvider).read();
    if (profile == null) {
      // Token without a profile: still signed in, just nothing cached to
      // draw. Home fetches what it needs anyway.
      state = Session(
        host: stored.host,
        user: const SignedInUser(id: 0, fullName: ''),
        capabilities: Capabilities.empty,
        isCleartext: stored.host.startsWith('http://'),
        geoFencingEnabled: false,
        faceDetectionEnabled: false,
        mode: stored.mode,
      );
      return;
    }

    state = _sessionFrom(stored.host, profile, stored.mode);
  }

  Session _sessionFrom(String host, StoredProfile profile, ServerMode mode) =>
      Session(
        host: host,
        user: profile.user,
        capabilities: profile.capabilities,
        isCleartext: profile.isCleartext,
        geoFencingEnabled: profile.geoFencingEnabled,
        faceDetectionEnabled: profile.faceDetectionEnabled,
        mode: mode,
      );

  Future<void> signOut() async {
    await ref.read(tokenStoreProvider).clear();
    await ref.read(profileStoreProvider).clear();
    // The last server is kept on purpose: the next sign-in starts from it.
    state = null;
    resetUserDataAfterFrame(ref);
  }
}
