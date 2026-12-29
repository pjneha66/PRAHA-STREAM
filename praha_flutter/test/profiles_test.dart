import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/models/media_item.dart';
import 'package:praha_stream/services/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _movie = MediaItem(id: 1, type: MediaType.movie, title: 'Film One', overview: 'Plot');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppState> fresh([Map<String, Object> initial = const {}]) async {
    SharedPreferences.setMockInitialValues(initial);
    return AppState.fromPrefs(await SharedPreferences.getInstance());
  }

  test('the default profile keeps the original keys and starts unlocked', () async {
    final state = await fresh({
      'praha3.watchlist': jsonEncode([_movie.toJson()]),
    });
    expect(state.profiles.single.id, AppState.defaultProfileId);
    expect(state.profile.name, 'Main');
    expect(state.locked, isFalse);
    expect(state.isInWatchlist(_movie), isTrue);
  });

  test('a new profile starts empty and its data stays separate from the default one', () async {
    final state = await fresh();
    state.toggleWatchlist(_movie);
    final id = state.createProfile('Kids', emoji: '🎮');
    expect(state.profile.id, id);
    expect(state.profile.name, 'Kids');
    expect(state.watchlist, isEmpty);

    state.toggleWatchlist(_movie); // in Kids only
    expect(state.isInWatchlist(_movie), isTrue);
    state.switchProfile(AppState.defaultProfileId, unlocked: true);
    expect(state.profile.name, 'Main');
    expect(state.isInWatchlist(_movie), isTrue); // Main's own copy

    state.switchProfile(id, unlocked: true);
    state.deleteProfile(id);
    expect(state.profile.id, AppState.defaultProfileId);
    expect(state.profiles.any((p) => p.id == id), isFalse);
    expect(state.watchlist, hasLength(1));
  });

  test('a PIN locks the active profile, unlocks with the right code and persists', () async {
    final state = await fresh();
    state.setProfilePin(AppState.defaultProfileId, '2468');
    expect(state.hasPin, isTrue);
    state.lock();
    expect(state.locked, isTrue);
    expect(state.unlockWithPin('1111'), isFalse);
    expect(state.locked, isTrue);
    expect(state.unlockWithPin('2468'), isTrue);
    expect(state.locked, isFalse);

    // A restart asks for the PIN again, and the stored value is stretched.
    final reloaded = AppState.fromPrefs(await SharedPreferences.getInstance());
    expect(reloaded.locked, isTrue);
    expect(reloaded.profile.pinHash.startsWith('pbkdf2\$'), isTrue);
    expect(reloaded.unlockWithPin('2468'), isTrue);
  });

  test('switching to a profile with a PIN locks the app until it is entered', () async {
    final state = await fresh();
    final id = state.createProfile('Locked');
    state.setProfilePin(id, '1357');
    state.switchProfile(AppState.defaultProfileId, unlocked: true);
    state.switchProfile(id);
    expect(state.locked, isTrue);
    expect(state.verifyProfilePin(id, '1357'), isTrue);
    expect(state.verifyProfilePin(id, '0000'), isFalse);
  });

  test('clearing a PIN unlocks the profile and the default profile cannot be deleted', () async {
    final state = await fresh();
    state.setProfilePin(AppState.defaultProfileId, '4444');
    state.setProfilePin(AppState.defaultProfileId, '');
    expect(state.hasPin, isFalse);
    expect(state.locked, isFalse);
    state.deleteProfile(AppState.defaultProfileId);
    expect(state.profiles.where((p) => p.id == AppState.defaultProfileId), hasLength(1));
  });
}
