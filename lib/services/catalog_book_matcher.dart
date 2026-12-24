class CatalogBookMatcher {
  CatalogBookMatcher._();

  static String _normalize(String value) {
    return value
        .toLowerCase()
        .replaceAll('ё', 'е')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  static ({
    List<Map<String, Object?>> exact,
    List<Map<String, Object?>> possible,
  })
  find({
    required String googleBooksId,
    required String title,
    required String author,
    required List<Map<String, Object?>> library,
  }) {
    final exact = <Map<String, Object?>>[];
    final possible = <Map<String, Object?>>[];

    final id = googleBooksId.trim();
    final normalizedTitle = _normalize(title);
    final normalizedAuthor = _normalize(author);

    for (final saved in library) {
      final savedId = (saved['google_books_id'] as String? ?? '').trim();

      if (id.isNotEmpty && savedId == id) {
        exact.add(saved);
        continue;
      }

      // Без автора совпадения одного названия недостаточно.
      if (normalizedTitle.isEmpty || normalizedAuthor.isEmpty) {
        continue;
      }

      final savedTitle = _normalize(saved['title'] as String? ?? '');
      final savedAuthor = _normalize(saved['author'] as String? ?? '');

      if (savedTitle == normalizedTitle && savedAuthor == normalizedAuthor) {
        possible.add(saved);
      }
    }

    return (exact: exact, possible: possible);
  }
}
