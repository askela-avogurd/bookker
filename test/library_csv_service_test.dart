import 'dart:convert';

import 'package:bookker/services/library_csv_service.dart';
import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';

List<List<dynamic>> decodeExport(List<int> bytes) {
  // BOM проверяется непосредственно в байтах:
  // EF BB BF — представление BOM в UTF-8.
  expect(bytes.length, greaterThanOrEqualTo(3));
  expect(
    bytes.take(3).toList(),
    equals(<int>[0xEF, 0xBB, 0xBF]),
    reason: 'Экспорт должен начинаться с UTF-8 BOM.',
  );

  // Убираем уже проверенный BOM и декодируем сам CSV.
  final text = utf8.decode(bytes.sublist(3));

  return const CsvToListConverter(
    shouldParseNumbers: false,
    eol: '\r\n',
  ).convert(text);
}

Map<String, dynamic> firstBook(List<List<dynamic>> rows) {
  final header = rows.first.map((value) => value.toString()).toList();

  return Map<String, dynamic>.fromIterables(header, rows[1]);
}

void main() {
  test('CSV сохраняет кириллицу, кавычки и многострочный комментарий', () {
    const comment = 'Первая строка, с запятой.\nВторая — с "кавычками".';

    final books = <Map<String, Object?>>[
      {
        'id': 7,
        'title': 'Книга, "особенное" издание',
        'author': 'Автор Ёлкин',
        'status': 'read',
        'rating': 4.5,
        'comment': comment,
        'finished_at': '2026-12-24',
      },
    ];

    final rows = decodeExport(LibraryCsvService.encode(books));
    final book = firstBook(rows);

    expect(book['title'], 'Книга, "особенное" издание');
    expect(book['author'], 'Автор Ёлкин');
    expect(book['comment'], comment);
    expect(book['rating'], '4.5');
    expect(book['finished_at'], '2026-12-24');
    expect(book['bookker_csv_version'], '1');
    expect(book['text_encoding'], 'apostrophe-prefix-v1');
  });

  test('Отсутствующие оценка и дата остаются пустыми', () {
    final rows = decodeExport(
      LibraryCsvService.encode([
        {
          'title': 'Без оценки и даты',
          'author': '',
          'status': 'read',
          'rating': null,
          'finished_at': null,
        },
      ]),
    );

    final book = firstBook(rows);

    expect(book['rating'], '');
    expect(book['finished_at'], '');
    expect(book['author'], '');
    expect(book['status'], 'read');
  });

  test('Опасное начало текста и исходный апостроф экранируются', () {
    final rows = decodeExport(
      LibraryCsvService.encode([
        {'title': '=1+1', 'author': "'Псевдоним", 'comment': '\t=2+2'},
      ]),
    );

    final book = firstBook(rows);

    expect(book['title'], "'=1+1");
    expect(book['author'], "''Псевдоним");
    expect(book['comment'], "'\t=2+2");
  });

  test('Экспорт сохраняет данные источников и не меняет исходную запись', () {
    final original = <String, Object?>{
      'id': 12,
      'title': 'Название',
      'author': 'Автор',
      'status': 'want',
      'comment': '=1+1',
      'google_books_id': 'example-volume-id',
      'cover_url': 'https://example.com/cover.jpg',
      'open_library_key': '/works/OL123W',
      'cover_id': 123,
    };

    final rows = decodeExport(LibraryCsvService.encode([original]));

    final book = firstBook(rows);

    expect(book['google_books_id'], 'example-volume-id');
    expect(book['cover_url'], 'https://example.com/cover.jpg');
    expect(book['open_library_key'], '/works/OL123W');
    expect(book['cover_id'], '123');

    expect(original['comment'], '=1+1');
    expect(original['title'], 'Название');
  });
}
