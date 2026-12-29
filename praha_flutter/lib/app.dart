import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'screens/shell.dart';
import 'services/app_state.dart';
import 'theme/praha_theme.dart';

/// Root widget: owns the theme (which follows the selected accent palette) and
/// exposes [AppState] to the whole tree.
class PrahaApp extends StatelessWidget {
  const PrahaApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppState>.value(
      value: state,
      child: Consumer<AppState>(
        builder: (context, app, _) {
          final theme = PrahaTheme.build(app.settings.palette);
          return MaterialApp(
            title: 'PRAHA STREAM',
            debugShowCheckedModeBanner: false,
            themeMode: ThemeMode.dark,
            theme: theme,
            darkTheme: theme,
            home: const ShellScreen(),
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
