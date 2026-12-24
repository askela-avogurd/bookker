import 'dart:convert';

import 'package:bookker/services/storygraph_import_service.dart';
import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const headers = [
    'Title',
    'Authors',
    'Read Status',
    'Star Rating',
    'Review',
    'Last Date Read',
  ];

  List<int> makeCsv(List<List<String>> rows) {
    final text = const ListToCsvConverter(eol: '\n')
        .convert([headers, ...rows]);

    return utf8.encode(text);
  }

  test('Сохраняет дробную оценку, кавычки и переносы', () {
    const review =
        'Первая строка, с запятой.\n'
        'Вторая — "с кавычками".';

    final rows = StoryGraphImportService.parse(
      makeCsv([
        ['Тестовая книга', 'Автор', 'read', '4.75', review, '2026-11-10'],
      ]),
    );

    expect(rows.single.isValid, isTrue);
    expect(rows.single.rating, 4.75);
    expect(rows.single.comment, review);
    expect(rows.single.finishedAt, '2026-11-10');
  });

  test('Не подставляет дату, если её нет', () {
    final rows = StoryGraphImportService.parse(
      makeCsv([
        ['Тестовая книга', 'Автор', 'read', '', '', ''],
      ]),
    );

    expect(rows.single.isValid, isTrue);
    expect(rows.single.rating, isNull);
    expect(rows.single.finishedAt, isNull);
    expect(rows.single.warnings, isNotEmpty);
  });

  test('Преобразует HTML-отзыв в текст', () {
    final rows = StoryGraphImportService.parse(
      makeCsv([
        [
          'Тестовая книга',
          'Автор',
          'read',
          '5',
          '<div>Первый &amp; второй<br>Новая строка</div>',
          '',
        ],
      ]),
    );

    expect(rows.single.comment, 'Первый & второй\nНовая строка');
  });

  test('Не исправляет невозможную дату автоматически', () {
    final rows = StoryGraphImportService.parse(
      makeCsv([
        ['Тестовая книга', 'Автор', 'read', '5', '', '2026-02-31'],
      ]),
    );

    expect(rows.single.isValid, isFalse);
    expect(rows.single.finishedAt, isNull);
  });

  test('Не подменяет неизвестный статус', () {
    final rows = StoryGraphImportService.parse(
      makeCsv([
        ['Тестовая книга', 'Автор', 'unknown', '', '', ''],
      ]),
    );

    expect(rows.single.isValid, isFalse);
    expect(rows.single.status, isNull);
  });

  test('Принимает UTF-8 BOM и дату через косую черту', () {
    final bytes = makeCsv([
      ['Тестовая книга', 'Автор', 'read', '4.5', '', '2026/11/10'],
    ]);

    final rows = StoryGraphImportService.parse([0xef, 0xbb, 0xbf, ...bytes]);

    expect(rows.single.isValid, isTrue);
    expect(rows.single.finishedAt, '2026-11-10');
  });

  test('Отклоняет CSV другого формата', () {
    final bytes = utf8.encode('title,author,status\nКнига,Автор,read\n');

    expect(
      () => StoryGraphImportService.parse(bytes),
      throwsA(isA<FormatException>()),
    );
  });
}
