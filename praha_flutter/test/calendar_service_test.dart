import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/calendar_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  group('SIMKL anime calendar', () {
    test('reads flat and nested entries and sorts them by air time', () {
      final body = jsonEncode({
        'anime': [
          {
            'anime': {
              'title': 'Nested Show',
              'ids': {'tmdb': 111},
              'poster': 'nested-poster',
            },
            'airing_at': '2026-12-31T10:00:00Z',
          },
          {
            'title': 'Flat Show',
            'poster': 'flat-poster',
            'date': '2026-12-30T09:30:00Z',
            'episode': {'episode': 5},
          },
        ],
      });
      final entries = CalendarService.parseSimklAnime(body);
      expect(entries.map((e) => e.title).toList(), ['Flat Show', 'Nested Show']);
      expect(entries.first.kind, 'anime');
      expect(entries.first.episode, 5);
      expect(entries.first.posterUrl, 'https://simkl.in/posters/flat-poster_m.jpg');
      expect(entries.last.media?.id, 111);
    });

    test('ignores invalid json and entries without a date or title', () {
      expect(CalendarService.parseSimklAnime('not json'), isEmpty);
      final body = jsonEncode({
        'items': [
          {'title': '', 'date': '2026-12-30'},
          {'title': 'No Date'},
          {'date': '2026-12-30'},
        ],
      });
      expect(CalendarService.parseSimklAnime(body), isEmpty);
    });
  });

  group('groupByDay', () {
    test('labels Today, Tomorrow and weekdays with a fixed clock', () {
      final now = DateTime(2026, 12, 29, 12);
      final entries = [
        CalendarEntry(kind: 'movie', title: 'Zulu Film', date: DateTime(2026, 12, 31)),
        CalendarEntry(kind: 'movie', title: 'Alpha Film', date: DateTime(2026, 12, 31)),
        CalendarEntry(kind: 'movie', title: 'Today Film', date: DateTime(2026, 12, 29)),
        CalendarEntry(kind: 'anime', title: 'Tomorrow Episode', date: DateTime(2026, 12, 30)),
      ];
      final groups = CalendarService.groupByDay(entries, now: now);
      expect(groups.map((g) => g.label).toList(), [
        'Today, Dec 29, 2026',
        'Tomorrow, Dec 30, 2026',
        'Thu, Dec 31, 2026',
      ]);
      expect(groups.last.entries.map((e) => e.title).toList(), ['Alpha Film', 'Zulu Film']);
    });
  });

  test('tmdbCalendar groups upcoming films and sends region and key', () async {
    late Uri seen;
    final service = CalendarService(
      tmdbApiKey: 'test-key',
      httpClient: MockClient((request) async {
        seen = request.url;
        return _json({
          'page': 1,
          'total_pages': 1,
          'results': [
            {
              'id': 55,
              'title': 'Future Film',
              'release_date': '2027-01-02',
              'poster_path': '/poster.jpg',
              'overview': 'Coming.',
              'genre_ids': [28],
            },
            {
              'id': 56,
              'title': 'Barely Released',
              'release_date': '2020-01-01',
            },
          ],
        });
      }),
    );
    final now = DateTime(2026, 12, 29, 12);
    final groups = await service.tmdbCalendar('movie', 'IN', now: now);
    expect(seen.path, '/3/movie/upcoming');
    expect(seen.queryParameters['region'], 'IN');
    expect(seen.queryParameters['api_key'], 'test-key');
    expect(groups.single.entries.single.title, 'Future Film');
    expect(groups.single.entries.single.posterUrl, 'https://image.tmdb.org/t/p/w500/poster.jpg');
    expect(groups.single.entries.single.media?.id, 55);
  });

  test('tmdbCalendar series lists airing series under today', () async {
    final service = CalendarService(
      tmdbApiKey: 'k',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/3/tv/on_the_air');
        return _json({
          'page': 1,
          'total_pages': 1,
          'results': [
            {'id': 7, 'name': 'Airing Show', 'first_air_date': '2025-01-01', 'poster_path': '/p.jpg'},
          ],
        });
      }),
    );
    final now = DateTime(2026, 12, 29, 12);
    final groups = await service.tmdbCalendar('tv', 'US', now: now);
    expect(groups.single.label, startsWith('Today'));
    final media = groups.single.entries.single.media!;
    expect(media.title, 'Airing Show');
    expect(media.type.name, 'tv');
  });
}
