import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/m3u_parser.dart';

void main() {
  group('parseM3u', () {
    test('reads EXTINF attributes, the display name and the URL', () {
      const content = '#EXTM3U\n'
          '#EXTINF:-1 tvg-id="one" tvg-logo="https://cdn.example/logo.png" group-title="News",News One\n'
          'https://example.com/news.m3u8\n';
      final channels = parseM3u(content);
      expect(channels, hasLength(1));
      expect(channels.single.name, 'News One');
      expect(channels.single.logo, 'https://cdn.example/logo.png');
      expect(channels.single.group, 'News');
      expect(channels.single.url, 'https://example.com/news.m3u8');
    });

    test('keeps commas inside the channel name', () {
      const content = '#EXTINF:-1 group-title="Movies",Cinema, Live\nhttp://example.com/cinema\n';
      final channels = parseM3u(content);
      expect(channels.single.name, 'Cinema, Live');
      expect(channels.single.group, 'Movies');
    });

    test('EXTGRP overrides group-title and CRLF endings are handled', () {
      const content = '#EXTM3U\r\n'
          '#EXTINF:-1 group-title="Old",Channel A\r\n'
          '#EXTGRP:Sports\r\n'
          'http://example.com/a.m3u8\r\n';
      final channels = parseM3u(content);
      expect(channels.single.group, 'Sports');
    });

    test('skips duplicates, comments and non-stream directives', () {
      const content = '#EXTM3U\n'
          '#EXTVLCOPT:http-user-agent=test\n'
          '#EXTINF:-1,One\nhttps://example.com/one.m3u8\n'
          '#EXTINF:-1,One again\nhttps://example.com/one.m3u8\n'
          '#EXTINF:-1,Two\nhttps://example.com/two.m3u8\n';
      final channels = parseM3u(content);
      expect(channels.map((c) => c.name).toList(), ['One', 'Two']);
    });

    test('falls back to the URL basename when a channel has no name', () {
      const content = '#EXTM3U\nhttps://example.com/live/tv-channel.m3u8?token=abc\n';
      final channels = parseM3u(content);
      expect(channels.single.name, 'tv-channel.m3u8');
      expect(channels.single.group, 'Ungrouped');
    });

    test('tolerates a UTF-8 BOM and blank lines', () {
      const content = '\uFEFF#EXTM3U\n\n#EXTINF:-1,Bom Channel\nhttps://example.com/bom.m3u8\n\n';
      final channels = parseM3u(content);
      expect(channels.single.name, 'Bom Channel');
    });

    test('returns an empty list for an empty playlist', () {
      expect(parseM3u(''), isEmpty);
      expect(parseM3u('#EXTM3U\n'), isEmpty);
    });
  });
}
