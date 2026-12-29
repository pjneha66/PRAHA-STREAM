import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/models/media_item.dart';

void main() {
  group('MediaItem.fromTmdb', () {
    test('maps a movie result', () {
      final item = MediaItem.fromTmdb({
        'id': 603,
        'media_type': 'movie',
        'title': 'The Matrix',
        'overview': 'A hacker learns the truth.',
        'poster_path': '/poster.jpg',
        'backdrop_path': '/backdrop.jpg',
        'release_date': '1999-03-30',
        'vote_average': 8.2,
        'vote_count': 25000,
        'genre_ids': [28, 878],
        'imdb_id': 'tt0133093',
      }, typeHint: MediaType.movie);
      expect(item.key, 'movie:603');
      expect(item.typeLabel, 'Movie');
      expect(item.year, '1999');
      expect(item.posterUrl, 'https://image.tmdb.org/t/p/w500/poster.jpg');
      expect(item.backdropUrl, 'https://image.tmdb.org/t/p/w1280/backdrop.jpg');
      expect(item.ratingLabel, '8.2');
      expect(item.stremioType, 'movie');
      expect(item.stremioId, 'tt0133093');
      expect(item.genreIds, [28, 878]);
    });

    test('maps a series payload without media_type using the tv hint', () {
      final item = MediaItem.fromTmdb({
        'id': 1399,
        'name': 'Game of Thrones',
        'overview': '',
        'first_air_date': '2011-04-17',
        'vote_average': 8.4,
        'number_of_seasons': 8,
        'genres': [
          {'id': 18, 'name': 'Drama'},
        ],
      }, typeHint: MediaType.tv);
      expect(item.key, 'tv:1399');
      expect(item.title, 'Game of Thrones');
      expect(item.typeLabel, 'Series');
      expect(item.stremioType, 'series');
      expect(item.numberOfSeasons, 8);
      expect(item.genres, ['Drama']);
      expect(item.stremioId, 'tmdb:1399');
    });

    test('returns null for person results and invalid rows', () {
      expect(MediaItem.tryFromTmdb({'media_type': 'person', 'id': 5, 'name': 'Actor'}), isNull);
      expect(MediaItem.tryFromTmdb({'id': 0, 'title': 'No id'}), isNull);
      expect(MediaItem.tryFromTmdb({'id': 7}), isNull);
    });

    test('json round-trip keeps identity', () {
      const original = MediaItem(
        id: 42,
        type: MediaType.tv,
        title: 'Show',
        overview: 'Plot',
        releaseDate: '2020-01-01',
        voteAverage: 7.5,
        genres: ['Comedy'],
        numberOfSeasons: 3,
      );
      final copy = MediaItem.fromJson(original.toJson());
      expect(copy, original);
      expect(copy.title, 'Show');
      expect(copy.numberOfSeasons, 3);
      expect(copy.genres, ['Comedy']);
    });
  });

  group('Episode', () {
    test('formats the code and still url', () {
      final episode = Episode.fromTmdb({
        'season_number': 1,
        'episode_number': 2,
        'name': 'Pilot',
        'overview': 'Start.',
        'still_path': '/still.jpg',
        'air_date': '2020-01-02',
        'runtime': 48,
        'vote_average': 8.0,
      }, 1);
      expect(episode.code, 'S01 · E02');
      expect(episode.stillUrl, 'https://image.tmdb.org/t/p/w500/still.jpg');
      expect(episode.runtimeLabel, '48m');
      expect(episode.voteAverage, 8.0);
    });
  });

  group('WatchProgress', () {
    test('round-trips through json and computes the fraction', () {
      const media = MediaItem(id: 1, type: MediaType.movie, title: 'Film', overview: '');
      final entry = WatchProgress(
        media: media,
        position: 300,
        duration: 1200,
        updatedAt: 123,
        episodeLabel: 'S1 · E2',
      );
      final copy = WatchProgress.tryFromJson(entry.toJson());
      expect(copy, isNotNull);
      expect(copy!.progress, closeTo(0.25, 0.001));
      expect(copy.media.title, 'Film');
      expect(copy.episodeLabel, 'S1 · E2');
      expect(copy.remainingLabel, '15m left');
    });

    test('invalid payload returns null', () {
      expect(WatchProgress.tryFromJson({'media': 'nope'}), isNull);
      expect(WatchProgress.tryFromJson({'media': {'id': 1, 'title': ''}}), isNull);
    });
  });
}
