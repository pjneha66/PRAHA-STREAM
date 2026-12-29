/// The TMDB API key shipped with the build — the same key FlockPlay and
/// PrahaPlay (the Streamlah 1.5.1 port) carry — so Home, Discover and Details
/// work on first launch without pasting anything.
///
/// Override it at build time with `--dart-define=TMDB_API_KEY=...`, or from
/// Settings where a personal key takes precedence over this one.
const String kBuiltInTmdbKey = String.fromEnvironment(
  'TMDB_API_KEY',
  defaultValue: 'b3556f3b206e16f82df4d1f6fd4545e6',
);
