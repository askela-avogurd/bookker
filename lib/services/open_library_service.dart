import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/open_library_book.dart';

class OpenLibraryException implements Exception {
  const OpenLibraryException(this.message);

  final String message;

  @override
  String toString() => message;
}

class OpenLibraryService {
  OpenLibraryService({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  Future<List<OpenLibraryBook>> search(String query) async {
    final cleanQuery = query.trim();

    if (cleanQuery.length < 2) {
      return const [];
    }

    final uri = Uri.https('openlibrary.org', '/search.json', {
      'q': cleanQuery,
      'lang': 'ru',
      'limit': '20',
      'fields': 'key,title,author_name,first_publish_year,cover_i',
    });

    try {
      final response = await _client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'Bookker/1.0',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 429) {
        throw const OpenLibraryException(
          'Слишком много запросов. '
          'Подожди немного и повтори поиск.',
        );
      }

      if (response.statusCode != 200) {
        throw const OpenLibraryException(
          'Open Library временно недоступна. '
          'Попробуй повторить поиск позже.',
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));

      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Ожидался JSON-объект.');
      }

      final docs = decoded['docs'];

      if (docs is! List) {
        throw const FormatException('В ответе отсутствует список книг.');
      }

      final books = <OpenLibraryBook>[];

      for (final doc in docs) {
        if (doc is! Map<String, dynamic>) continue;

        final book = OpenLibraryBook.tryParse(doc);

        if (book != null) {
          books.add(book);
        }
      }

      return books;
    } on TimeoutException {
      throw const OpenLibraryException(
        'Сервер не ответил вовремя. '
        'Проверь интернет и повтори поиск.',
      );
    } on http.ClientException {
      throw const OpenLibraryException(
        'Не удалось подключиться к Open Library. '
        'Проверь подключение к интернету.',
      );
    } on FormatException {
      throw const OpenLibraryException(
        'Open Library вернула ответ '
        'в неожиданном формате.',
      );
    }
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
