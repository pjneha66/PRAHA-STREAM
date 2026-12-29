import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

class TelegramException implements Exception {
  final String message;
  const TelegramException(this.message);

  @override
  String toString() => message;
}

class TelegramLink {
  final String channel;
  final int? post;

  const TelegramLink({required this.channel, this.post});
}

class TelegramVideo {
  final int id;
  final String title;
  final String url;
  final String duration;
  final String? poster;

  const TelegramVideo({
    required this.id,
    required this.title,
    required this.url,
    this.duration = '',
    this.poster,
  });
}

class TelegramPage {
  final String title;
  final List<TelegramVideo> videos;
  final int before;
  final int withheld;

  const TelegramPage({
    required this.title,
    required this.videos,
    this.before = 0,
    this.withheld = 0,
  });
}

/// Public Telegram channel previews (port of the React app's
/// services/telegramStreams.ts): `t.me/s/<channel>` lists each post's video
/// address, which the player streams directly with a t.me referer.
class TelegramService {
  TelegramService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  static final RegExp _channelPattern = RegExp(r'^[a-z\d_]{3,64}$', caseSensitive: false);

  static TelegramLink? telegramLink(String input) {
    final raw = input.trim().replaceFirst(RegExp(r'^@'), '');
    if (_channelPattern.hasMatch(raw)) return TelegramLink(channel: raw);
    var candidate = raw;
    if (!candidate.contains('://')) candidate = 'https://$candidate';
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.userInfo.isNotEmpty) return null;
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    const hosts = ['t.me', 'www.t.me', 'telegram.me', 'www.telegram.me'];
    if (!hosts.contains(uri.host)) return null;
    final path = uri.path.replaceFirst(RegExp(r'^/(?:s/)?'), '');
    final parts = path.split('/');
    final channel = parts.isNotEmpty ? parts[0] : '';
    if (!_channelPattern.hasMatch(channel)) return null;
    final suffix = parts.length > 1 ? parts[1] : '';
    if (suffix.isEmpty) return TelegramLink(channel: channel);
    final post = int.tryParse(suffix);
    if (post == null || post < 1) return null;
    return TelegramLink(channel: channel, post: post);
  }

  static String? _httpsUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return null;
    Uri resolved;
    try {
      resolved = Uri.parse('https://t.me/').resolveUri(uri);
    } catch (_) {
      return null;
    }
    if (resolved.scheme != 'https' || resolved.userInfo.isNotEmpty) return null;
    return resolved.toString();
  }

  static String _textOf(dom.Element? element) => element?.text.trim() ?? '';

  /// Parses one `t.me/s/<channel>` (or embed) page.
  static TelegramPage parsePage(String body, {required String channel, int? requestedPost}) {
    final document = html_parser.parse(body);
    final posts = document.querySelectorAll('.tgme_widget_message[data-post]');
    final ids = <int>[];
    final videos = <TelegramVideo>[];
    var withheld = 0;
    for (final post in posts) {
      final dataPost = post.attributes['data-post'] ?? '';
      final parts = dataPost.split('/');
      final owner = parts.isNotEmpty ? parts[0] : '';
      final id = parts.length > 1 ? int.tryParse(parts[1]) : null;
      if (owner.toLowerCase() != channel.toLowerCase() || id == null || id < 1) continue;
      if (requestedPost != null && id != requestedPost) continue;
      ids.add(id);

      final video = post.querySelector('video');
      String? raw;
      if (video != null) {
        raw = video.attributes['src'] ?? video.attributes['data-src'];
        raw ??= video.querySelector('source')?.attributes['src'];
      }
      final url = _httpsUrl(raw);
      if (url == null) {
        if (post.querySelector('.message_media_not_supported') != null ||
            post.querySelector('.tgme_widget_message_video_player') != null) {
          withheld++;
        }
        continue;
      }
      var title = _textOf(post.querySelector('.tgme_widget_message_text'));
      if (title.isEmpty) title = _textOf(post.querySelector('.tgme_widget_message_document_title'));
      if (title.isEmpty) title = 'Video $id';
      final duration = _textOf(post.querySelector('.tgme_widget_message_video_duration'));
      final thumb = post.querySelector('.tgme_widget_message_video_thumb') ?? post.querySelector('.tgme_widget_message_photo_wrap');
      final style = thumb?.attributes['style'] ?? '';
      final styleMatch = RegExp(r'''url\(['"]?([^)'"]+)''').firstMatch(style);
      final poster = _httpsUrl(video?.attributes['poster'] ?? styleMatch?.group(1));
      videos.add(TelegramVideo(
        id: id,
        title: title,
        url: url,
        duration: duration,
        poster: poster,
      ));
    }
    final headerTitle = _textOf(document.querySelector('.tgme_channel_info_header_title'));
    final ogTitle = document.querySelector('meta[property="og:title"]')?.attributes['content'] ?? '';
    videos.sort((a, b) => b.id.compareTo(a.id));
    return TelegramPage(
      title: headerTitle.isNotEmpty ? headerTitle : (ogTitle.trim().isNotEmpty ? ogTitle.trim() : '@$channel'),
      videos: videos,
      before: requestedPost == null && ids.isNotEmpty ? ids.reduce((a, b) => a < b ? a : b) : 0,
      withheld: withheld,
    );
  }

  Future<TelegramPage> load(TelegramLink link, {int? before, String? query}) async {
    final name = Uri.encodeComponent(link.channel);
    final uri = link.post != null
        ? Uri.parse('https://t.me/$name/${link.post}?embed=1')
        : Uri.parse('https://t.me/s/$name').replace(queryParameters: {
            if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
            if (before != null && before > 0) 'before': '$before',
          });
    http.Response response;
    try {
      response = await _http.get(uri, headers: const {'accept': 'text/html'}).timeout(const Duration(seconds: 18));
    } on TimeoutException {
      throw const TelegramException('Telegram took too long to answer.');
    } catch (_) {
      throw const TelegramException('Could not reach Telegram.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TelegramException('Telegram answered ${response.statusCode}.');
    }
    return parsePage(utf8.decode(response.bodyBytes, allowMalformed: true), channel: link.channel, requestedPost: link.post);
  }

  void dispose() => _http.close();
}
