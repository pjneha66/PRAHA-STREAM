import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:praha_stream/app.dart';
import 'package:praha_stream/services/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> _state({String accent = 'aurora'}) async {
  SharedPreferences.setMockInitialValues({
    'praha3.settings': jsonEncode({'accent_id': accent, 'reduce_motion': true}),
  });
  return AppState.fromPrefs(await SharedPreferences.getInstance());
}

void main() {
  testWidgets('shell renders the tabs and Home tries the built-in TMDB key at once', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = await _state();
    expect(state.usingBuiltInTmdb, isTrue);
    await tester.pumpWidget(PrahaApp(state: state));
    // The test HTTP client answers 400 to every request, so Home moves from its
    // skeleton to the retry card without ever showing the "Connect TMDB" setup.
    await tester.pumpAndSettle();

    expect(find.text('PRAHA'), findsOneWidget);
    expect(find.text('Connect TMDB'), findsNothing);
    expect(find.text('Home couldn’t load'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget); // active tab icon
    expect(find.text('Home'), findsOneWidget);
    // The other tabs are laid out in the IndexedStack; their labels exist both
    // in the nav bar and as page headers.
    expect(find.text('Discover'), findsOneWidget);
    expect(find.text('Live TV'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('navigation switches tabs and accent selection updates the theme', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = await _state();
    await tester.pumpWidget(PrahaApp(state: state));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Find any movie or series across TMDB.'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('METADATA'), findsOneWidget);
    expect(find.text('Built-in key active · works out of the box'), findsOneWidget);

    expect(find.text('Gold'), findsOneWidget);
    await tester.tap(find.text('Gold'));
    await tester.pumpAndSettle();
    expect(state.settings.accentId, 'gold');
    expect(state.settings.palette.accent, const Color(0xFFFFD45C));

    await tester.tap(find.byIcon(Icons.live_tv_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Bring your own channels'), findsOneWidget);
  });

  testWidgets('the library empty state invites the user to find something', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = await _state();
    await tester.pumpWidget(PrahaApp(state: state));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.bookmark_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Nothing in progress'), findsOneWidget);
    expect(find.text('Find something'), findsOneWidget);
  });
}
