/// The server the app last signed in to.
///
/// Kept after signing out, so the sign-in screen opens on the same server
/// instead of the public demo. It is an address, not a credential, so it lives
/// in shared_preferences beside the other non-secret session state.
library;

import 'package:shared_preferences/shared_preferences.dart';

class LastHostStore {
  LastHostStore({SharedPreferencesAsync? prefs}) : _prefs = prefs;

  static const _key = 'horilla.last_host';

  // Created when first used, inside the guard below: a platform that has no
  // preferences must cost the remembered address, not the sign-in screen.
  final SharedPreferencesAsync? _prefs;

  /// Null when there is none, or when it cannot be read.
  Future<String?> read() async {
    try {
      final value = await (_prefs ?? SharedPreferencesAsync()).getString(_key);
      return value == null || value.trim().isEmpty ? null : value.trim();
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String host) async {
    try {
      await (_prefs ?? SharedPreferencesAsync()).setString(_key, host);
    } catch (_) {
      // Losing this costs one retyped address, nothing more.
    }
  }
}
