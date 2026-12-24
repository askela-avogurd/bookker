import 'dart:convert';

import 'package:csv/csv.dart';

import 'storygraph_import_service.dart';

class BookkerImportService {
  static const maxFileBytes = 5 * 1024 * 1024;

  static const _requiredHeaders = [
    'bookker_csv_version',
    'text_encoding',
    'id',
    'title',
    'author',
    'status',
    'rating',
    'comment',
    'finished_at',
    'open_library_key',
    'cover_id',
    'google_books_id',
    'cover_url',
  ];

  static final _needsTextEscape = RegExp(
    r"^[\s\u0000-\u001f\u007f\ufeff=+\-@']",
  );

  static List<StoryGraphImportRow> parse(List<int> bytes) {
    if (bytes.length > maxFileBytes) {
      throw const FormatException(
        'Файл слишком большой. Ограничение импорта — 5 МБ.',
      );
    }

    late String text;

    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw const FormatException(
        'Не удалось прочитать CSV как UTF-8. '
        'Выбери исходный экспорт Bookker.',
      );
    }

    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }

    if (text.trim().isEmpty) {
      throw const FormatException('Выбран пустой файл.');
    }

    // Определяем окончание строки по заголовку.
    // Сам текст не нормализуем: переносы внутри комментариев
    // должны сохраниться без изменений.
    final firstBreak = text.indexOf(RegExp(r'[\r\n]'));

    final eol = firstBreak < 0
        ? '\r\n'
        : text.startsWith('\r\n', firstBreak)
        ? '\r\n'
        : text[firstBreak];

    late final List<List<dynamic>> records;

    try {
      records = CsvToListConverter(
        shouldParseNumbers: false,
        allowInvalid: false,
        eol: eol,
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

    final headers = records.first.map((cell) => cell.toString()).toList();

    if (headers.toSet().length != headers.length) {
      throw const FormatException('В CSV повторяются названия столбцов.');
    }

    final missing = _requiredHeaders
        .where((header) => !headers.contains(header))
        .toList();

    if (missing.isNotEmpty) {
      throw FormatException(
        'Это не поддерживаемый экспорт Bookker. '
        'Не найдены столбцы: ${missing.join(', ')}.',
      );
    }

    final indexes = <String, int>{
      for (var i = 0; i < headers.length; i++) headers[i]: i,
    };

    final result = <StoryGraphImportRow>[];

    for (var i = 1; i < records.length; i++) {
      final record = records[i];

      if (record.every((cell) => cell.toString().isEmpty)) {
        continue;
      }

      if (record.length != headers.length) {
        throw FormatException('Запись №$i содержит неверное количество полей.');
      }

      String raw(String name) {
        return record[indexes[name]!].toString();
      }

      // Версию и способ экранирования нельзя угадывать:
      // иначе можно незаметно исказить текст.
      if (raw('bookker_csv_version') != '1' ||
          raw('text_encoding') != 'apostrophe-prefix-v1') {
        throw FormatException(
          'Запись №$i: неподдерживаемая версия '
          'CSV Bookker или способ экранирования текста.',
        );
      }

      final errors = <String>[];
      final warnings = <String>[];

      String field(String name) {
        final value = raw(name);

        if (!value.startsWith("'")) return value;

        final restored = value.substring(1);

        if (!_needsTextEscape.hasMatch(restored)) {
          errors.add('Некорректное экранирование поля «$name».');
          return value;
        }

        return restored;
      }

      String? optionalText(String name) {
        final value = field(name);
        return value.isEmpty ? null : value;
      }

      final title = field('title');
      final author = field('author');
      final rawStatus = field('status');

      if (title.trim().isEmpty) {
        errors.add('Не указано название.');
      }

      if (author.trim().isEmpty) {
        warnings.add('Автор не указан.');
      }

      final status = const {'want', 'reading', 'read'}.contains(rawStatus)
          ? rawStatus
          : null;

      if (status == null) {
        errors.add('Неизвестный статус: $rawStatus.');
      }

      final rawRating = field('rating');
      double? rating;

      if (rawRating.isNotEmpty) {
        rating = double.tryParse(rawRating);

        if (rating == null || !rating.isFinite || rating < 0 || rating > 5) {
          errors.add('Оценка должна быть числом от 0 до 5.');
          rating = null;
        }
      }

      final rawDate = field('finished_at');
      String? finishedAt;

      if (rawDate.isNotEmpty) {
        if (!_isValidDate(rawDate)) {
          errors.add('Некорректная дата завершения: $rawDate.');
        } else if (status != 'read') {
          errors.add(
            'Дата завершения указана у книги '
            'без статуса «Прочитано».',
          );
        } else {
          finishedAt = rawDate;
        }
      } else if (status == 'read') {
        warnings.add(
          'Дата завершения отсутствует. '
          'Книга не попадёт в статистику за конкретный год.',
        );
      }

      final rawCoverId = field('cover_id');
      int? coverId;

      if (rawCoverId.isNotEmpty) {
        coverId = int.tryParse(rawCoverId);

        if (coverId == null || coverId <= 0) {
          errors.add('Некорректный идентификатор обложки.');
          coverId = null;
        }
      }

      final openLibraryKey = optionalText('open_library_key');
      final googleBooksId = optionalText('google_books_id');
      final coverUrl = optionalText('cover_url');

      if (coverUrl != null) {
        final uri = Uri.tryParse(coverUrl);

        if (uri == null ||
            uri.scheme != 'https' ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty) {
          errors.add('Некорректная HTTPS-ссылка на обложку.');
        }
      }

      final comment = field('comment');

      result.add(
        StoryGraphImportRow(
          recordNumber: i,
          title: title,
          author: author,
          status: status,
          rating: rating,
          comment: comment,
          finishedAt: finishedAt,
          errors: List.unmodifiable(errors),
          warnings: List.unmodifiable(warnings),
          catalogFields: {
            'open_library_key': openLibraryKey,
            'cover_id': coverId,
            'google_books_id': googleBooksId,
            'cover_url': coverUrl,
          },
        ),
      );
    }

    if (result.isEmpty) {
      throw const FormatException('В файле нет записей с книгами.');
    }

    return List.unmodifiable(result);
  }

  static bool _isValidDate(String value) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);

    if (match == null) return false;

    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);

    if (year < 1) return false;

    final date = DateTime(year, month, day);

    return date.year == year && date.month == month && date.day == day;
  }
}
