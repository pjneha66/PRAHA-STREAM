import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:praha_stream/services/js_sandbox.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('QuickJS sandbox runs cheerio, promises, timers and the http bridge', (tester) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path == '/about') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      final body = await utf8.decoder.bind(request).join();
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'echo': body,
        'header': request.headers.value('x-test') ?? '',
        'method': request.method,
        'query': request.uri.query,
      }));
      await request.response.close();
    });
    final port = server.port;

    final sandbox = await JsSandbox.create(tmdbKey: 'REAL_KEY');
    try {
      final code = '''
module.exports = {
  async probe(a, b) {
    const c = cheerio.load('<div id="x">Hi <b>there</b></div>');
    const txt = c('#x').text();
    const r = await http('http://127.0.0.1:$port/hello?q=1', { method: 'POST', headers: { 'X-Test': 'yes' }, body: 'abc' });
    const parsed = JSON.parse(r.text);
    await new Promise((resolve) => setTimeout(resolve, 5));
    const t = await fetch('http://127.0.0.1:$port/tmdb?k=__PRAHA_TMDB__').then((res) => res.json());
    const missing = await http('http://127.0.0.1:$port/about');
    return { sum: a + b, txt, status: r.status, echo: parsed.echo, header: parsed.header, method: parsed.method, q: parsed.query, tq: t.query, missing: missing.status };
  }
};
''';
      final result = await sandbox.call(code, 'probe', [2, 3], timeout: const Duration(seconds: 20));
      expect(result, isA<Map>());
      final map = Map<String, dynamic>.from(result as Map);
      expect(map['sum'], 5);
      expect(map['txt'], 'Hi there');
      expect(map['status'], 200);
      expect(map['echo'], 'abc');
      expect(map['header'], 'yes');
      expect(map['method'], 'POST');
      expect(map['q'], 'q=1');
      expect(map['tq'], contains('REAL_KEY'));
      expect(map['missing'], 404);
    } finally {
      sandbox.dispose();
      await server.close(force: true);
    }
  });

  testWidgets('the sandbox reports plugin errors and storage round-trips', (tester) async {
    final sandbox = await JsSandbox.create();
    try {
      final code = '''
const storage = require('@libs/storage').storage;
module.exports = {
  async boom() { throw new Error('boom from plugin'); },
  async keep(x) { storage.set('last', x); return storage.get('last'); }
};
''';
      final kept = await sandbox.call(code, 'keep', ['remembered']);
      expect(kept, 'remembered');
      expect(sandbox.lastStorage['last'], 'remembered');

      await expectLater(
        sandbox.call(code, 'boom', []),
        throwsA(isA<JsSandboxException>().having((e) => e.message, 'message', contains('boom from plugin'))),
      );
    } finally {
      sandbox.dispose();
    }
  });
}
