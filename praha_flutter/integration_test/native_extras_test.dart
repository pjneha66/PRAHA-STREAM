import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:praha_stream/services/now_playing.dart';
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
    await service.update(
      title: 'PRAHA test',
      subtitle: 'Unit test · Source',
      isPlaying: false,
      positionMs: 2000,
      durationMs: 60000,
    );
    await service.hide();
    final pip = await UiBridge.pipAvailable();
    expect(pip, isA<bool>());
  });
}
