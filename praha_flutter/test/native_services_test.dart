import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/cloudstream_service.dart';
import 'package:praha_stream/services/hikari_service.dart';
import 'package:praha_stream/services/torr_server_service.dart';

void main() {
  test('parseTitleSeasonEpisode reads SxxExx, NxN and episode words', () {
    expect(parseTitleSeasonEpisode('Show S01E02 1080p'), (season: 1, episode: 2));
    expect(parseTitleSeasonEpisode('Show 2x05 WEB-DL'), (season: 2, episode: 5));
    expect(parseTitleSeasonEpisode('Show Season 3 Episode 7'), (season: 3, episode: 7));
    expect(parseTitleSeasonEpisode('Movie 1920x1080').episode, isNull);
    expect(parseTitleSeasonEpisode('Plain movie').episode, isNull);
  });

  test('pickTorrServerFileId keeps the only file and ignores non-video torrents', () {
    expect(
      pickTorrServerFileId(const [TorrFileStat(id: 1, path: 'film.mkv', length: 10)]),
      1,
    );
    // A torrent with one file plays it whatever it is called.
    expect(
      pickTorrServerFileId(const [TorrFileStat(id: 1, path: 'readme.nfo', length: 10)]),
      1,
    );
    expect(
      pickTorrServerFileId(const [
        TorrFileStat(id: 1, path: 'readme.nfo', length: 10),
        TorrFileStat(id: 2, path: 'notes.txt', length: 20),
      ]),
      isNull,
    );
    expect(pickTorrServerFileId(const []), isNull);
  });

  test('pickTorrServerFileId chooses the episode asked for, else the largest video', () {
    const files = [
      TorrFileStat(id: 1, path: 'Extras/sample.mkv', length: 5000),
      TorrFileStat(id: 2, path: 'Show.S01E01.mkv', length: 4000),
      TorrFileStat(id: 3, path: 'Show.S01E02.mkv', length: 3000),
      TorrFileStat(id: 4, path: 'Show.S01E03.mkv', length: 6000),
    ];
    expect(pickTorrServerFileId(files, title: 'Show S01E02'), 3);
    expect(pickTorrServerFileId(files, season: 1, episode: 2), 3);
    expect(pickTorrServerFileId(files, title: 'Show'), 4);
    // The addon's fileIdx counts a different order and is deliberately unused.
    expect(pickTorrServerFileId(files, title: 'Show', fileIdx: 0), 4);
  });

  test('CloudStream links become stream sources with headers and quality labels', () {
    final sources = CloudStreamService.toStreamResults('Provider', {
      'links': [
        {'source': 'Server A', 'name': 'HD', 'url': 'https://cdn.example/a.m3u8', 'referer': 'https://site.example/', 'quality': 1080, 'type': 'M3U8', 'headers': {'X-Test': '1'}},
        {'source': 'Server B', 'url': 'https://cdn.example/b.mp4', 'quality': 2160, 'type': 'UNKNOWN'},
        {'source': 'No URL', 'name': 'Broken'},
      ],
      'subtitles': [
        {'url': 'https://sub.example/en.vtt', 'lang': 'en'},
      ],
    });
    expect(sources, hasLength(2));
    expect(sources.first.url, 'https://cdn.example/a.m3u8');
    expect(sources.first.headers['X-Test'], '1');
    expect(sources.first.headers['Referer'], 'https://site.example/');
    expect(sources.first.description, contains('1080p'));
    expect(sources.first.description, contains('1 subtitle'));
    expect(sources.last.description, contains('4K'));
    expect(CloudStreamService.qualityLabel(144), '144p');
    expect(CloudStreamService.qualityLabel(0), isNull);
  });

  test('Hikari streams become magnets, playable links, YouTube and skip empty rows', () {
    const hash = '0123456789abcdef0123456789abcdef01234567';
    final streams = HikariService.toStreams('Hikari Provider', [
      {'name': 'Torrent 1080p', 'isTorrent': true, 'infoHash': hash, 'trackers': ['udp://tracker.example:80']},
      {'name': 'HLS', 'url': 'https://cdn.example/master.m3u8', 'isM3u8': true, 'headers': {'Referer': 'https://x.example/'}},
      {'name': 'Trailer', 'ytId': 'dQw4w9WgXcQ'},
      {'name': 'Empty'},
    ]);
    expect(streams, hasLength(3));
    expect(streams.first.url, contains('magnet:?xt=urn:btih:$hash'));
    expect(streams.first.url, contains(Uri.encodeComponent('udp://tracker.example:80')));
    expect(streams.first.infoHash, hash);
    expect(streams[1].url, 'https://cdn.example/master.m3u8');
    expect(streams[1].description, contains('HLS'));
    expect(streams[1].headers['Referer'], 'https://x.example/');
    expect(streams.last.description, contains('YouTube'));
  });
}
