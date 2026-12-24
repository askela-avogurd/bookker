import 'package:bookker/services/catalog_book_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Одинаковый Google ID важнее различий в названии', () {
    final matches = CatalogBookMatcher.find(
      googleBooksId: 'volume-1',
      title: 'Новое название',
      author: 'Другой автор',
      library: [
        {
          'id': 1,
          'google_books_id': 'volume-1',
          'title': 'Старое название',
          'author': 'Автор',
        },
      ],
    );

    expect(matches.exact, hasLength(1));
    expect(matches.possible, isEmpty);
  });

  test('Название и автор дают только возможное совпадение', () {
    final matches = CatalogBookMatcher.find(
      googleBooksId: 'another-volume',
      title: '  Ёжик   в тумане ',
      author: 'СЕРГЕЙ КОЗЛОВ',
      library: [
        {
          'id': 2,
          'google_books_id': 'old-volume',
          'title': 'ежик в тумане',
          'author': 'Сергей Козлов',
        },
      ],
    );

    expect(matches.exact, isEmpty);
    expect(matches.possible, hasLength(1));
  });

  test('Пустой ID и отсутствие автора не дают совпадение', () {
    final matches = CatalogBookMatcher.find(
      googleBooksId: '',
      title: 'Книга',
      author: '',
      library: [
        {'id': 3, 'google_books_id': '', 'title': 'Книга', 'author': ''},
      ],
    );

    expect(matches.exact, isEmpty);
    expect(matches.possible, isEmpty);
  });
}
