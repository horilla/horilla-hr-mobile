/// Which flavour of the Horilla API a session talks to.
///
/// One app serves two kinds of server. Screens never branch on this; only the
/// data layer does, so a server's age stays a transport detail rather than
/// leaking into every widget.
library;

enum ServerMode {
  /// Horilla 2.1.8 and later: the mobile API -- refresh tokens, a
  /// capabilities manifest, the /mobile/home/ aggregate -- under /api/v1/.
  full('/api/v1'),

  /// Horilla 1.4 to 1.6.1, and 2.0.0 to 2.1.7: none of the mobile API, and an
  /// access token that simply lapses (30 days on v1). Served at the
  /// unversioned /api/, which every one of those releases mounts -- and which
  /// v2 still serves as an alias, so this prefix is valid on all of them.
  compat('/api');

  const ServerMode(this.prefix);

  /// Appended to the host to form the API base URL.
  final String prefix;

  /// Unknown or missing values read as [full]: every session stored before
  /// this field existed was made against a full-mode server.
  static ServerMode fromWire(Object? value) => ServerMode.values.firstWhere(
    (m) => m.name == value,
    orElse: () => ServerMode.full,
  );
}
