import 'dart:convert';

import 'package:csv/csv.dart';

class LibraryCsvService {
  LibraryCsvService._();

  static const _bookColumns = <String>[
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

  static const _header = <String>[
    'bookker_csv_version',
    'text_encoding',
    ..._bookColumns,
  ];

  // Защищаем потенциально опасное начало текстовой ячейки:
  // формулы, управляющие символы, пробельный префикс.
  //
  // Исходный апостроф тоже экранируем, чтобы будущий импорт
  // мог отличить его от добавленного нами.
  static final _needsTextEscape = RegExp(
    r"^[\s\u0000-\u001f\u007f\ufeff=+\-@']",
  );

  static List<int> encode(List<Map<String, Object?>> books) {
    final rows = <List<dynamic>>[
      [..._header],
      for (final book in books)
        <dynamic>[
          '1',
          'apostrophe-prefix-v1',
          for (final column in _bookColumns) _exportValue(book[column]),
        ],
    ];

    final csv = const ListToCsvConverter(
      fieldDelimiter: ',',
      eol: '\r\n',
    ).convert(rows);

    // BOM помогает некоторым табличным редакторам
    // правильно распознать кириллицу в UTF-8.
    return utf8.encode('\uFEFF$csv\r\n');
  }

  static Object _exportValue(Object? value) {
    if (value == null) return '';

    // Числа оставляем числами: например, оценку 4.5.
    if (value is num) return value;

    final text = value.toString();

    if (_needsTextEscape.hasMatch(text)) {
      return "'$text";
    }

    return text;
  }
}
