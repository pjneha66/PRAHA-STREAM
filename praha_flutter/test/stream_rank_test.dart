import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/models/addon.dart';
import 'package:praha_stream/services/stream_rank.dart';

StreamSource _source({
  String? url,
  String? infoHash,
  String? title,
  String addon = 'Test',
}) =>
    StreamSource(
      addonName: addon,
      addonId: 'test',
      title: title,
      url: url,
      infoHash: infoHash,
    );

void main() {
  group('analyzeStream', () {
    test('reads 4K, seeders, size and debrid cache from a Torrentio-style line', () {
      final insight = analyzeStream('4K WEB-DL 👤 120 💾 45.2 GB ⚡ cached');
      expect(insight.quality, '4K');
      expect(insight.seeds, 120);
      expect(insight.sizeGb, closeTo(45.2, 0.01));
      expect(insight.cached, isTrue);
      expect(insight.cam, isFalse);
      expect(insight.score, greaterThan(150));
    });

    test('maps 2160p/uhd to 4K and flags CAM releases', () {
      expect(analyzeStream('Movie.2024.2160p.WEB-DL').quality, '4K');
      expect(analyzeStream('Movie.2024.1080p.WEB-DL').quality, '1080P');
      final cam = analyzeStream('Movie 2023 HDCAM 720p');
      expect(cam.cam, isTrue);
      expect(cam.score, lessThan(analyzeStream('Movie 2023 720p WEB-DL').score));
    });

    test('parses MB sizes into GB', () {
      final insight = analyzeStream('480p 💾 700 MB');
      expect(insight.sizeGb, closeTo(700 / 1024, 0.001));
    });

    test('a better resolution outranks more seeders at a lower resolution', () {
      final uhd = analyzeStream('4K WEB-DL 👤 20');
      final hd = analyzeStream('720p WEB-DL 👤 50');
      expect(uhd.score, greaterThan(hd.score));
    });
  });

  group('rankStreams', () {
    test('puts playable and higher-quality sources first, stable on ties', () {
      final low = _source(title: '720p WEB-DL 👤 10', url: 'https://a/1.m3u8');
      final high = _source(title: '1080p WEB-DL 👤 90', url: 'https://a/2.m3u8');
      final twin = _source(title: '1080p WEB-DL 👤 90', url: 'https://a/3.m3u8');
      final torrentOnly = _source(title: '4K cached', infoHash: 'abc');
      final cam = _source(title: '720p HDCAM 👤 5', url: 'https://a/4.m3u8');
      final ranked = rankStreams([low, high, twin, torrentOnly, cam]);
      expect(ranked[0], same(high));
      expect(ranked[1], same(twin), reason: 'ties keep the addon order');
      expect(ranked[2], same(torrentOnly));
      expect(ranked[3], same(low));
      expect(ranked.last, same(cam));
    });

    test('a playable 1080p beats a cached torrent-only 720p, and playable 720p trails both', () {
      final playable = _source(title: '720p WEB-DL', url: 'https://a/play.m3u8');
      final torrentOnly = _source(title: '720p cached', infoHash: 'deadbeef');
      final hdPlayable = _source(title: '1080p WEB-DL', url: 'https://a/hd.m3u8');
      final ranked = rankStreams([torrentOnly, hdPlayable, playable]);
      expect(ranked.first, same(hdPlayable));
      expect(ranked.last, same(playable));
    });

    test('empty input returns empty and never throws', () {
      expect(rankStreams(const []), isEmpty);
    });
  });
}
