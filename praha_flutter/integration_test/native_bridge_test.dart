import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:praha_stream/services/native_bridge.dart';
import 'package:praha_stream/services/torr_server_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the native bridge answers CloudStream and Hikari calls', (tester) async {
    final repos = await NativeBridge.invokeText('csRepositories');
    expect(repos.trim(), startsWith('['));
    final plugins = await NativeBridge.invokeText('csPlugins');
    expect(plugins.trim(), startsWith('['));
    final providers = await NativeBridge.invokeText('csProviders');
    expect(providers.trim(), startsWith('['));
    final installed = await NativeBridge.invokeText('hikiInstalled');
    expect(installed.trim(), startsWith('['));
  });

  testWidgets('TorrServer starts from the bundled binary, answers /echo and stops', (tester) async {
    final status = await TorrServerService.status();
    expect(status.running, isFalse);
    final port = await TorrServerService.ensureRunning();
    expect(port, greaterThan(0));
    final echo = await http.get(Uri.parse('http://127.0.0.1:$port/echo'));
    expect(echo.statusCode, 200);
    final running = await TorrServerService.status();
    expect(running.running, isTrue);
    await TorrServerService.stop();
    final stopped = await TorrServerService.status();
    expect(stopped.running, isFalse);
  });
}
