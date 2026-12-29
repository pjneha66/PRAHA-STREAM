import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/xtream_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

const _portal = XtreamPortal(
  id: 'xtream:1',
  name: 'Living Room',
  host: 'http://portal.example:8080/',
  username: 'user',
  password: 'pass',
);

void main() {
  test('baseUrl adds a scheme, keeps the host and drops trailing slashes', () {
    expect(_portal.baseUrl, 'http://portal.example:8080');
    expect(_portal.displayName, 'Living Room');
    const bare = XtreamPortal(id: 'x', name: '', host: 'portal.example:8080', username: 'u', password: '');
    expect(bare.baseUrl, 'http://portal.example:8080');
    expect(bare.displayName, 'portal.example:8080');
    final restored = XtreamPortal.tryFromJson(_portal.toJson())!;
    expect(restored.host, _portal.host);
    expect(XtreamPortal.tryFromJson({'id': 'x', 'host': '', 'username': 'u'}), isNull);
  });

  test('buildStreamUrl encodes credentials and builds the live m3u8 address', () {
    expect(XtreamService.buildStreamUrl(_portal, 42), 'http://portal.example:8080/live/user/pass/42.m3u8');
    const weird = XtreamPortal(id: 'x', name: '', host: 'https://p.example', username: 'a b', password: 'p@ss/1');
    expect(XtreamService.buildStreamUrl(weird, 7), 'https://p.example/live/a%20b/p%40ss%2F1/7.m3u8');
  });

  test('login reports the account status and refuses rejected credentials', () async {
    final ok = XtreamService(httpClient: MockClient((request) async {
      expect(request.url.path, '/player_api.php');
      expect(request.url.queryParameters['username'], 'user');
      expect(request.url.queryParameters['password'], 'pass');
      return _json({
        'user_info': {'auth': 1, 'status': 'Active', 'max_connections': '2'},
      });
    }));
    expect(await ok.login(_portal), 'Active · 2 connections');

    final refused = XtreamService(httpClient: MockClient((_) async => _json({
          'user_info': {'auth': 0, 'status': 'Invalid username or password'},
        })));
    await expectLater(
      () => refused.login(_portal),
      throwsA(isA<XtreamException>().having((e) => e.message, 'message', contains('Invalid'))),
    );
  });

  test('liveStreams reads categories and builds channels with the portal prefix', () async {
    final service = XtreamService(httpClient: MockClient((request) async {
      final action = request.url.queryParameters['action'];
      if (action == 'get_live_categories') {
        return _json([
          {'category_id': '10', 'category_name': 'Sports'},
        ]);
      }
      if (action == 'get_live_streams') {
        return _json([
          {'stream_id': 101, 'name': 'Sky Sports F1', 'stream_icon': 'https://img.example/f1.png', 'category_id': '10'},
          {'stream_id': '102', 'name': 'News 24', 'category_id': '99'},
          {'stream_id': 0, 'name': 'Bad id', 'category_id': '10'},
        ]);
      }
      return _json({'user_info': {'auth': 1}});
    }));
    final streams = await service.liveStreams(_portal);
    expect(streams, hasLength(2));
    expect(streams[0].name, 'Sky Sports F1');
    expect(streams[0].group, 'Living Room · Sports');
    expect(streams[0].logo, 'https://img.example/f1.png');
    expect(streams[0].url, 'http://portal.example:8080/live/user/pass/101.m3u8');
    expect(streams[1].group, 'Living Room'); // unknown category falls back to the portal name
  });

  test('a failing portal answer becomes an XtreamException', () async {
    final service = XtreamService(httpClient: MockClient((_) async => _json({'error': 'down'}, 500)));
    await expectLater(() => service.liveStreams(_portal), throwsA(isA<XtreamException>()));
  });
}
