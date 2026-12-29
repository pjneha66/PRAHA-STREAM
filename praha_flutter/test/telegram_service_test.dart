import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/telegram_service.dart';

http.Response _html(String body, [int status = 200]) => http.Response.bytes(
      utf8.encode(body),
      status,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );

const _pageHtml = '''
<html><head><meta property="og:title" content="Demo Channel – Telegram"></head>
<body>
<div class="tgme_channel_info_header_title">Demo Channel</div>
<div class="tgme_widget_message" data-post="demochannel/101">
  <video src="https://cdn.example/video101.mp4" poster="/file/poster101.jpg"></video>
  <div class="tgme_widget_message_text">First clip</div>
  <div class="tgme_widget_message_video_duration">0:42</div>
</div>
<div class="tgme_widget_message" data-post="demochannel/102">
  <div class="tgme_widget_message_video_player">
    <div class="tgme_widget_message_photo_wrap" style="background-image:url('https://cdn.example/photo102.jpg')"></div>
  </div>
  <div class="tgme_widget_message_text">A video Telegram kept behind its player</div>
</div>
<div class="tgme_widget_message" data-post="demochannel/100">
  <video><source src="https://cdn.example/video100.mp4"></video>
</div>
<div class="tgme_widget_message" data-post="otherchannel/999">
  <video src="https://cdn.example/other.mp4"></video>
</div>
</body></html>
''';

void main() {
  group('telegramLink', () {
    test('accepts @channel, bare names and t.me links with or without posts', () {
      expect(TelegramService.telegramLink('@Demo_Channel')!.channel, 'Demo_Channel');
      expect(TelegramService.telegramLink('demochan')!.channel, 'demochan');
      final link = TelegramService.telegramLink('https://t.me/demochannel/123')!;
      expect(link.channel, 'demochannel');
      expect(link.post, 123);
      final sLink = TelegramService.telegramLink('t.me/s/demochannel')!;
      expect(sLink.channel, 'demochannel');
      expect(sLink.post, isNull);
    });

    test('rejects too-short names, other hosts and bad post numbers', () {
      expect(TelegramService.telegramLink('@ab'), isNull);
      expect(TelegramService.telegramLink('https://example.com/demochannel'), isNull);
      expect(TelegramService.telegramLink('https://t.me/demochannel/0'), isNull);
      expect(TelegramService.telegramLink('https://t.me/demochannel/abc'), isNull);
      expect(TelegramService.telegramLink(''), isNull);
    });
  });

  group('parsePage', () {
    test('collects the channel videos, sorts newest first and counts withheld posts', () {
      final page = TelegramService.parsePage(_pageHtml, channel: 'demochannel');
      expect(page.title, 'Demo Channel');
      expect(page.videos.map((v) => v.id).toList(), [101, 100]);
      expect(page.videos[0].title, 'First clip');
      expect(page.videos[0].url, 'https://cdn.example/video101.mp4');
      expect(page.videos[0].poster, 'https://t.me/file/poster101.jpg');
      expect(page.videos[0].duration, '0:42');
      expect(page.videos[1].url, 'https://cdn.example/video100.mp4'); // <source> child
      expect(page.videos[1].title, 'Video 100');
      expect(page.withheld, 1);
      expect(page.before, 100);
    });

    test('a requested post filters down to that post and clears before', () {
      final page = TelegramService.parsePage(_pageHtml, channel: 'demochannel', requestedPost: 101);
      expect(page.videos.single.id, 101);
      expect(page.before, 0);
    });

    test('falls back to the og:title and handles empty pages', () {
      final page = TelegramService.parsePage('<meta property="og:title" content="Fallback Title">', channel: 'channame');
      expect(page.title, 'Fallback Title');
      expect(page.videos, isEmpty);
      expect(page.before, 0);
    });
  });

  test('load builds the t.me address with before and q, and surfaces HTTP errors', () async {
    late Uri seen;
    final service = TelegramService(httpClient: MockClient((request) async {
      seen = request.url;
      return _html(_pageHtml);
    }));
    final page = await service.load(const TelegramLink(channel: 'demochannel'), before: 100, query: 'goals');
    expect(page.videos, isNotEmpty);
    expect(seen.path, '/s/demochannel');
    expect(seen.queryParameters['before'], '100');
    expect(seen.queryParameters['q'], 'goals');

    await service.load(const TelegramLink(channel: 'demochannel', post: 101));
    expect(seen.path, '/demochannel/101');
    expect(seen.queryParameters['embed'], '1');

    final failing = TelegramService(httpClient: MockClient((_) async => _html('nope', 404)));
    await expectLater(
      () => failing.load(const TelegramLink(channel: 'demochannel')),
      throwsA(isA<TelegramException>()),
    );
  });
}
