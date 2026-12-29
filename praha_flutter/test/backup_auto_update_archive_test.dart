import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/archive_service.dart';
import 'package:praha_stream/services/auto_update_service.dart';
import 'package:praha_stream/services/backup_service.dart';
import 'package:praha_stream/services/intro_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('backup export and restore round-trip every praha3 key', () async {
    SharedPreferences.setMockInitialValues({
      'praha3.profiles': jsonEncode([
        {'id': 'default', 'name': 'Main', 'emoji': '🦉'},
        {'id': 'p2', 'name': 'Kids', 'emoji': '🎮'},
      ]),
      'praha3.active_profile': 'default',
      'praha3.watchlist': '[{"id":1}]',
      'praha3.settings': '{"accent_id":"aurora"}',
      'praha3.p.p2.watchlist': '[]',
      'unrelated.key': 'keep',
    });
    final prefs = await SharedPreferences.getInstance();
    final backup = BackupService.export(prefs);
    final decoded = jsonDecode(backup) as Map<String, dynamic>;
    expect(decoded['app'], 'praha-stream');
    expect((decoded['storage'] as Map).containsKey('praha3.watchlist'), isTrue);
    expect((decoded['storage'] as Map).containsKey('unrelated.key'), isFalse);

    SharedPreferences.setMockInitialValues({'praha3.watchlist': '[{"id":9}]', 'unrelated.key': 'keep'});
    final fresh = await SharedPreferences.getInstance();
    final count = BackupService.restore(fresh, backup);
    expect(count, 2);
    expect(fresh.getString('praha3.watchlist'), '[{"id":1}]');
    expect(fresh.getString('praha3.p.p2.watchlist'), '[]');
    expect(fresh.getString('unrelated.key'), 'keep');

    expect(() => BackupService.restore(fresh, 'not json'), throwsA(isA<BackupException>()));
    expect(() => BackupService.restore(fresh, '{"app":"other","storage":{}}'), throwsA(isA<BackupException>()));
  });

  test('auto-update compares versions and picks the arm64 asset', () async {
    expect(AutoUpdateService.isNewerVersion('3.7.0', '3.8.0'), isTrue);
    expect(AutoUpdateService.isNewerVersion('3.8.0', '3.8.0'), isFalse);
    expect(AutoUpdateService.isNewerVersion('3.9.0', '3.8.5'), isFalse);
    expect(AutoUpdateService.isNewerVersion('3.7.0', 'flutter-v3.8.0'), isTrue);
    final asset = AutoUpdateService.chooseApkAsset([
      {'name': 'praha-stream-v3.8.0-universal.apk', 'browser_download_url': 'https://dl/u.apk'},
      {'name': 'praha-stream-v3.8.0-arm64-v8a.apk', 'browser_download_url': 'https://dl/a.apk'},
    ]);
    expect(asset?['browser_download_url'], 'https://dl/a.apk');

    final client = MockClient((request) async {
      return http.Response(jsonEncode([
        {'tag_name': 'android-phone-v2.11.59', 'prerelease': false, 'assets': []},
        {
          'tag_name': 'flutter-v3.8.0',
          'name': 'Flutter 3.8.0 preview',
          'prerelease': true,
          'body': 'Everything else',
          'html_url': 'https://github.com/pjneha66/PRAHA-STREAM/releases/tag/flutter-v3.8.0',
          'assets': [
            {'name': 'praha-stream-v3.8.0-arm64-v8a.apk', 'browser_download_url': 'https://dl/a.apk'},
          ],
        },
      ]), 200);
    });
    final service = AutoUpdateService(httpClient: client);
    final info = await service.checkForUpdates('3.7.0', channel: 'beta');
    expect(info?.hasUpdate, isTrue);
    expect(info?.latestVersion, '3.8.0');
    expect(info?.apkUrl, 'https://dl/a.apk');
    final stable = await service.checkForUpdates('3.7.0', channel: 'stable');
    expect(stable, isNull);
  });

  test('archive search, files and ISBN helpers work', () async {
    expect(bookIsbn('ISBN 978-0-306-40615-7'), '9780306406157');
    expect(bookIsbn('dune'), isNull);
    expect(archiveCollections().any((collection) => collection.id == 'folk-comics'), isTrue);
    expect(folkscanomyComicsQuery, contains('collection:folkscanomy*'));

    final client = MockClient((request) async {
      if (request.url.host == 'openlibrary.org') {
        return http.Response(jsonEncode({
          'docs': [
            {'key': '/works/OL1W', 'title': 'Dune', 'author_name': ['Frank Herbert'], 'ia': ['dune00herb'], 'cover_i': 42},
          ],
        }), 200);
      }
      if (request.url.host == 'archive.org' && request.url.path.contains('advancedsearch')) {
        return http.Response(jsonEncode({
          'response': {
            'docs': [
              {'identifier': 'restricted1', 'title': 'Locked', 'creator': 'A', 'access-restricted-item': 'true'},
              {'identifier': 'open1', 'title': 'Open Book', 'creator': ['B'], 'year': 1999},
            ],
          },
        }), 200);
      }
      if (request.url.host == 'archive.org' && request.url.path.contains('metadata')) {
        return http.Response(jsonEncode({
          'files': [
            {'name': 'book.epub', 'size': '12345'},
            {'name': 'book.pdf', 'private': true},
            {'name': 'cover.jpg'},
          ],
        }), 200);
      }
      return http.Response('{}', 404);
    });
    final service = ArchiveService(httpClient: client);
    final openLibrary = await service.searchOpenLibrary('dune');
    expect(openLibrary.single.identifier, 'dune00herb');
    expect(openLibrary.single.note, 'Full text on archive.org');
    final archive = await service.searchArchive('book', archiveCollections().first);
    expect(archive.first.identifier, 'open1');
    expect(archive.first.restricted, isFalse);
    final files = await service.itemFiles('open1');
    expect(files.single.name, 'book.epub');
    expect(files.single.format, 'EPUB');
    expect(files.single.readable, isTrue);
    expect(ArchiveService.formatSize(12345), '12 KB');
  });

  test('IntroDB segments parse seconds and reject too-short intros', () async {
    final client = MockClient((request) async {
      final imdb = request.url.queryParameters['imdb_id'];
      if (imdb == 'tt0000001') return http.Response('{"start_sec":10,"end_sec":40}', 200);
      return http.Response('{"start_sec":10,"end_sec":12}', 200);
    });
    final service = IntroService(httpClient: client);
    final segments = await service.fetchSegments(imdbId: 'tt0000001', season: 1, episode: 1);
    expect(segments.single.start, 10);
    expect(segments.single.end, 40);
    expect(await service.fetchSegments(imdbId: 'tt0000001', season: 1, episode: 1), hasLength(1));
    expect(await service.fetchSegments(imdbId: 'tt0000002', season: 1, episode: 1), isEmpty);
    expect(await service.fetchSegments(imdbId: 'bad', season: 1, episode: 1), isEmpty);
  });
}
