import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'data/book_database.dart';
import 'services/google_books_service.dart';
import 'screens/book_search_screen.dart';
import 'widgets/book_cover.dart';

import 'package:share_plus/share_plus.dart';

import 'dart:typed_data';

import 'services/library_csv_service.dart';

import 'package:flutter/foundation.dart' show compute;

import 'screens/storygraph_import_screen.dart';
import 'services/storygraph_import_service.dart';
import 'services/bookker_import_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bookker',
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const LibraryScreen(),
    );
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _db = BookDatabase.instance;
  final _libraryQueryController = TextEditingController();
  bool _librarySearchOpen = false;

  List<Map<String, Object?>> _books = [];
  LibraryStats? _stats;

  String? _filter;
  String? _error;

  bool _loading = true;
  bool _exporting = false;
  bool _importing = false;
  int _tab = 0;

  // Не даём запоздавшему запросу заменить более свежий.
  int _loadVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _libraryQueryController.dispose();
    super.dispose();
  }

  String _normalizeSearch(String value) {
    return value.toLowerCase().replaceAll('ё', 'е').trim();
  }

  List<Map<String, Object?>> get _visibleBooks {
    final query = _normalizeSearch(_libraryQueryController.text);

    if (query.isEmpty) return _books;

    final words = query.split(RegExp(r'\s+'));

    return _books.where((book) {
      final text = _normalizeSearch(
        '${book['title'] ?? ''}\n${book['author'] ?? ''}',
      );

      return words.every((word) => text.contains(word));
    }).toList();
  }

  Future<void> _load() async {
    final version = ++_loadVersion;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final books = await _db.getBooks(status: _filter);
      final stats = await _db.getStats(DateTime.now().year);

      if (!mounted || version != _loadVersion) return;

      setState(() {
        _books = books;
        _stats = stats;
        _loading = false;
      });
    } catch (error, stack) {
      debugPrint('Ошибка загрузки: $error\n$stack');

      if (!mounted || version != _loadVersion) return;

      setState(() {
        _error = 'Не удалось открыть библиотеку.';
        _loading = false;
      });
    }
  }

  Future<void> _openEditor([Map<String, Object?>? book]) async {
    await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => BookEditScreen(book: book)));

    if (!mounted) return;

    await _load();
  }

  void _toggleLibrarySearch() {
    setState(() {
      _librarySearchOpen = !_librarySearchOpen;

      if (!_librarySearchOpen) {
        _libraryQueryController.clear();
      }
    });
  }

  Future<void> _importStoryGraph({bool fromBookker = false}) async {
    if (_loading || _exporting || _importing) return;

    FocusScope.of(context).unfocus();
    setState(() => _importing = true);

    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: fromBookker
            ? 'Выбрать CSV Bookker'
            : 'Выбрать CSV StoryGraph',
        type: FileType.custom,
        allowedExtensions: ['csv'],
        allowMultiple: false,
        withData: true,
      );

      if (!mounted || result == null) return;

      final file = result.files.single;

      final maxFileBytes = fromBookker
          ? BookkerImportService.maxFileBytes
          : StoryGraphImportService.maxFileBytes;

      if (file.size > maxFileBytes) {
        throw const FormatException(
          'Файл слишком большой. Ограничение импорта — 5 МБ.',
        );
      }

      final bytes = file.bytes;

      if (bytes == null) {
        throw const FormatException(
          'Не удалось получить содержимое файла. Попробуй выбрать CSV из папки «Загрузки».',
        );
      }

      // Разбор CSV и HTML выполняется вне основного
      // изолята, чтобы не задерживать интерфейс Android.
      final rows = fromBookker
          ? await compute(BookkerImportService.parse, bytes)
          : await compute(StoryGraphImportService.parse, bytes);

      // Проверяем повторы по всей библиотеке,
      // независимо от текущего фильтра и поиска.
      final existingBooks = await _db.getBooks();

      if (!mounted) return;

      final inserted = await Navigator.of(context).push<int>(
        MaterialPageRoute(
          builder: (_) => StoryGraphImportScreen(
            rows: rows,
            existingBooks: existingBooks,
            title: fromBookker ? 'Импорт Bookker' : 'Импорт StoryGraph',
          ),
        ),
      );

      if (!mounted || inserted == null) return;

      await _load();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            inserted == 0
                ? 'Новые книги не добавлены: выбранные записи уже есть в библиотеке.'
                : 'Добавлено книг: $inserted. Точные повторы не добавлялись.',
          ),
        ),
      );
    } on FormatException catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error, stack) {
      debugPrint('Ошибка открытия импорта StoryGraph: $error\n$stack');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Не удалось открыть импорт CSV. Подробности — в консоли разработки.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  Future<void> _exportLibrary({bool saveToDevice = false}) async {
    if (_exporting || _loading || _importing) return;

    FocusScope.of(context).unfocus();

    // Используется только для системного меню отправки.
    final renderObject = context.findRenderObject();

    final Rect? shareOrigin =
        renderObject is RenderBox &&
            renderObject.hasSize &&
            !renderObject.size.isEmpty
        ? renderObject.localToGlobal(Offset.zero) & renderObject.size
        : null;

    setState(() => _exporting = true);

    try {
      // Всегда выгружаем всю библиотеку из базы:
      // фильтр статуса и поисковый запрос не учитываем.
      final books = await _db.getBooks();

      if (!mounted) return;

      if (books.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Библиотека пуста — экспортировать пока нечего.'),
          ),
        );
        return;
      }

      final bytes = Uint8List.fromList(LibraryCsvService.encode(books));

      final timestamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');

      final fileName = 'bookker_library_$timestamp.csv';

      if (saveToDevice) {
        // На Android пакет сам записывает переданные bytes
        // в документ, выбранный через системный диалог.
        final savedLocation = await FilePicker.platform.saveFile(
          dialogTitle: 'Сохранить библиотеку в CSV',
          fileName: fileName,
          type: FileType.custom,
          allowedExtensions: ['csv'],
          bytes: bytes,
        );

        if (!mounted) return;

        // null означает отмену диалога.
        // В этом случае сообщение об успехе не показываем.
        if (savedLocation == null) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('CSV сохранён в выбранное место.')),
        );
      } else {
        await SharePlus.instance.share(
          ShareParams(
            title: 'Библиотека Bookker',
            files: [
              XFile.fromData(bytes, mimeType: 'text/csv', name: fileName),
            ],
            fileNameOverrides: [fileName],
            sharePositionOrigin: shareOrigin,
          ),
        );

        // Для отправки сообщение «Файл сохранён» не показываем:
        // пользователь мог закрыть меню без выбора приложения.
      }
    } catch (error, stack) {
      debugPrint('Ошибка экспорта CSV: $error\n$stack');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saveToDevice
                ? 'Не удалось сохранить CSV. Подробности — в консоли разработки.'
                : 'Не удалось подготовить или отправить CSV. Подробности — в консоли разработки.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  Future<void> _deleteBook(Map<String, Object?> book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить книгу?'),
        content: Text('«${book['title']}» будет удалена из дневника.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(false);
            },
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(true);
            },
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await _db.deleteBook(book['id'] as int);

      if (!mounted) return;

      await _load();
    } catch (error, stack) {
      debugPrint('Ошибка удаления: $error\n$stack');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось удалить книгу.')),
      );
    }
  }

  Widget _library() {
    final visibleBooks = _visibleBooks;
    final hasQuery = _libraryQueryController.text.trim().isNotEmpty;

    final emptyMessage = hasQuery
        ? 'Ничего не найдено.\nПопробуй другое название или автора${_filter == null ? '.' : ' либо выбери другой статус.'}'
        : _filter != null
        ? 'Книг с этим статусом пока нет.'
        : 'Здесь пока нет книг.\nДобавь первую книгу кнопкой ниже.';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: const Text('Все'),
                selected: _filter == null,
                onSelected: (_) {
                  setState(() => _filter = null);
                  _load();
                },
              ),
              for (final entry in readingStatuses.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: _filter == entry.key,
                  onSelected: (_) {
                    setState(() => _filter = entry.key);
                    _load();
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: visibleBooks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(emptyMessage, textAlign: TextAlign.center),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 100),
                  itemCount: visibleBooks.length,
                  itemBuilder: (context, index) {
                    final book = visibleBooks[index];
                    final author = book['author'] as String;
                    final rating = book['rating'] as num?;
                    final status = book['status'] as String;

                    return Card(
                      child: ListTile(
                        leading: BookCover(
                          coverId: book['cover_id'] as int?,
                          coverUrl: book['cover_url'] as String?,
                        ),
                        title: Text(book['title'] as String),
                        subtitle: Text(
                          [
                            if (author.isNotEmpty) author,
                            readingStatuses[status] ?? status,
                            if (rating != null) 'Оценка: $rating / 5',
                          ].join('\n'),
                        ),
                        isThreeLine: true,
                        onTap: () => _openEditor(book),
                        trailing: IconButton(
                          tooltip: 'Удалить книгу',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _deleteBook(book),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _statistics() {
    final stats = _stats;
    if (stats == null) return const SizedBox.shrink();

    Widget tile(String title, String value, IconData icon) {
      return Card(
        child: ListTile(
          leading: Icon(icon),
          title: Text(title),
          trailing: Text(value, style: Theme.of(context).textTheme.titleLarge),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        tile('Всего прочитано', '${stats.totalRead}', Icons.done_all),
        tile(
          'Прочитано в ${DateTime.now().year} году',
          '${stats.readThisYear}',
          Icons.calendar_today,
        ),
        tile(
          'Средняя оценка',
          stats.averageRating == null
              ? 'Нет оценок'
              : stats.averageRating!.toStringAsFixed(2),
          Icons.star_outline,
        ),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Статистика учитывает книги со статусом '
            '«Прочитано». В показатель за год попадают '
            'только книги с указанной датой завершения. '
            'Средняя оценка считается без неоценённых книг.',
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;

    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('Повторить')),
          ],
        ),
      );
    } else {
      body = _tab == 0 ? _library() : _statistics();
    }

    return Scaffold(
      appBar: AppBar(
        title: _tab == 0 && _librarySearchOpen
            ? TextField(
                controller: _libraryQueryController,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Название или автор',
                  border: InputBorder.none,
                  suffixIcon: _libraryQueryController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Очистить запрос',
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            setState(() {
                              _libraryQueryController.clear();
                            });
                          },
                        ),
                ),
                onChanged: (_) {
                  setState(() {});
                },
                onSubmitted: (_) {
                  FocusScope.of(context).unfocus();
                },
              )
            : Text(_tab == 0 ? 'Моя библиотека' : 'Статистика'),
        actions: [
          if (_tab == 0)
            IconButton(
              tooltip: _librarySearchOpen
                  ? 'Закрыть поиск'
                  : 'Поиск в моей библиотеке',
              onPressed: _importing ? null : _toggleLibrarySearch,
              icon: Icon(_librarySearchOpen ? Icons.close : Icons.search),
            ),
          IconButton(
            tooltip: 'Обновить',
            onPressed: _loading || _importing ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
          if (_tab == 0)
            PopupMenuButton<String>(
              tooltip: _importing
                  ? 'Импорт CSV…'
                  : _exporting
                  ? 'Экспорт CSV…'
                  : 'Действия с библиотекой',
              enabled: !_loading && !_exporting && !_importing,
              icon: _exporting || _importing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'import_bookker') {
                  _importStoryGraph(fromBookker: true);
                } else if (value == 'import_storygraph') {
                  _importStoryGraph();
                } else if (value == 'save_csv') {
                  _exportLibrary(saveToDevice: true);
                } else if (value == 'share_csv') {
                  _exportLibrary();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem<String>(
                  value: 'import_bookker',
                  child: Text('Импорт CSV Bookker'),
                ),
                PopupMenuItem<String>(
                  value: 'import_storygraph',
                  child: Text('Импорт из StoryGraph'),
                ),
                PopupMenuItem<String>(
                  value: 'save_csv',
                  child: Text('Сохранить CSV на устройство'),
                ),
                PopupMenuItem<String>(
                  value: 'share_csv',
                  child: Text('Поделиться CSV'),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: AbsorbPointer(absorbing: _importing, child: body),
      ),
      floatingActionButton: _tab == 0
          ? FloatingActionButton.extended(
              onPressed: _loading || _importing ? null : () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('Добавить книгу'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) {
          setState(() => _tab = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.library_books_outlined),
            label: 'Библиотека',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart),
            label: 'Статистика',
          ),
        ],
      ),
    );
  }
}

class BookEditScreen extends StatefulWidget {
  const BookEditScreen({super.key, this.book});

  final Map<String, Object?>? book;

  @override
  State<BookEditScreen> createState() => _BookEditScreenState();
}

class _BookEditScreenState extends State<BookEditScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _title;
  late final TextEditingController _author;
  late final TextEditingController _rating;
  late final TextEditingController _comment;

  late String _status;
  DateTime? _finishedAt;
  late final String? _openLibraryKey;
  late final int? _coverId;
  String? _googleBooksId;
  String? _coverUrl;

  bool _catalogOpening = false;

  bool _saving = false;

  @override
  void initState() {
    super.initState();

    final book = widget.book;

    _title = TextEditingController(text: book?['title'] as String? ?? '');

    _author = TextEditingController(text: book?['author'] as String? ?? '');

    _rating = TextEditingController(text: book?['rating']?.toString() ?? '');

    _comment = TextEditingController(text: book?['comment'] as String? ?? '');

    _status = book?['status'] as String? ?? 'want';

    final date = book?['finished_at'] as String?;
    _finishedAt = date == null ? null : DateTime.tryParse(date);

    _openLibraryKey = book?['open_library_key'] as String?;
    _coverId = book?['cover_id'] as int?;

    _googleBooksId = book?['google_books_id'] as String?;
    _coverUrl = book?['cover_url'] as String?;
  }

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    _rating.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _searchCatalog() async {
    if (_saving || _catalogOpening || widget.book != null) {
      return;
    }

    FocusScope.of(context).unfocus();

    final initialQuery = [
      _title.text.trim(),
      _author.text.trim(),
    ].where((value) => value.isNotEmpty).join(' ');

    setState(() => _catalogOpening = true);

    try {
      final existingBooks = await BookDatabase.instance.getBooks();

      if (!mounted) return;

      final selected = await Navigator.of(context).push<GoogleBooksBook>(
        MaterialPageRoute(
          builder: (_) => BookSearchScreen(
            initialQuery: initialQuery,
            existingBooks: existingBooks,
            onOpenExisting: (book) async {
              if (!mounted) {
                throw StateError('Форма уже закрыта.');
              }

              await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => BookEditScreen(book: book)),
              );

              // Обновляем отметки после редактирования записи,
              // даже если пользователь вернулся без сохранения.
              return BookDatabase.instance.getBooks();
            },
          ),
        ),
      );

      if (!mounted || selected == null) return;

      setState(() {
        _title.text = selected.title;
        _author.text = selected.author;
        _googleBooksId = selected.id;
        _coverUrl = selected.coverUrl;
      });
    } catch (error, stack) {
      debugPrint('Ошибка открытия каталога: $error\n$stack');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Не удалось открыть каталог или прочитать библиотеку. Попробуй ещё раз.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _catalogOpening = false);
      }
    }
  }

  double? _parseRating(String text) {
    return double.tryParse(text.trim().replaceAll(',', '.'));
  }

  String _dateLabel(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');

    return '$day.$month.${date.year}';
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final first = DateTime(1800);
    var initial = _finishedAt ?? now;

    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(now)) initial = now;

    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: now,
      helpText: 'Дата завершения чтения',
      cancelText: 'Отмена',
      confirmText: 'Выбрать',
      fieldLabelText: 'Дата',
      fieldHintText: 'Введите дату',
      errorFormatText: 'Неверный формат даты',
      errorInvalidText: 'Недопустимая дата',
    );

    if (!mounted || selected == null) return;

    setState(() => _finishedAt = selected);
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _saving = true);

    try {
      await BookDatabase.instance.saveBook(
        id: widget.book?['id'] as int?,
        title: _title.text,
        author: _author.text,
        status: _status,
        rating: _rating.text.trim().isEmpty ? null : _parseRating(_rating.text),
        comment: _comment.text,
        finishedAt: _finishedAt,
        openLibraryKey: _openLibraryKey,
        coverId: _coverId,
        googleBooksId: _googleBooksId,
        coverUrl: _coverUrl,
      );

      if (!mounted) return;

      Navigator.of(context).pop(true);
    } catch (error, stack) {
      debugPrint('Ошибка сохранения: $error\n$stack');

      if (!mounted) return;

      setState(() => _saving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Не удалось сохранить книгу. Подробности — в консоли разработки.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.book == null ? 'Добавить книгу' : 'Редактировать книгу',
          ),
        ),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: _saving,
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_coverId != null || _coverUrl != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Center(
                        child: BookCover(
                          coverId: _coverId,
                          coverUrl: _coverUrl,
                          width: 80,
                          height: 120,
                        ),
                      ),
                    ),
                  TextFormField(
                    controller: _title,
                    decoration: const InputDecoration(
                      labelText: 'Название *',
                      border: OutlineInputBorder(),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Укажи название книги';
                      }

                      return null;
                    },
                  ),
                  if (widget.book == null) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _saving || _catalogOpening
                            ? null
                            : _searchCatalog,
                        icon: const Icon(Icons.search),
                        label: const Text('Найти в каталоге'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _author,
                    decoration: const InputDecoration(
                      labelText: 'Автор',
                      border: OutlineInputBorder(),
                    ),
                    textCapitalization: TextCapitalization.words,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _status,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Статус',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final entry in readingStatuses.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;

                      setState(() {
                        final previous = _status;
                        _status = value;

                        if (value == 'read' &&
                            previous != 'read' &&
                            _finishedAt == null) {
                          _finishedAt = DateTime.now();
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _rating,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Оценка от 0 до 5',
                      hintText: 'Например, 4,5',
                      helperText: 'Можно оставить без оценки',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return null;
                      }

                      final rating = _parseRating(value);

                      if (rating == null ||
                          !rating.isFinite ||
                          rating < 0 ||
                          rating > 5) {
                        return 'Введи число от 0 до 5';
                      }

                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _comment,
                    minLines: 3,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Комментарий',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_status == 'read') ...[
                    const SizedBox(height: 16),
                    Card(
                      child: ListTile(
                        title: const Text('Дата завершения'),
                        subtitle: Text(
                          _finishedAt == null
                              ? 'Не указана'
                              : _dateLabel(_finishedAt!),
                        ),
                        onTap: _chooseDate,
                        trailing: _finishedAt == null
                            ? const Icon(Icons.calendar_today)
                            : IconButton(
                                tooltip: 'Убрать дату',
                                onPressed: () {
                                  setState(() {
                                    _finishedAt = null;
                                  });
                                },
                                icon: const Icon(Icons.clear),
                              ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'Если не помнишь дату, оставь её пустой. Книга не попадёт в статистику за конкретный год.',
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Сохранение…' : 'Сохранить'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
