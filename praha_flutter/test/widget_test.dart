import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:praha_stream/app.dart';
import 'package:praha_stream/screens/more_screen.dart';
import 'package:praha_stream/services/app_state.dart';
import 'package:praha_stream/services/download_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> _state({String accent = 'aurora'}) async {
  SharedPreferences.setMockInitialValues({
    'praha3.settings': jsonEncode({'accent_id': accent, 'reduce_motion': true}),
  });
  return AppState.fromPrefs(await SharedPreferences.getInstance());
}

void main() {
  testWidgets('shell renders the five tabs and Home tries the built-in TMDB key at once', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = await _state();
    expect(state.usingBuiltInTmdb, isTrue);
    await tester.pumpWidget(PrahaApp(state: state, downloads: await DownloadManager.load(directory: Directory.systemTemp)));
    // The test HTTP client answers 400 to every request, so Home moves from its
    // skeleton to the retry card without ever showing the "Connect TMDB" setup.
    await tester.pumpAndSettle();

    expect(find.text('PRAHA'), findsOneWidget);
    expect(find.text('Connect TMDB'), findsNothing);
    expect(find.text('Home couldn’t load'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget); // active tab icon
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Discover'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Live TV'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Settings'), findsNothing); // Settings now lives behind More
  });

  testWidgets('More hub opens every ported section and Settings switches the palette', (tester) async {
    tester.view.physicalSize = const Size(800, 3400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = await _state();
    await tester.pumpWidget(PrahaApp(state: state, downloads: await DownloadManager.load(directory: Directory.systemTemp)));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Find any movie or series across TMDB.'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.grid_view_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Everything in PRAHA STREAM, one place.'), findsOneWidget);
    for (final label in ['Anime', 'Music', 'Audiobooks', 'Radio', 'Manga', 'Books', 'Shorts', 'Calendar', 'Collections', 'Telegram', 'Extensions', 'Settings']) {
      expect(find.text(label), findsOneWidget, reason: '$label tile should be in the More hub');
    }

    await tester.ensureVisible(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('METADATA'), findsOneWidget);
    expect(find.text('Built-in key active · works out of the box'), findsOneWidget);

    expect(find.text('Gold'), findsOneWidget);
    await tester.tap(find.text('Gold'));
    await tester.pumpAndSettle();
    expect(state.settings.accentId, 'gold');
    expect(state.settings.palette.accent, const Color(0xFFFFD45C));

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    await tester.pumpAndSettle();
    expect(find.byType(MoreScreen), findsOneWidget);
  });

  testWidgets('the library empty state invites the user to find something', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = await _state();
    await tester.pumpWidget(PrahaApp(state: state, downloads: await DownloadManager.load(directory: Directory.systemTemp)));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.bookmark_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Nothing in progress'), findsOneWidget);
    expect(find.text('Find something'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.live_tv_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Bring your own channels'), findsOneWidget);
  });
}
