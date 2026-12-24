import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

class StoryGraphImportRow {
  const StoryGraphImportRow({
    required this.recordNumber,
    required this.title,
    required this.author,
    required this.status,
    required this.rating,
    required this.comment,
    required this.finishedAt,
    required this.errors,
    required this.warnings,
    this.catalogFields = const <String, Object?>{},
  });

  // Номер записи, а не физической строки:
  // один отзыв может занимать несколько строк CSV.
  final int recordNumber;

  final String title;
  final String author;
  final String? status;
  final double? rating;
  final String comment;
  final String? finishedAt;

  final List<String> errors;
  final List<String> warnings;

  final Map<String, Object?> catalogFields;

  bool get isValid => errors.isEmpty;

  Map<String, Object?> toDatabaseValues() {
    if (!isValid || status == null) {
      throw StateError('Запись содержит ошибки.');
    }

    return {
      ...catalogFields,
      'title': title,
      'author': author,
      'status': status,
      'rating': rating,
      'comment': comment,
      'finished_at': finishedAt,
    };
  }
}

class StoryGraphImportService {
  static const maxFileBytes = 5 * 1024 * 1024;

  static const _statuses = <String, String>{
    'to-read': 'want',
    'currently-reading': 'reading',
    'read': 'read',
  };

  static List<StoryGraphImportRow> parse(List<int> bytes) {
    if (bytes.length > maxFileBytes) {
      throw const FormatException(
        'Файл слишком большой. Ограничение этого импорта — 5 МБ.',
      );
    }

    if (bytes.length >= 2 &&
        ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
            (bytes[0] == 0xfe && bytes[1] == 0xff))) {
      throw const FormatException(
        'Нужен CSV в кодировке UTF-8. '
        'Этот файл, вероятно, сохранён в UTF-16.',
      );
    }

    String text;

    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw const FormatException(
        'Не удалось прочитать файл как UTF-8. '
        'Выбери исходный CSV, выгруженный из StoryGraph.',
      );
    }

    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }

    // Поддерживаем окончания строк Windows, Unix и старого Mac.
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    if (text.trim().isEmpty) {
      throw const FormatException('Выбран пустой файл.');
    }

    late final List<List<dynamic>> records;

    try {
      records = const CsvToListConverter(
        shouldParseNumbers: false,
        allowInvalid: false,
        eol: '\n',
      ).convert(text);
    } on FormatException {
      throw const FormatException(
        'Не удалось разобрать CSV. '
        'Проверь разделители и парные кавычки.',
      );
    }

    if (records.isEmpty) {
      throw const FormatException('В файле нет заголовка.');
    }

    final headers = records.first
        .map((cell) => cell.toString().trim())
        .toList();

    if (headers.toSet().length != headers.length) {
      throw const FormatException('В CSV повторяются названия столбцов.');
    }

    const requiredHeaders = [
      'Title',
      'Authors',
      'Read Status',
      'Star Rating',
      'Review',
      'Last Date Read',
    ];

    final missing = requiredHeaders
        .where((header) => !headers.contains(header))
        .toList();

    if (missing.isNotEmpty) {
      throw FormatException(
        'Это не поддерживаемый экспорт StoryGraph. '
        'Не найдены столбцы: ${missing.join(', ')}.',
      );
    }

    final indexes = <String, int>{
      for (var i = 0; i < headers.length; i++) headers[i]: i,
    };

    final result = <StoryGraphImportRow>[];

    for (var i = 1; i < records.length; i++) {
      final record = records[i];

      if (record.every((cell) => cell.toString().trim().isEmpty)) {
        continue;
      }

      if (record.length != headers.length) {
        throw FormatException(
          'Запись №$i содержит неверное количество полей. '
          'Импорт остановлен, чтобы не перепутать данные.',
        );
      }

      String field(String header) {
        return record[indexes[header]!].toString().trim();
      }

      final errors = <String>[];
      final warnings = <String>[];

      final title = field('Title');
      final author = field('Authors');

      if (title.isEmpty) {
        errors.add('Не указано название.');
      }

      if (author.isEmpty) {
        warnings.add('Автор не указан.');
      }

      final rawStatus = field('Read Status');
      final status = _statuses[rawStatus.toLowerCase()];

      if (status == null) {
        errors.add(
          rawStatus.isEmpty
              ? 'Не указан статус.'
              : 'Неподдерживаемый статус: $rawStatus.',
        );
      }

      final rawRating = field('Star Rating');
      double? rating;

      if (rawRating.isNotEmpty) {
        rating = double.tryParse(rawRating.replaceAll(',', '.'));

        if (rating == null || !rating.isFinite || rating < 0 || rating > 5) {
          errors.add('Оценка должна быть числом от 0 до 5.');
          rating = null;
        }
      }

      final rawDate = field('Last Date Read');
      String? finishedAt;

      if (rawDate.isNotEmpty) {
        final parsedDate = _parseDate(rawDate);

        if (parsedDate == null) {
          errors.add(
            'Не удалось распознать дату завершения: $rawDate. '
            'Ожидается ГГГГ-ММ-ДД или ГГГГ/ММ/ДД.',
          );
        } else if (status == 'read') {
          finishedAt = parsedDate;
        } else {
          warnings.add(
            'Дата последнего прочтения не переносится: '
            'текущий статус книги — не «Прочитано».',
          );
        }
      } else if (status == 'read') {
        warnings.add(
          'Дата завершения не указана. '
          'Книга не попадёт в статистику за конкретный год.',
        );
      }

      result.add(
        StoryGraphImportRow(
          recordNumber: i,
          title: title,
          author: author,
          status: status,
          rating: rating,
          comment: _reviewToText(field('Review')),
          finishedAt: finishedAt,
          errors: List.unmodifiable(errors),
          warnings: List.unmodifiable(warnings),
        ),
      );
    }

    if (result.isEmpty) {
      throw const FormatException(
        'В CSV есть заголовок, но нет записей с книгами.',
      );
    }

    return List.unmodifiable(result);
  }

  static String? _parseDate(String value) {
    final match = RegExp(r'^(\d{4})[-/](\d{2})[-/](\d{2})$').firstMatch(value);

    if (match == null) return null;

    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);

    if (year < 1) return null;

    final date = DateTime(year, month, day);

    // DateTime нормализует 31 февраля в март.
    // Для импорта такое исправление недопустимо.
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }

    return '${match[1]}-${match[2]}-${match[3]}';
  }

  static String _reviewToText(String value) {
    if (value.isEmpty) return '';

    final fragment = html_parser.parseFragment(value);
    final buffer = StringBuffer();

    const blockTags = {
      'div',
      'p',
      'li',
      'ul',
      'ol',
      'blockquote',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'pre',
      'tr',
    };

    void walk(dom.Node node) {
      if (node is dom.Text) {
        buffer.write(node.data);
        return;
      }

      if (node is dom.Element) {
        final tag = node.localName;

        if (tag == 'script' || tag == 'style') return;

        if (tag == 'br') {
          buffer.write('\n');
          return;
        }

        final isBlock = blockTags.contains(tag);

        if (isBlock) buffer.write('\n');

        for (final child in node.nodes) {
          walk(child);
        }

        if (isBlock) buffer.write('\n');
        return;
      }

      for (final child in node.nodes) {
        walk(child);
      }
    }

    walk(fragment);

    return buffer
        .toString()
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}
