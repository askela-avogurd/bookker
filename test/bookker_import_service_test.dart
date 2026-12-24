import 'dart:convert';

import 'package:bookker/services/bookker_import_service.dart';
import 'package:bookker/services/library_csv_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Экспорт и импорт сохраняют текст и данные каталогов', () {
    const comment = " \r\n=Текст, с запятой и \"кавычками\".\r\n'Конец\n ";

    final original = <String, Object?>{
      'id': 42,
      'title': "'Название",
      'author': '+Автор',
      'status': 'read',
      'rating': 4.75,
      'comment': comment,
      'finished_at': '2026-12-24',
      'open_library_key': '/works/OL123W',
      'cover_id': 123,
      'google_books_id': 'volume-id',
      'cover_url': 'https://example.com/cover.jpg',
    };

    final rows = BookkerImportService.parse(
      LibraryCsvService.encode([original]),
    );

    final row = rows.single;
    final values = row.toDatabaseValues();

    expect(row.errors, isEmpty);
    expect(row.title, original['title']);
    expect(row.author, original['author']);
    expect(row.comment, comment);
    expect(row.rating, 4.75);
    expect(row.finishedAt, '2026-12-24');

    expect(values['open_library_key'], '/works/OL123W');
    expect(values['cover_id'], 123);
    expect(values['google_books_id'], 'volume-id');
    expect(values['cover_url'], 'https://example.com/cover.jpg');
    expect(values.containsKey('id'), isFalse);
  });

  test('Пустые поля остаются пустыми, дата не подставляется', () {
    final row = BookkerImportService.parse(
      LibraryCsvService.encode([
        {'title': 'Книга', 'author': '', 'status': 'read'},
      ]),
    ).single;

    expect(row.isValid, isTrue);
    expect(row.rating, isNull);
    expect(row.finishedAt, isNull);
    expect(row.comment, '');
    expect(row.catalogFields['cover_id'], isNull);
  });

  test('Не принимает неизвестный статус и невозможную дату', () {
    final rows = BookkerImportService.parse(
      LibraryCsvService.encode([
        {'title': 'Первая', 'author': 'Автор', 'status': 'unknown'},
        {
          'title': 'Вторая',
          'author': 'Автор',
          'status': 'read',
          'finished_at': '2026-02-31',
        },
      ]),
    );

    expect(rows.every((row) => !row.isValid), isTrue);
  });

  test('Не принимает неизвестную версию формата', () {
    final bytes = LibraryCsvService.encode([
      {'title': 'Книга', 'author': 'Автор', 'status': 'want'},
    ]);

    final changed = utf8
        .decode(bytes)
        .replaceFirst('1,apostrophe-prefix-v1', '99,apostrophe-prefix-v1');

    expect(
      () => BookkerImportService.parse(utf8.encode(changed)),
      throwsA(isA<FormatException>()),
    );
  });
}
