import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class XtreamException implements Exception {
  final String message;
  const XtreamException(this.message);

  @override
  String toString() => message;
}

/// An Xtream-Codes (IPTV) portal the user added. Host, username and password
/// stay on this device in SharedPreferences.
class XtreamPortal {
  final String id;
  final String name;
  final String host;
  final String username;
  final String password;

  const XtreamPortal({
    required this.id,
    required this.name,
    required this.host,
    required this.username,
    required this.password,
  });

  /// `host` normalised to a base URL without a trailing slash.
  String get baseUrl {
    var value = host.trim();
    if (!value.startsWith('http://') && !value.startsWith('https://')) value = 'http://$value';
    return value.replaceAll(RegExp(r'/+$'), '');
  }

  String get displayName => name.trim().isNotEmpty ? name.trim() : baseUrl.replaceFirst(RegExp(r'^https?://'), '');

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'username': username,
        'password': password,
      };

  static XtreamPortal? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final host = (json['host'] ?? '').toString().trim();
    final username = (json['username'] ?? '').toString().trim();
    final password = (json['password'] ?? '').toString().trim();
    if (id.isEmpty || host.isEmpty || username.isEmpty) return null;
    return XtreamPortal(
      id: id,
      name: (json['name'] ?? '').toString().trim(),
      host: host,
      username: username,
      password: password,
    );
  }
}

class XtreamLiveStream {
  final int streamId;
  final String name;
  final String logo;
  final String group;
  final String url;

  const XtreamLiveStream({
    required this.streamId,
    required this.name,
    required this.logo,
    required this.group,
    required this.url,
  });
}

/// Xtream-Codes' player API: `player_api.php` for login, categories and live
/// streams, with the playable `.m3u8` address built from the same credentials.
class XtreamService {
  XtreamService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  static String buildStreamUrl(XtreamPortal portal, int streamId) {
    return '${portal.baseUrl}/live/${Uri.encodeComponent(portal.username)}/'
        '${Uri.encodeComponent(portal.password)}/$streamId.m3u8';
  }

  Uri _api(XtreamPortal portal, [Map<String, String>? extra]) {
    return Uri.parse('${portal.baseUrl}/player_api.php').replace(queryParameters: {
      'username': portal.username,
      'password': portal.password,
      ...?extra,
    });
  }

  Future<dynamic> _getJson(Uri uri) async {
    http.Response response;
    try {
      response = await _http.get(uri, headers: const {'accept': 'application/json'}).timeout(const Duration(seconds: 16));
    } on TimeoutException {
      throw const XtreamException('The portal took too long to answer.');
    } catch (_) {
      throw const XtreamException('Could not reach the portal.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw XtreamException('The portal answered ${response.statusCode}.');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    } on FormatException {
      throw const XtreamException('The portal did not return Xtream data.');
    }
  }

  /// Logs in and returns the account status line (e.g. "Active · 1 connection").
  Future<String> login(XtreamPortal portal) async {
    final json = await _getJson(_api(portal));
    if (json is! Map) throw const XtreamException('The portal did not answer like an Xtream server.');
    final userInfo = json['user_info'];
    if (userInfo is! Map) throw const XtreamException('The portal has no account information.');
    final auth = userInfo['auth'];
    final status = (userInfo['status'] ?? '').toString();
    if (auth != 1 && auth != '1') {
      throw XtreamException(status.isEmpty ? 'The portal refused those credentials.' : 'The portal says: $status');
    }
    final connections = userInfo['max_connections']?.toString() ?? '';
    return connections.isEmpty || connections == '0' ? 'Active' : 'Active · $connections connection${connections == '1' ? '' : 's'}';
  }

  Future<List<XtreamLiveStream>> liveStreams(XtreamPortal portal) async {
    final categoriesJson = await _getJson(_api(portal, {'action': 'get_live_categories'}));
    final categoryNames = <String, String>{};
    if (categoriesJson is List) {
      for (final entry in categoriesJson) {
        if (entry is! Map) continue;
        final id = entry['category_id']?.toString() ?? '';
        final name = (entry['category_name'] ?? '').toString().trim();
        if (id.isNotEmpty && name.isNotEmpty) categoryNames[id] = name;
      }
    }
    final streamsJson = await _getJson(_api(portal, {'action': 'get_live_streams'}));
    final streams = <XtreamLiveStream>[];
    if (streamsJson is List) {
      for (final entry in streamsJson) {
        if (entry is! Map) continue;
        final idRaw = entry['stream_id'];
        final id = idRaw is num ? idRaw.toInt() : int.tryParse(idRaw?.toString() ?? '');
        final name = (entry['name'] ?? '').toString().trim();
        if (id == null || id <= 0 || name.isEmpty) continue;
        final categoryId = entry['category_id']?.toString() ?? '';
        final group = categoryNames[categoryId];
        streams.add(XtreamLiveStream(
          streamId: id,
          name: name,
          logo: (entry['stream_icon'] ?? '').toString().trim(),
          group: group == null ? portal.displayName : '${portal.displayName} · $group',
          url: buildStreamUrl(portal, id),
        ));
      }
    }
    return streams;
  }

  void dispose() => _http.close();
}
