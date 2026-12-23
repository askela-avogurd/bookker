class OpenLibraryBook {
  const OpenLibraryBook({
    required this.key,
    required this.title,
    required this.author,
    this.firstPublishYear,
    this.coverId,
  });

  final String key;
  final String title;
  final String author;
  final int? firstPublishYear;
  final int? coverId;

  static OpenLibraryBook? tryParse(Map<String, dynamic> json) {
    final rawTitle = json['title'];
    final rawKey = json['key'];

    if (rawTitle is! String || rawKey is! String) {
      return null;
    }

    final title = rawTitle.trim();
    final key = rawKey.trim();

    if (title.isEmpty || !RegExp(r'^/works/OL[0-9]+W$').hasMatch(key)) {
      return null;
    }

    final rawAuthors = json['author_name'];
    final authors = rawAuthors is List
        ? rawAuthors
              .whereType<String>()
              .map((author) => author.trim())
              .where((author) => author.isNotEmpty)
              .toSet()
              .join(', ')
        : '';

    final rawYear = json['first_publish_year'];
    final rawCover = json['cover_i'];

    return OpenLibraryBook(
      key: key,
      title: title,
      author: authors,
      firstPublishYear: rawYear is int ? rawYear : null,
      coverId: rawCover is int && rawCover > 0 ? rawCover : null,
    );
  }
}
