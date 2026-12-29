import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/audiobook_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _bookJson({String id = '47', String title = 'Count of Monte Cristo'}) => {
      'id': id,
      'title': title,
      'description': '<i>The Count</i> of Monte Cristo.<br><br>An adventure.',
      'language': 'English',
      'totaltimesecs': '179055',
      'num_sections': '128',
      'url_librivox': 'https://librivox.org/the-count-of-monte-cristo/',
      'url_text_source': 'https://www.gutenberg.org/ebooks/1184',
      'authors': [
        {'first_name': 'Alexandre', 'last_name': 'Dumas'},
      ],
      'sections': [
        {
          'id': '121010',
          'section_number': '1',
          'title': 'Marseilles–The Arrival',
          'listen_url': 'https://www.archive.org/download/x/part1.mp3',
          'playtime': '1179',
          'language': 'English',
        },
        {
          'id': '121011',
          'section_number': '2',
          'title': 'No url',
          'listen_url': '',
        },
      ],
    };

void main() {
  test('parseBook reads authors, chapters and clean description', () {
    final book = AudiobookService.parseBook(_bookJson())!;
    expect(book.id, '47');
    expect(book.title, 'Count of Monte Cristo');
    expect(book.authorsLabel, 'Alexandre Dumas');
    expect(book.description, contains('The Count of Monte Cristo.'));
    expect(book.description.contains('<'), isFalse);
    expect(book.totalSeconds, 179055);
    expect(book.totalLabel, '49h 44m');
    expect(book.sections, hasLength(1));
    final section = book.sections.single;
    expect(section.number, 1);
    expect(section.title, 'Marseilles–The Arrival');
    expect(section.listenUrl, 'https://www.archive.org/download/x/part1.mp3');
    expect(section.seconds, 1179);
    expect(section.durationLabel, '19m');
  });

  test('parseBook tolerates books without sections', () {
    final book = AudiobookService.parseBook(_bookJson()..remove('sections'))!;
    expect(book.sections, isEmpty);
    expect(book.sectionCount, 128);
    expect(AudiobookService.parseBook({'id': '', 'title': 'x'}), isNull);
  });

  test('empty query lists the latest audiobooks', () async {
    late Uri seen;
    final service = AudiobookService(httpClient: MockClient((request) async {
      seen = request.url;
      return _json({
        'books': [_bookJson()],
      });
    }));
    final books = await service.search('');
    expect(books.single.title, 'Count of Monte Cristo');
    expect(seen.queryParameters['format'], 'json');
    expect(seen.queryParameters['extended'], '1');
    expect(seen.queryParameters['limit'], '24');
    expect(seen.queryParameters.containsKey('title'), isFalse);
  });

  test('a query asks title and author filters and merges without duplicates', () async {
    final queried = <String>[];
    final service = AudiobookService(httpClient: MockClient((request) async {
      if (request.url.queryParameters.containsKey('title')) {
        queried.add('title');
        return _json({
          'books': [_bookJson(id: '1', title: 'Pride and Prejudice')],
        });
      }
      queried.add('author');
      return _json({
        'books': [_bookJson(id: '1', title: 'Pride and Prejudice'), _bookJson(id: '2', title: 'Emma')],
      });
    }));
    final books = await service.search('austen');
    expect(queried, containsAll(['title', 'author']));
    expect(books.map((b) => b.id).toList(), ['1', '2']);
  });

  test('a failed LibriVox answer becomes an AudiobookException', () async {
    final service = AudiobookService(httpClient: MockClient((_) async => _json({'error': 'down'}, 500)));
    await expectLater(() => service.search(''), throwsA(isA<AudiobookException>()));
  });
}
