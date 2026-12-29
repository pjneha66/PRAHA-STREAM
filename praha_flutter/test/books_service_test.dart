import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/books_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  final bookJson = {
    'id': 1342,
    'title': 'Pride and Prejudice',
    'authors': [
      {'name': 'Austen, Jane'},
    ],
    'subjects': ['England -- Fiction', 'Love stories'],
    'languages': ['en'],
    'download_count': 12345,
    'formats': {
      'image/jpeg': 'https://covers.example/1342.jpg',
      'text/html': 'https://www.gutenberg.org/files/1342/1342-h/1342-h.htm',
      'text/plain; charset=utf-8': 'https://www.gutenberg.org/files/1342/1342-0.txt',
      'text/plain; charset=us-ascii': 'https://www.gutenberg.org/files/1342/1342.txt',
    },
  };

  test('parseGutendex picks the utf-8 plain text and cover', () {
    final book = BooksService.parseGutendex(bookJson)!;
    expect(book.id, 1342);
    expect(book.title, 'Pride and Prejudice');
    expect(book.authorsLabel, 'Austen, Jane');
    expect(book.textUrl, 'https://www.gutenberg.org/files/1342/1342-0.txt');
    expect(book.coverUrl, 'https://covers.example/1342.jpg');
    expect(book.htmlUrl, contains('1342-h.htm'));
    expect(book.downloads, 12345);
    expect(book.subjects, isNotEmpty);
    expect(BooksService.parseGutendex({'title': 'No id'}), isNull);
  });

  test('extractGutenbergBody strips the licence header and footer', () {
    const raw = 'The Project Gutenberg eBook of Pride\r\n'
        '*** START OF THE PROJECT GUTENBERG EBOOK PRIDE AND PREJUDICE ***\r\n'
        'It is a truth universally acknowledged.\r\n'
        '*** END OF THE PROJECT GUTENBERG EBOOK PRIDE AND PREJUDICE ***\r\n'
        'Licence text';
    final body = BooksService.extractGutenbergBody(raw);
    expect(body, 'It is a truth universally acknowledged.');
  });

  test('paragraphs splits on blank lines and drops empties', () {
    final paragraphs = BooksService.paragraphs('One.\n\n\nTwo.\n  \nThree.');
    expect(paragraphs, ['One.', 'Two.', 'Three.']);
  });

  test('search asks for popular books when empty and sends the query otherwise', () async {
    final urls = <Uri>[];
    final service = BooksService(httpClient: MockClient((request) async {
      urls.add(request.url);
      return _json({'results': [bookJson]});
    }));
    final popular = await service.search('');
    expect(popular.single.title, 'Pride and Prejudice');
    expect(urls[0].queryParameters['sort'], 'popular');

    await service.search('dickens');
    expect(urls[1].queryParameters['search'], 'dickens');
  });

  test('fetchText downloads and trims the book', () async {
    final service = BooksService(httpClient: MockClient((_) async => http.Response.bytes(
          utf8.encode('header\n*** START OF THE PROJECT GUTENBERG EBOOK X ***\nChapter one.\n*** END OF THE PROJECT GUTENBERG EBOOK X ***\nfooter'),
          200,
        )));
    final book = BooksService.parseGutendex(bookJson)!;
    final text = await service.fetchText(book);
    expect(text, 'Chapter one.');
  });

  test('a book without a plain text copy fails with BooksException', () async {
    final service = BooksService();
    const book = BookResult(id: 1, title: 'Scan only');
    await expectLater(() => service.fetchText(book), throwsA(isA<BooksException>()));
  });
}
