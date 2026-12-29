import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/media_item.dart';
import 'app_state.dart';

/// Port of backupSyncService.scrobbleWatchProgress: when a title passes 75 %
/// watched, mirror it to Trakt.tv and/or Simkl if the user configured tokens.
class ScrobbleService {
  ScrobbleService._();

  static Future<void> scrobble({
    required MediaItem media,
    required double fraction,
    int? season,
    int? episode,
    String? episodeLabel,
    required AppSettings settings,
  }) async {
    if (fraction < 0.75) return;
    final ids = <String, dynamic>{
      if (media.imdbId != null && media.imdbId!.isNotEmpty) 'imdb': media.imdbId,
      if (media.id > 0) 'tmdb': media.id,
    };
    if (ids.isEmpty) return;
    if (season == null && episode == null && episodeLabel != null) {
      final match = RegExp(r'S(\d+).*?E(\d+)', caseSensitive: false).firstMatch(episodeLabel);
      if (match != null) {
        season = int.tryParse(match.group(1)!);
        episode = int.tryParse(match.group(2)!);
      }
    }
    final watchedAt = DateTime.now().toUtc().toIso8601String();
    final isMovie = media.type == MediaType.movie;

    final traktToken = settings.traktToken.trim();
    final traktClient = settings.traktClientId.trim();
    if (traktToken.isNotEmpty && traktClient.isNotEmpty) {
      final payload = isMovie
          ? {
              'movies': [
                {'ids': ids, 'watched_at': watchedAt}
              ]
            }
          : {
              'shows': [
                {
                  'ids': ids,
                  'seasons': [
                    {
                      'number': season ?? 1,
                      'episodes': [
                        {'number': episode ?? 1, 'watched_at': watchedAt}
                      ],
                    }
                  ],
                }
              ]
            };
      await _post('https://api.trakt.tv/sync/history', payload, {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $traktToken',
        'trakt-api-version': '2',
        'trakt-api-key': traktClient,
      });
    }

    final simklToken = settings.simklToken.trim();
    final simklClient = settings.simklClientId.trim();
    if (simklToken.isNotEmpty && simklClient.isNotEmpty) {
      final payload = isMovie
          ? {
              'movies': [
                {'ids': ids, 'watched_at': watchedAt}
              ]
            }
          : {
              'shows': [
                {
                  'title': media.title,
                  'ids': ids,
                  'seasons': [
                    {
                      'number': season ?? 1,
                      'episodes': [
                        {'number': episode ?? 1}
                      ],
                    }
                  ],
                }
              ]
            };
      await _post('https://api.simkl.com/sync/history', payload, {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $simklToken',
        'simkl-api-key': simklClient,
      });
    }
  }

  static Future<void> _post(String url, Map<String, dynamic> payload, Map<String, String> headers) async {
    final client = http.Client();
    try {
      await client.post(Uri.parse(url), headers: headers, body: jsonEncode(payload)).timeout(const Duration(seconds: 8));
    } catch (_) {
      // Scrobbling is best-effort; playback progress is already saved locally.
    } finally {
      client.close();
    }
  }
}
