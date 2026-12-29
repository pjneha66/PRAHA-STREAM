import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

class JellyfinException implements Exception {
  final String message;
  const JellyfinException(this.message);
  @override
  String toString() => message;
}

/// One item in the user's Jellyfin library.
class JellyfinItem {
  final String id;
  final String name;
  final String type;
  final int? year;
  final String? seriesName;
  final int? indexNumber;
  final int? parentIndexNumber;

  const JellyfinItem({
    required this.id,
    required this.name,
    required this.type,
    this.year,
    this.seriesName,
    this.indexNumber,
    this.parentIndexNumber,
  });

  static JellyfinItem? tryFromJson(Map<String, dynamic> json) {
    final id = (json['Id'] ?? '').toString();
    final name = (json['Name'] ?? '').toString();
    if (id.isEmpty || name.isEmpty) return null;
    return JellyfinItem(
      id: id,
      name: name,
      type: (json['Type'] ?? '').toString(),
      year: (json['ProductionYear'] as num?)?.toInt(),
      seriesName: json['SeriesName'] as String?,
      indexNumber: (json['IndexNumber'] as num?)?.toInt(),
      parentIndexNumber: (json['ParentIndexNumber'] as num?)?.toInt(),
    );
  }
}

class JellyfinSession {
  final String base;
  final String token;
  final String userId;
  final String name;

  const JellyfinSession({required this.base, required this.token, required this.userId, required this.name});
}

/// Port of services/jellyfinService.ts: sign in, list the library, sign out,
/// and build direct-play URLs for the Flutter player.
class JellyfinService {
  JellyfinService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  static final String _deviceId =
      'praha-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 32).toRadixString(36)}';
  static final String clientHeader =
      'MediaBrowser Client="PRAHA STREAM", Device="PRAHA", DeviceId="$_deviceId", Version="2.2.0"';

  /// Preserves an optional reverse-proxy base path; rejects credentials,
  /// query or fragment in the URL.
  static String normalizeJellyfinUrl(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      throw const JellyfinException('Use an http(s) server URL without credentials, query or fragment.');
    }
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment || uri.host.isEmpty) {
      throw const JellyfinException('Use an http(s) server URL without credentials, query or fragment.');
    }
    var out = uri.toString();
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  Future<dynamic> _request(
    String url, {
    String method = 'GET',
    String? body,
    String? token,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'X-Emby-Authorization': clientHeader,
      if (token != null && token.isNotEmpty) 'X-Emby-Token': token,
    };
    http.Response response;
    try {
      final request = http.Request(method, Uri.parse(url))..headers.addAll(headers);
      if (body != null) request.body = body;
      final streamed = await _http.send(request).timeout(const Duration(seconds: 12));
      response = await http.Response.fromStream(streamed);
    } catch (_) {
      throw const JellyfinException('Could not reach the Jellyfin server.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw JellyfinException('Jellyfin request failed (HTTP ${response.statusCode}). Check the server and login.');
    }
    final text = utf8.decode(response.bodyBytes);
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      throw const JellyfinException('The server returned an invalid Jellyfin response.');
    }
  }

  Future<JellyfinSession> signIn(String base, String username, String password) async {
    final json = await _request(
      '$base/Users/AuthenticateByName',
      method: 'POST',
      body: jsonEncode({'Username': username, 'Pw': password}),
    );
    final map = json is Map ? Map<String, dynamic>.from(json) : <String, dynamic>{};
    final token = (map['AccessToken'] ?? '').toString();
    final user = map['User'] is Map ? Map<String, dynamic>.from(map['User'] as Map) : <String, dynamic>{};
    final userId = (user['Id'] ?? '').toString();
    if (token.isEmpty || userId.isEmpty) {
      throw const JellyfinException('Jellyfin did not return a valid session.');
    }
    return JellyfinSession(
      base: base,
      token: token,
      userId: userId,
      name: (user['Name'] ?? username).toString(),
    );
  }

  Future<List<JellyfinItem>> listItems(JellyfinSession session) async {
    final query = 'Recursive=true&IncludeItemTypes=Movie,Series&SortBy=SortName&SortOrder=Ascending&Limit=50';
    final json = await _request('${session.base}/Users/${Uri.encodeComponent(session.userId)}/Items?$query', token: session.token);
    final map = json is Map ? Map<String, dynamic>.from(json) : <String, dynamic>{};
    final items = map['Items'];
    if (items is! List) throw const JellyfinException('Jellyfin returned an invalid library.');
    final out = <JellyfinItem>[];
    for (final entry in items) {
      if (entry is Map) {
        final parsed = JellyfinItem.tryFromJson(Map<String, dynamic>.from(entry));
        if (parsed != null) out.add(parsed);
      }
    }
    return out;
  }

  Future<List<JellyfinItem>> listEpisodes(JellyfinSession session, String seriesId) async {
    final json = await _request(
      '${session.base}/Shows/${Uri.encodeComponent(seriesId)}/Episodes?UserId=${Uri.encodeComponent(session.userId)}&Fields=Overview',
      token: session.token,
    );
    final items = json is List ? json : const [];
    final out = <JellyfinItem>[];
    for (final entry in items) {
      if (entry is Map) {
        final parsed = JellyfinItem.tryFromJson(Map<String, dynamic>.from(entry));
        if (parsed != null) out.add(parsed);
      }
    }
    out.sort((a, b) {
      final season = (a.parentIndexNumber ?? 0).compareTo(b.parentIndexNumber ?? 0);
      return season != 0 ? season : (a.indexNumber ?? 0).compareTo(b.indexNumber ?? 0);
    });
    return out;
  }

  /// Direct-play URL for the player (static stream, token in the query).
  static String streamUrl(JellyfinSession session, String itemId, {String container = 'mp4'}) {
    return '${session.base}/Videos/${Uri.encodeComponent(itemId)}/stream?static=true'
        '&api_key=${Uri.encodeComponent(session.token)}&container=$container';
  }

  static Map<String, String> streamHeaders(JellyfinSession session) => {
        'X-Emby-Token': session.token,
        'X-Emby-Authorization': clientHeader,
      };

  Future<void> signOut(JellyfinSession session) async {
    await _request('${session.base}/Sessions/Logout', method: 'POST', token: session.token);
  }

  void dispose() => _http.close();
}
