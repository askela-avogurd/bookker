import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class GoogleBooksBook {
  const GoogleBooksBook({
    required this.id,
    required this.title,
    required this.author,
    this.publishedDate,
    this.coverUrl,
  });

  final String id;
  final String title;
  final String author;
  final String? publishedDate;
  final String? coverUrl;

  static GoogleBooksBook? tryParse(Map<String, dynamic> json) {
    final rawId = json['id'];
    final info = json['volumeInfo'];

    if (rawId is! String ||
        rawId.trim().isEmpty ||
        info is! Map<String, dynamic>) {
      return null;
    }

    final rawTitle = info['title'];

    if (rawTitle is! String || rawTitle.trim().isEmpty) {
      return null;
    }

    final rawAuthors = info['authors'];

    final author = rawAuthors is List
        ? rawAuthors
              .whereType<String>()
              .map((value) => value.trim())
              .where((value) => value.isNotEmpty)
              .toSet()
              .join(', ')
        : '';

    final rawDate = info['publishedDate'];
    final publishedDate = rawDate is String && rawDate.trim().isNotEmpty
        ? rawDate.trim()
        : null;

    final images = info['imageLinks'];
    String? coverUrl;

    if (images is Map<String, dynamic>) {
      for (final field in ['thumbnail', 'smallThumbnail']) {
        final rawUrl = images[field];

        if (rawUrl is! String) continue;

        var uri = Uri.tryParse(rawUrl.trim());

        if (uri == null || uri.host.isEmpty) continue;

        // Google Books иногда возвращает HTTP-ссылки.
        // Переводим известный адрес обложек на HTTPS.
        if (uri.scheme == 'http' && uri.host == 'books.google.com') {
          uri = uri.replace(scheme: 'https');
        }

        if (uri.scheme != 'https') continue;

        coverUrl = uri.toString();
        break;
      }
    }

    return GoogleBooksBook(
      id: rawId.trim(),
      title: rawTitle.trim(),
      author: author,
      publishedDate: publishedDate,
      coverUrl: coverUrl,
    );
  }
}

class GoogleBooksException implements Exception {
  const GoogleBooksException(this.message);

  final String message;

  @override
  String toString() => message;
}

class GoogleBooksService {
  GoogleBooksService({http.Client? client, String? apiKey})
    : _client = client ?? http.Client(),
      _ownsClient = client == null,
      _apiKey = apiKey ?? const String.fromEnvironment('GOOGLE_BOOKS_API_KEY');

  final http.Client _client;
  final bool _ownsClient;
  final String _apiKey;

  Future<List<GoogleBooksBook>> search(String query) async {
    final cleanQuery = query.trim();

    if (cleanQuery.length < 2) {
      return const [];
    }

    if (_apiKey.trim().isEmpty) {
      throw const GoogleBooksException(
        'Не задан ключ Google Books API. '
        'Добавь GOOGLE_BOOKS_API_KEY '
        'в параметры запуска приложения.',
      );
    }

    final uri = Uri.https('www.googleapis.com', '/books/v1/volumes', {
      'q': cleanQuery,
      'maxResults': '20',
      'printType': 'books',
      'key': _apiKey.trim(),
    });

    try {
      final response = await _client
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 429) {
        throw const GoogleBooksException(
          'Google Books ограничил запросы. '
          'Возможно, исчерпана квота проекта. '
          'Проверь лимиты в Google Cloud Console.',
        );
      }

      if (response.statusCode == 400 ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        throw const GoogleBooksException(
          'Google Books отклонил запрос. '
          'Проверь ключ, его ограничения, '
          'включение Books API и квоты проекта.',
        );
      }

      if (response.statusCode != 200) {
        throw const GoogleBooksException(
          'Google Books временно недоступен. '
          'Попробуй повторить поиск позже.',
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));

      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Ожидался JSON-объект.');
      }

      final items = decoded['items'];

      if (items == null && decoded['totalItems'] == 0) {
        return const [];
      }

      if (items is! List) {
        throw const FormatException('В ответе отсутствует список книг.');
      }

      final books = <GoogleBooksBook>[];

      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;

        final book = GoogleBooksBook.tryParse(item);

        if (book != null) {
          books.add(book);
        }
      }

      return books;
    } on TimeoutException {
      throw const GoogleBooksException(
        'Сервер не ответил вовремя. '
        'Проверь интернет и повтори поиск.',
      );
    } on http.ClientException {
      // Не выводим исходное исключение:
      // оно может содержать URL с ключом.
      throw const GoogleBooksException(
        'Не удалось подключиться к Google Books. '
        'Проверь подключение к интернету.',
      );
    } on FormatException {
      throw const GoogleBooksException(
        'Google Books вернул ответ '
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
