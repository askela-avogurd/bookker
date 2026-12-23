import 'dart:convert';

import 'package:bookker/services/open_library_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('Поиск передаёт запрос и разбирает книгу', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'openlibrary.org');
      expect(request.url.path, '/search.json');
      expect(request.url.queryParameters['q'], 'Три мушкетера');
      expect(request.url.queryParameters['lang'], 'ru');

      return http.Response(
        jsonEncode({
          'docs': [
            {
              'key': '/works/OL123W',
              'title': 'Три мушкетера',
              'author_name': ['Александр Дюма'],
              'first_publish_year': 1844,
              'cover_i': 12345,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    addTearDown(client.close);

    final service = OpenLibraryService(client: client);
    final books = await service.search('Три мушкетера');

    expect(books, hasLength(1));
    expect(books.single.title, 'Три мушкетера');
    expect(books.single.author, 'Александр Дюма');
    expect(books.single.firstPublishYear, 1844);
    expect(books.single.coverId, 12345);
    expect(books.single.key, '/works/OL123W');
  });

  test('Отсутствие автора и обложки допустимо', () async {
    final client = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'docs': [
            {'key': '/works/OL456W', 'title': 'Книга без обложки'},
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    addTearDown(client.close);

    final service = OpenLibraryService(client: client);
    final books = await service.search('Книга');

    expect(books, hasLength(1));
    expect(books.single.author, isEmpty);
    expect(books.single.coverId, isNull);
    expect(books.single.firstPublishYear, isNull);
  });

  test('Ошибка сервера преобразуется в понятную ошибку', () async {
    final client = MockClient((request) async {
      return http.Response('Service unavailable', 503);
    });

    addTearDown(client.close);

    final service = OpenLibraryService(client: client);

    await expectLater(
      service.search('Книга'),
      throwsA(isA<OpenLibraryException>()),
    );
  });
}
