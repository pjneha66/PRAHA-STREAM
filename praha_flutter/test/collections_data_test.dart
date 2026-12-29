import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/data/collections_data.dart';
import 'package:praha_stream/models/media_item.dart';

void main() {
  test('the curated collections are complete and uniquely identified', () {
    expect(featuredCollections, isNotEmpty);
    final ids = <String>{};
    for (final collection in featuredCollections) {
      expect(collection.id.isNotEmpty, isTrue);
      expect(collection.title.isNotEmpty, isTrue);
      expect(['franchise', 'universe'], contains(collection.kind));
      expect(ids.add(collection.id), isTrue, reason: 'duplicate collection id ${collection.id}');
      expect(collection.members, isNotEmpty, reason: '${collection.id} has no members');
      for (final member in collection.members) {
        expect(member.title.isNotEmpty, isTrue);
        expect(member.tmdbId, greaterThan(0));
        expect(member.imdbId, startsWith('tt'));
      }
    }
    expect(featuredCollections.length, greaterThanOrEqualTo(10));
  });

  test('members map to MediaItems with a MetaHub poster and their TMDB identity', () {
    final marvel = featuredCollections.firstWhere((c) => c.id == 'marvel');
    expect(marvel.kind, 'universe');
    expect(marvel.kindLabel, 'Shared universe');
    final ironMan = marvel.members.first.toMediaItem();
    expect(ironMan.title, 'Iron Man');
    expect(ironMan.id, 1726);
    expect(ironMan.type, MediaType.movie);
    expect(ironMan.imdbId, 'tt0371746');
    expect(ironMan.releaseDate, '2008');
    expect(ironMan.posterUrl, 'https://images.metahub.space/poster/medium/tt0371746/img');
    expect(ironMan.key, 'movie:1726');

    final wandavision = marvel.members.firstWhere((m) => m.series).toMediaItem();
    expect(wandavision.type, MediaType.tv);
    expect(wandavision.stremioType, 'series');
  });

  test('both kinds exist for the filters', () {
    expect(featuredCollections.any((c) => c.kind == 'franchise'), isTrue);
    expect(featuredCollections.any((c) => c.kind == 'universe'), isTrue);
    expect(featuredCollections.firstWhere((c) => c.id == 'back-to-the-future').kindLabel, 'Movie franchise');
  });
}
