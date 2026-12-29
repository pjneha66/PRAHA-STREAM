import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:praha_stream/services/network_tools_service.dart';
import 'package:praha_stream/services/now_playing.dart';
import 'package:praha_stream/services/telegram_account_service.dart';
import 'package:praha_stream/services/ui_bridge.dart';

/// Verifies the native notification/media-session channel and the PiP probe
/// answer on device without throwing.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('now playing show/update/hide and PiP probe work', (tester) async {
    final service = NowPlayingService.instance;
    service.ensureInitialized();
    await service.show(
      title: 'PRAHA test',
      subtitle: 'Unit test · Source',
      isPlaying: true,
      positionMs: 1000,
      durationMs: 60000,
    );
    // Let the foreground service post its notification before hiding it (hiding
    // in the same frame races Android's startForeground requirement).
    await Future<void>.delayed(const Duration(milliseconds: 900));
    await service.update(
      title: 'PRAHA test',
      subtitle: 'Unit test · Source',
      isPlaying: false,
      positionMs: 2000,
      durationMs: 60000,
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await service.hide();
    final pip = await UiBridge.pipAvailable();
    expect(pip, isA<bool>());

    // Native network tools: the loopback proxy starts and DNS config answers.
    final port = await NetworkToolsService.proxyPort();
    expect(port, greaterThan(0));
    expect(await NetworkToolsService.configureAppDns('cloudflare', true), isTrue);
    expect(await NetworkToolsService.vpnStatus(), isA<bool>());

    // TDLib loads and answers a status on ARM without credentials saved.
    final account = await TelegramAccountService.status('default');
    expect(account.state, isNotEmpty);
    expect(account.state, isNot('unsupported'));

    // The native download queue answers its rows list.
    expect(await NetworkToolsService.nativeDownloads(), isA<List>());
  });
}
