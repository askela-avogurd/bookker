import 'package:material_ui/material_ui.dart';

import '../services/google_books_service.dart';
import '../widgets/book_cover.dart';

class BookSearchScreen extends StatefulWidget {
  const BookSearchScreen({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  State<BookSearchScreen> createState() => _BookSearchScreenState();
}

class _BookSearchScreenState extends State<BookSearchScreen> {
  late final TextEditingController _queryController;
  final _service = GoogleBooksService();

  List<GoogleBooksBook> _books = [];

  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void initState() {
    super.initState();

    _queryController = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _queryController.dispose();
    _service.close();
    super.dispose();
  }

  Future<void> _search() async {
    if (_loading) return;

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
            'Попробуй другое название, '
            'имя автора или оригинальное название книги.',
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
              ].join('\n'),
            ),
            isThreeLine: true,
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).pop<GoogleBooksBook>(book);
            },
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
                    enabled: !_loading,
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
                      onPressed: _loading ? null : _search,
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
