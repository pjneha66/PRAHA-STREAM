import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'screens/lock_screen.dart';
import 'screens/shell.dart';
import 'services/app_state.dart';
import 'services/download_manager.dart';
import 'theme/praha_theme.dart';

/// Root widget: owns the theme (which follows the selected accent palette) and
/// exposes [AppState] and the downloads manager to the whole tree.
class PrahaApp extends StatelessWidget {
  const PrahaApp({super.key, required this.state, required this.downloads});

  final AppState state;
  final DownloadManager downloads;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: state),
        ChangeNotifierProvider<DownloadManager>.value(value: downloads),
      ],
      child: Consumer<AppState>(
        builder: (context, app, _) {
          final theme = PrahaTheme.build(app.settings.palette);
          return MaterialApp(
            title: 'PRAHA STREAM',
            debugShowCheckedModeBanner: false,
            themeMode: ThemeMode.dark,
            theme: theme,
            darkTheme: theme,
            home: const RootGate(),
            builder: (context, child) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: media.copyWith(
                  disableAnimations: media.disableAnimations || app.settings.reduceMotion,
                ),
                child: child ?? const SizedBox.shrink(),
              );
            },
          );
        },
      ),
    );
  }
}

/// The one route: the lock screen while the active profile is locked, the app
/// shell otherwise. Switching profiles or unlocking swaps it in place.
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, app, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: app.locked ? const LockScreen(key: ValueKey('lock')) : const ShellScreen(key: ValueKey('shell')),
      ),
    );
  }
}
