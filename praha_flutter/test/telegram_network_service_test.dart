import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/network_tools_service.dart';
import 'package:praha_stream/services/telegram_account_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('praha/native');

  void mock(Future<Object?> Function(String method, List<Object?> args) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'invoke') return null;
      final args = Map<String, dynamic>.from(call.arguments as Map);
      return handler('${args['method']}', List<Object?>.from(args['args'] as List? ?? const []));
    });
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('TelegramAccountService decodes status, credentials, auth and video pages', () async {
    mock((method, args) async {
      expect(args.first, 'default');
      switch (method) {
        case 'telegramAccountStatus':
          return jsonEncode({
            'state': 'ready',
            'busy': false,
            'chats': [
              {'id': '123', 'title': 'Saved', 'kind': 'SAVED'},
              {'id': '456', 'title': 'Films', 'kind': 'CHANNEL'},
            ],
          });
        case 'telegramAccountCredentials':
          expect(args.sublist(1), ['1234', 'abc']);
          return jsonEncode({'state': 'phone', 'busy': true});
        case 'telegramAccountAuth':
          expect(args.sublist(1), ['phone', '+91999']);
          return jsonEncode({'state': 'code', 'error': 'bad code'});
        case 'telegramAccountVideos':
          expect(args.sublist(1), ['@films', '', 'trailer']);
          return jsonEncode({
            'videos': [
              {'chat': '123', 'message': '9', 'title': 'Trailer', 'duration': 95, 'poster': 'data:image/jpeg;base64,AA'},
            ],
            'before': '55',
          });
        case 'telegramAccountPlay':
          expect(args.sublist(1), ['123', '9']);
          return true;
        default:
          return jsonEncode({'state': 'unsupported'});
      }
    });

    final status = await TelegramAccountService.status('default');
    expect(status.state, 'ready');
    expect(status.chats.map((chat) => chat.id), ['123', '456']);
    expect(status.chats.last.title, 'Films');

    final credentials = await TelegramAccountService.credentials('default', '1234', 'abc');
    expect(credentials.state, 'phone');
    expect(credentials.busy, isTrue);

    final auth = await TelegramAccountService.auth('default', 'phone', '+91999');
    expect(auth.state, 'code');
    expect(auth.error, 'bad code');

    final page = await TelegramAccountService.videos('default', '@films', search: 'trailer');
    expect(page.before, '55');
    expect(page.videos.single.title, 'Trailer');
    expect(page.videos.single.durationLabel, '1:35');

    await TelegramAccountService.play('default', '123', '9');
  });

  test('NetworkToolsService maps the native proxy, DNS, VPN and download calls', () async {
    mock((method, args) async {
      switch (method) {
        case 'getProxyPort':
          return 43210;
        case 'proxyStreamUrl':
          expect(args, ['https://cdn.example/a.m3u8', '{"Referer":"https://site.example/"}']);
          return 'http://127.0.0.1:43210/stream?url=abc';
        case 'configureAppDns':
          expect(args, ['cloudflare', true]);
          return true;
        case 'checkAppDns':
          return true;
        case 'setVpnEnabled':
          expect(args, [true, '1.1.1.1']);
          return false;
        case 'getVpnStatus':
          return true;
        case 'openProtectedEmbed':
          return true;
        case 'queueHikariDownload':
          expect(jsonDecode('${args.first}')['title'], 'Film');
          return 'hikari-1';
        case 'hikariDownloads':
          return jsonEncode([
            {'id': 'hikari-1', 'title': 'Film'},
          ]);
        case 'videoDownloadStatus':
          return jsonEncode({'state': 'downloading', 'bytes': 10, 'total': 100});
        case 'videoDownloadAction':
          expect(args, ['hikari-1', 'pause']);
          return true;
        default:
          return null;
      }
    });

    expect(await NetworkToolsService.proxyPort(), 43210);
    expect(
      await NetworkToolsService.proxyStreamUrl('https://cdn.example/a.m3u8', {'Referer': 'https://site.example/'}),
      'http://127.0.0.1:43210/stream?url=abc',
    );
    expect(await NetworkToolsService.configureAppDns('cloudflare', true), isTrue);
    expect(await NetworkToolsService.checkAppDns('cloudflare'), isTrue);
    expect(await NetworkToolsService.setVpnEnabled(true, '1.1.1.1'), isFalse);
    expect(await NetworkToolsService.vpnStatus(), isTrue);
    expect(await NetworkToolsService.openProtectedEmbed('https://embed.example/x'), isTrue);
    expect(await NetworkToolsService.queueDownload({'url': 'https://cdn.example/a.mp4', 'title': 'Film'}), 'hikari-1');
    expect((await NetworkToolsService.nativeDownloads()).single['title'], 'Film');
    expect((await NetworkToolsService.downloadStatus('hikari-1'))?['state'], 'downloading');
    expect(await NetworkToolsService.downloadAction('hikari-1', 'pause'), isTrue);
  });
}
