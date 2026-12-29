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

  testWidgets('the ported extras answer in QuickJS', (tester) async {
    final sandbox = await JsSandbox.create(tmdbKey: 'test-key');
    addTearDown(sandbox.dispose);
    await sandbox.loadScript(await rootBundle.loadString('assets/js/engines.js'));

    // Publication sites and reading catalogues are pure tables in the bundle.
    final sites = await sandbox.invoke('bookSites', const []);
    expect(sites, isA<Map>());
    final siteMap = Map<String, dynamic>.from(sites as Map);
    expect(siteMap.keys, containsAll(['annasarchive', 'welib', 'zlib', 'oceanofpdf', 'comicsall', 'getcomics']));
    expect((siteMap['zlib'] as Map)['browser'], isTrue);
    expect((siteMap['getcomics'] as Map)['download'], isTrue);

    final ecoDefaults = await sandbox.invoke('ecoDefaults', const []);
    expect(ecoDefaults, isA<Map>());
    expect((ecoDefaults as Map).keys, containsAll(['sora', 'skystream', 'zangetsu', 'anymex']));
    final ecoList = await sandbox.invoke('ecoList', const []);
    expect(ecoList, isA<List>());

    final builtins = await sandbox.invoke('novelBuiltins', const []);
    expect(builtins, isA<Map>());
    expect((builtins as Map).keys, containsAll(['readnovelfull', 'wanderinginn', 'standardebooks', 'novgo']));

    final ids = await sandbox.invoke('anikuraIds', [
      {'anime': {'malId': 21}}
    ]);
    expect(ids, isA<Map>());
    expect((ids as Map)['mal'], 21);

    final emptyCatalog = await sandbox.invoke('ecoReadingList', ['manga']);
    expect(emptyCatalog, isA<List>());

    // The DOMParser shim over the bundled cheerio (rule scrapers read HTML with it).
    final dom = await sandbox.call(
      "const doc = new DOMParser().parseFromString('<div><a class=\"x\" href=\"/p\">Hi</a><b>Bye</b></div>', 'text/html');\n"
      "module.exports = { text: doc.querySelector('a.x').textContent, href: doc.querySelector('a.x').getAttribute('href'), count: doc.querySelectorAll('a').length, bold: doc.querySelectorAll('b')[0].textContent };",
      '',
      const [],
    );
    expect(dom, isA<Map>());
    final domMap = Map<String, dynamic>.from(dom as Map);
    expect(domMap['text'], 'Hi');
    expect(domMap['href'], '/p');
    expect(domMap['count'], 1);
    expect(domMap['bold'], 'Bye');

    // JSZip loads the archive bytes a latin-1 response round-tripped through TextEncoder.
    final zip = await sandbox.call(
      "module.exports.run = async function () {\n"
      "  var z = new JSZip();\n"
      "  z.file('plugin.js', 'function getHome(){}');\n"
      "  z.file('plugin.json', JSON.stringify({ packageName: 'dev.test.sky', name: 'Test Sky' }));\n"
      "  var bytes = await z.generateAsync({ type: 'uint8array' });\n"
      "  var latin = ''; for (var i = 0; i < bytes.length; i++) latin += String.fromCharCode(bytes[i]);\n"
      "  var round = new TextEncoder().encode(latin);\n"
      "  var loaded;\n"
      "  try { loaded = await JSZip.loadAsync(round); } catch (e) { loaded = await JSZip.loadAsync(__utf8Decode(round)); }\n"
      "  return { names: Object.keys(loaded.files), script: await loaded.file('plugin.js').async('string') };\n"
      "};",
      'run',
      const [],
    );
    expect(zip, isA<Map>());
    final zipMap = Map<String, dynamic>.from(zip as Map);
    expect((zipMap['names'] as List), containsAll(['plugin.js', 'plugin.json']));
    expect('${zipMap['script']}', contains('getHome'));
  });
}
