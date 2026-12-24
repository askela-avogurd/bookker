import 'package:material_ui/material_ui.dart';

import '../services/catalog_book_matcher.dart';
import '../services/google_books_service.dart';
import '../widgets/book_cover.dart';

class BookSearchScreen extends StatefulWidget {
  const BookSearchScreen({
    super.key,
    this.initialQuery = '',
    required this.existingBooks,
    required this.onOpenExisting,
  });

  final String initialQuery;
  final List<Map<String, Object?>> existingBooks;

  final Future<List<Map<String, Object?>>> Function(Map<String, Object?> book)
  onOpenExisting;

  @override
  State<BookSearchScreen> createState() => _BookSearchScreenState();
}

class _BookSearchScreenState extends State<BookSearchScreen> {
  late final TextEditingController _queryController;
  final _service = GoogleBooksService();

  List<GoogleBooksBook> _books = [];
  late List<Map<String, Object?>> _existingBooks;
  bool _openingExisting = false;

  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void initState() {
    super.initState();

    _queryController = TextEditingController(text: widget.initialQuery);
    _existingBooks = List.of(widget.existingBooks);
  }

  @override
  void dispose() {
    _queryController.dispose();
    _service.close();
    super.dispose();
  }

  Future<void> _search() async {
    if (_loading || _openingExisting) return;

    final query = _queryController.text.trim();

    if (query.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введи хотя бы два символа.')),
      );
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _loading = true;
      _searched = true;
      _error = null;
      _books = [];
    });

    try {
      final books = await _service.search(query);

      if (!mounted) return;

      setState(() {
        _books = books;
      });
    } on GoogleBooksException catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error.message;
      });
    } catch (error, stack) {
      debugPrint('Ошибка поиска: $error\n$stack');

      if (!mounted) return;

      setState(() {
        _error =
            'Не удалось выполнить поиск. '
            'Попробуй ещё раз.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _selectBook(GoogleBooksBook book) async {
    if (_openingExisting || _loading) return;

    final matches = CatalogBookMatcher.find(
      googleBooksId: book.id,
      title: book.title,
      author: book.author,
      library: _existingBooks,
    );

    if (matches.exact.isEmpty && matches.possible.isEmpty) {
      Navigator.of(context).pop<GoogleBooksBook>(book);
      return;
    }

    final hasExact = matches.exact.isNotEmpty;

    final decision = await showDialog<Object>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(hasExact ? 'Уже в библиотеке' : 'Возможно, уже есть'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                hasExact
                    ? 'Этот результат уже связан с сохранённой книгой. Можно открыть её запись.'
                    : 'В библиотеке совпадают название и автор. Можно открыть запись или выбрать результат как отдельную книгу.',
              ),
              const SizedBox(height: 12),
              for (final saved in [...matches.exact, ...matches.possible])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(saved['title'] as String),
                  subtitle: Text(saved['author'] as String? ?? ''),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () {
                    Navigator.of(dialogContext)
                        .pop<Map<String, Object?>>(saved);
                  },
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Отмена'),
          ),
          if (!hasExact)
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Выбрать всё равно'),
            ),
        ],
      ),
    );

    if (!mounted) return;

    if (decision is Map<String, Object?>) {
      await _openExisting(decision);
    } else if (decision == true) {
      Navigator.of(context).pop<GoogleBooksBook>(book);
    }
  }

  Future<void> _openExisting(Map<String, Object?> book) async {
    if (_openingExisting) return;

    setState(() => _openingExisting = true);

    try {
      final updatedBooks = await widget.onOpenExisting(book);

      if (!mounted) return;

      setState(() {
        _existingBooks = List.of(updatedBooks);
      });
    } catch (error, stack) {
      debugPrint('Ошибка открытия сохранённой книги: $error\n$stack');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Не удалось открыть запись или обновить список библиотеки. Вернись в форму и открой каталог заново.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _openingExisting = false);
      }
    }
  }

  Widget _results() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: _search, child: const Text('Повторить')),
            ],
          ),
        ),
      );
    }

    if (!_searched) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Введи название книги или имя автора.\n'
            'Для поиска нужен интернет.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (_books.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Ничего не найдено.\n'
            'Попробуй другое название, имя автора или оригинальное название книги.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      itemCount: _books.length,
      itemBuilder: (context, index) {
        final book = _books[index];
        final matches = CatalogBookMatcher.find(
          googleBooksId: book.id,
          title: book.title,
          author: book.author,
          library: _existingBooks,
        );

        final hasExact = matches.exact.isNotEmpty;
        final hasPossible = matches.possible.isNotEmpty;

        return Card(
          child: ListTile(
            contentPadding: const EdgeInsets.all(12),
            leading: BookCover(coverUrl: book.coverUrl),
            title: Text(book.title),
            subtitle: Text(
              [
                book.author.isEmpty ? 'Автор не указан' : book.author,
                if (book.publishedDate != null)
                  'Дата публикации: ${book.publishedDate}',
                if (hasExact)
                  '✓ Уже в библиотеке'
                else if (hasPossible)
                  'Возможно, уже есть',
              ].join('\n'),
            ),
            isThreeLine: true,
            trailing: Icon(
              hasExact
                  ? Icons.library_books_outlined
                  : hasPossible
                  ? Icons.info_outline
                  : Icons.chevron_right,
            ),
            onTap: _openingExisting ? null : () => _selectBook(book),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Поиск в Google Books')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: _queryController,
                    enabled: !_loading && !_openingExisting,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      labelText: 'Название или автор',
                      hintText: 'Например, Три мушкетера',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _loading || _openingExisting ? null : _search,
                      icon: const Icon(Icons.search),
                      label: Text(_loading ? 'Поиск…' : 'Найти'),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _results()),
          ],
        ),
      ),
    );
  }
}
