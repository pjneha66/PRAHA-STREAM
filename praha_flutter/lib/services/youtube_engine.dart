import 'engine_host.dart';

/// Typed access to the bundled Flow engine (YouTube InnerTube + Piped and
/// Invidious mirrors, plus dislikes, sponsor segments and lyrics).
class YoutubeEngine {
  YoutubeEngine._();

  static Future<Map<String, dynamic>> _map(String function, List<Object?> args, {Duration timeout = const Duration(seconds: 35)}) async {
    final raw = await EngineHost.instance.run<Object?>(function, args, timeout: timeout);
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  /// `{data: YtHome, backend: 'youtube'|'mirror'}`
  static Future<Map<String, dynamic>> home() => _map('ytHome', const []);
  static Future<Map<String, dynamic>> musicHome() => _map('ytMusicHome', const []);
  static Future<Map<String, dynamic>> homeMirror() => _map('ytHomeMirror', const []);
  static Future<Map<String, dynamic>> musicMirror() => _map('ytMusicMirror', const []);

  static Future<Map<String, dynamic>> search(String query) => _map('ytSearch', [query]);
  static Future<Map<String, dynamic>> musicSearch(String query) => _map('ytMusicSearch', [query]);

  /// `{data: YtDetail, backend}`
  static Future<Map<String, dynamic>> detail(String videoId) => _map('ytDetail', [videoId], timeout: const Duration(seconds: 45));
  static Future<Map<String, dynamic>> detailDirect(String videoId) => _map('ytDetailDirect', [videoId], timeout: const Duration(seconds: 45));
  static Future<Map<String, dynamic>> channel(String channelIdOrHandle) => _map('ytChannel', [channelIdOrHandle], timeout: const Duration(seconds: 45));

  static Future<String> resolveChannelId(String input) async {
    final raw = await EngineHost.instance.run<Object?>('ytResolveChannel', [input], timeout: const Duration(seconds: 25));
    return '${raw ?? ''}';
  }

  static Future<List<Map<String, dynamic>>> probeMirrors() async {
    final raw = await EngineHost.instance.run<Object?>('ytProbeMirrors', const [], timeout: const Duration(seconds: 30));
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((entry) => Map<String, dynamic>.from(entry)).toList();
  }

  static Future<List<String>> mirrors() async {
    final raw = await EngineHost.instance.run<Object?>('ytMirrors', const []);
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').toList();
  }

  static Future<void> reset() async {
    await EngineHost.instance.run<Object?>('ytResetCache', const []);
  }

  static Future<Map<String, dynamic>> extras(String videoId) async {
    final raw = await EngineHost.instance.run<Object?>('ytExtras', [videoId], timeout: const Duration(seconds: 25));
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  static Future<Map<String, dynamic>?> lyrics(String title, {String? channel}) async {
    final raw = await EngineHost.instance.run<Object?>('ytLyrics', [title, channel], timeout: const Duration(seconds: 25));
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  static Future<Map<String, dynamic>> suggestions() => _map('ytSuggestions', const []);
}
