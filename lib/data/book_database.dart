import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'dart:convert';

const readingStatuses = <String, String>{
  'want': 'Хочу прочитать',
  'reading': 'Читаю сейчас',
  'read': 'Прочитано',
};

class LibraryStats {
  const LibraryStats({
    required this.totalRead,
    required this.readThisYear,
    required this.averageRating,
  });

  final int totalRead;
  final int readThisYear;
  final double? averageRating;
}

class BookDatabase {
  BookDatabase._();

  static final instance = BookDatabase._();

  Future<Database>? _opening;

  Future<Database> get database {
    return _opening ??= _open();
  }

  Future<Database> _open() async {
    try {
      final directory = await getDatabasesPath();

      return await openDatabase(
        p.join(directory, 'bookker.db'),
        version: 3,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE books (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              title TEXT NOT NULL
                CHECK(length(trim(title)) > 0),
              author TEXT NOT NULL DEFAULT '',
              status TEXT NOT NULL DEFAULT 'want'
                CHECK(status IN ('want', 'reading', 'read')),
              rating REAL
                CHECK(rating IS NULL OR
                  (rating >= 0 AND rating <= 5)),
              comment TEXT NOT NULL DEFAULT '',
              finished_at TEXT,
              open_library_key TEXT,
              cover_id INTEGER,
              google_books_id TEXT,
              cover_url TEXT
            )
          ''');

          await db.execute('''
            CREATE INDEX books_status_finished
            ON books(status, finished_at)
          ''');
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE books '
              'ADD COLUMN open_library_key TEXT',
            );

            await db.execute(
              'ALTER TABLE books '
              'ADD COLUMN cover_id INTEGER',
            );
          }
          if (oldVersion < 3) {
            await db.execute(
              'ALTER TABLE books '
              'ADD COLUMN google_books_id TEXT',
            );

            await db.execute(
              'ALTER TABLE books '
              'ADD COLUMN cover_url TEXT',
            );
          }
        },
      );
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<List<Map<String, Object?>>> getBooks({String? status}) async {
    final db = await database;

    return db.query(
      'books',
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status],
      orderBy: 'id DESC',
    );
  }

  Future<void> saveBook({
    int? id,
    required String title,
    required String author,
    required String status,
    required double? rating,
    required String comment,
    required DateTime? finishedAt,
    String? openLibraryKey,
    int? coverId,
    String? googleBooksId,
    String? coverUrl,
  }) async {
    final cleanTitle = title.trim();

    if (cleanTitle.isEmpty) {
      throw ArgumentError('Укажи название книги.');
    }

    if (!readingStatuses.containsKey(status)) {
      throw ArgumentError('Неизвестный статус книги.');
    }

    if (rating != null && (!rating.isFinite || rating < 0 || rating > 5)) {
      throw ArgumentError('Оценка должна быть от 0 до 5.');
    }

    final db = await database;

    final values = <String, Object?>{
      'title': cleanTitle,
      'author': author.trim(),
      'status': status,
      'rating': rating,
      'comment': comment.trim(),
      'finished_at': status == 'read' && finishedAt != null
          ? _dateString(finishedAt)
          : null,
      'open_library_key': openLibraryKey,
      'cover_id': coverId,
      'google_books_id': googleBooksId,
      'cover_url': coverUrl,
    };

    if (id == null) {
      await db.insert('books', values);
    } else {
      final changed = await db.update(
        'books',
        values,
        where: 'id = ?',
        whereArgs: [id],
      );

      if (changed != 1) {
        throw StateError('Книга не найдена. Обнови библиотеку.');
      }
    }
  }

  static String normalizeBookText(String value) {
    return value
        .toLowerCase()
        .replaceAll('ё', 'е')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  static String bookIdentityKey(String title, String author) {
    return jsonEncode([normalizeBookText(title), normalizeBookText(author)]);
  }

  Future<int> importNewBooks(List<Map<String, Object?>> books) async {
    if (books.isEmpty) return 0;

    // Проверяем данные и копируем только разрешённые поля.
    // Передать id или заменить существующую запись нельзя.
    final prepared = <Map<String, Object?>>[];

    for (final book in books) {
      final title = (book['title'] as String).trim();
      final author = (book['author'] as String).trim();
      final status = book['status'] as String;
      final rating = (book['rating'] as num?)?.toDouble();
      final comment = book['comment'] as String;
      final finishedAt = book['finished_at'] as String?;

      if (title.isEmpty) {
        throw ArgumentError('У книги не указано название.');
      }

      if (!readingStatuses.containsKey(status)) {
        throw ArgumentError('Неизвестный статус книги.');
      }

      if (rating != null && (!rating.isFinite || rating < 0 || rating > 5)) {
        throw ArgumentError('Недопустимая оценка.');
      }

      if (finishedAt != null) {
        final date = DateTime.tryParse(finishedAt);

        if (status != 'read' ||
            date == null ||
            date.year < 1 ||
            _dateString(date) != finishedAt) {
          throw ArgumentError('Недопустимая дата завершения.');
        }
      }

      prepared.add({
        'title': title,
        'author': author,
        'status': status,
        'rating': rating,
        'comment': comment,
        'finished_at': finishedAt,
        'open_library_key': book['open_library_key'] as String?,
        'cover_id': book['cover_id'] as int?,
        'google_books_id': book['google_books_id'] as String?,
        'cover_url': book['cover_url'] as String?,
      });
    }

    final db = await database;

    // Вся операция — одна транзакция.
    // При ошибке вставки новые записи откатываются целиком.
    return db.transaction<int>((txn) async {
      final existing = await txn.query('books', columns: ['title', 'author']);

      final knownKeys = existing.map((book) {
        return bookIdentityKey(
          book['title'] as String,
          book['author'] as String,
        );
      }).toSet();

      var inserted = 0;

      for (final book in prepared) {
        final key = bookIdentityKey(
          book['title'] as String,
          book['author'] as String,
        );

        // Повторная проверка непосредственно перед записью:
        // защищает и от повторов внутри выбранного CSV.
        if (knownKeys.contains(key)) continue;

        await txn.insert('books', book);

        knownKeys.add(key);
        inserted++;
      }

      return inserted;
    });
  }

  Future<void> deleteBook(int id) async {
    final db = await database;

    await db.delete('books', where: 'id = ?', whereArgs: [id]);
  }

  Future<LibraryStats> getStats(int year) async {
    final db = await database;

    // Полуоткрытый интервал: от начала выбранного года
    // включительно до начала следующего года.
    final start = '$year-01-01';
    final end = '${year + 1}-01-01';

    final rows = await db.rawQuery(
      '''
      SELECT
        COUNT(*) AS total_read,
        COALESCE(SUM(
          CASE
            WHEN finished_at >= ? AND finished_at < ?
            THEN 1 ELSE 0
          END
        ), 0) AS read_this_year,
        AVG(rating) AS average_rating
      FROM books
      WHERE status = ?
    ''',
      [start, end, 'read'],
    );

    final row = rows.single;

    return LibraryStats(
      totalRead: (row['total_read'] as num).toInt(),
      readThisYear: (row['read_this_year'] as num).toInt(),
      averageRating: (row['average_rating'] as num?)?.toDouble(),
    );
  }

  static String _dateString(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');

    return '$year-$month-$day';
  }
}
