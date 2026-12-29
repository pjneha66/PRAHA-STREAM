import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:praha_stream/services/js_sandbox.dart';

/// Runs the bundled React engines inside the real QuickJS runtime on device:
/// the URL/URLSearchParams shims, the shimmed native bridge, the film scraper
/// catalogue and the YouTube/Sanka entry points must all come up.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the engines bundle loads and answers in QuickJS', (tester) async {
    final sandbox = await JsSandbox.create(tmdbKey: 'test-key');
    addTearDown(sandbox.dispose);
    await sandbox.loadScript(await rootBundle.loadString('assets/js/engines.js'));

    final sources = await sandbox.invoke('filmSources', const []);
    expect(sources, isA<List>());
    expect((sources as List).length, greaterThan(30));
    final first = Map<String, dynamic>.from(sources.first as Map);
    expect(first['id'], isNotEmpty);
    expect(first['name'], isNotEmpty);

    // URL + URLSearchParams shims built the provider URL correctly.
    final embeds = await sandbox.invoke('sankaSources', const []);
    expect(embeds, isA<Map>());
    expect((embeds as Map)['comic'], isA<List>());
    expect((embeds['comic'] as List).isNotEmpty, isTrue);

    final suggestions = await sandbox.invoke('ytSuggestions', const []);
    expect(suggestions, isA<Map>());
    expect((suggestions as Map)['suggestions'], isA<List>());

    // A scraper run with a bogus id must fail cleanly, not crash the runtime.
    final scrape = await sandbox.invoke('filmScrape', [
      {'id': '1', 'title': 'Test', 'year': '2020'},
      ['does-not-exist'],
      500,
    ]);
    expect(scrape, isA<Map>());
    expect((scrape as Map)['streams'], isA<List>());
    expect(scrape['failures'], isA<List>());
    expect(scrape['streams'], isEmpty);
    expect(sandbox.logs, isA<List>());

    // The plugin runtime composes a plugin and runs getStreams in this runtime.
    const pluginCode = '''
module.exports = {
  getStreams: async function (q) {
    return [{ url: 'https://cdn.example/plugin.m3u8', type: 'hls', quality: '1080p', server: 'TestServer', headers: { Referer: 'https://site.example/' } }];
  }
};
''';
    final run = await sandbox.invoke('pluginRun', [
      {'id': 'test-plugin', 'name': 'Test Plugin', 'url': 'https://example.invalid/plugin.js', 'types': ['movie', 'tv']},
      {'tmdbId': 1, 'title': 'Test', 'isTv': false, 'type': 'movie'},
      '',
      null,
      pluginCode,
    ]);
    expect(run, isA<Map>());
    final runMap = Map<String, dynamic>.from(run as Map);
    expect(runMap['ok'], isTrue, reason: '${runMap['error']}');
    final streams = runMap['streams'] as List;
    expect(streams, hasLength(1));
    final firstStream = Map<String, dynamic>.from(streams.first as Map);
    expect(firstStream['url'], 'https://cdn.example/plugin.m3u8');
    expect(firstStream['sourceName'], contains('TestServer'));
  });
}
