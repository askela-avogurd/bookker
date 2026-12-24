import 'package:material_ui/material_ui.dart';

import '../data/book_database.dart';
import '../services/storygraph_import_service.dart';

class StoryGraphImportScreen extends StatefulWidget {
  const StoryGraphImportScreen({
    super.key,
    required this.rows,
    required this.existingBooks,
  });

  final List<StoryGraphImportRow> rows;
  final List<Map<String, Object?>> existingBooks;

  @override
  State<StoryGraphImportScreen> createState() => _StoryGraphImportScreenState();
}

class _PreviewEntry {
  _PreviewEntry({
    required this.row,
    required this.alreadyExists,
    required this.notes,
    required this.selected,
  });

  final StoryGraphImportRow row;
  final bool alreadyExists;
  final List<String> notes;

  bool selected;

  bool get canSelect => row.isValid && !alreadyExists;
}

class _StoryGraphImportScreenState extends State<StoryGraphImportScreen> {
  late final List<_PreviewEntry> _entries;

  bool _saving = false;

  int get _selectedCount => _entries.where((entry) => entry.selected).length;

  @override
  void initState() {
    super.initState();

    final existingKeys = widget.existingBooks.map((book) {
      return BookDatabase.bookIdentityKey(
        book['title'] as String,
        book['author'] as String,
      );
    }).toSet();

    final seenFileKeys = <String>{};

    final knownTitles = widget.existingBooks
        .map((book) => book['title'] as String)
        .toList();

    _entries = [];

    for (final row in widget.rows) {
      final key = BookDatabase.bookIdentityKey(row.title, row.author);

      final alreadyExists = existingKeys.contains(key);
      final repeatedInFile = seenFileKeys.contains(key);

      final similarTitle =
          row.isValid &&
          !alreadyExists &&
          !repeatedInFile &&
          knownTitles.any((title) => _titlesMayMatch(title, row.title));

      final notes = <String>[
        ...row.warnings,
        if (alreadyExists)
          'Книга с таким названием и автором уже есть '
              'в библиотеке. Запись пропускается.',
        if (repeatedInFile)
          'Такое название и автор уже встречались в CSV. '
              'Проверь, какую запись нужно выбрать.',
        if (similarTitle)
          'Найдено похожее название. Это может быть другое '
              'издание или сборник. Проверь перед выбором.',
      ];

      _entries.add(
        _PreviewEntry(
          row: row,
          alreadyExists: alreadyExists,
          notes: notes,
          selected:
              row.isValid && !alreadyExists && !repeatedInFile && !similarTitle,
        ),
      );

      if (row.isValid) {
        seenFileKeys.add(key);
        knownTitles.add(row.title);
      }
    }
  }

  static bool _titlesMayMatch(String first, String second) {
    String clean(String value) {
      return BookDatabase.normalizeBookText(value)
          .replaceAll(RegExp(r'[\s.,:;!?«»"“”()\[\]{}\/\\–—-]+'), ' ')
          .trim();
    }

    final a = clean(first);
    final b = clean(second);

    if (a.isEmpty || b.isEmpty) return false;

    if (a == b) return true;

    if (a.length >= 8 && b.length >= 8 && (a.contains(b) || b.contains(a))) {
      return true;
    }

    // Это только повод показать предупреждение,
    // а не основание объединять или удалять книги.
    final aWords = a.split(' ');
    final bWords = b.split(' ');

    if (aWords.length < 2 || bWords.length < 2) {
      return false;
    }

    final aPrefix = aWords.take(2).join(' ');
    final bPrefix = bWords.take(2).join(' ');

    return aPrefix.length >= 8 && aPrefix == bPrefix;
  }

  void _clearSelection() {
    setState(() {
      for (final entry in _entries) {
        entry.selected = false;
      }
    });
  }

  Future<void> _save() async {
    if (_saving || _selectedCount == 0) return;

    final values = _entries
        .where((entry) => entry.selected && entry.canSelect)
        .map((entry) => entry.row.toDatabaseValues())
        .toList();

    setState(() => _saving = true);

    try {
      final inserted = await BookDatabase.instance.importNewBooks(values);

      if (!mounted) return;

      Navigator.of(context).pop<int>(inserted);
    } catch (error, stack) {
      debugPrint('Ошибка импорта StoryGraph: $error\n$stack');

      if (!mounted) return;

      setState(() => _saving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Не удалось завершить импорт. '
            'Новые записи этой операции не сохранены. '
            'Подробности — в консоли разработки.',
          ),
        ),
      );
    }
  }

  String _dateLabel(String value) {
    final parts = value.split('-');
    return '${parts[2]}.${parts[1]}.${parts[0]}';
  }

  Widget _entryTile(_PreviewEntry entry) {
    final row = entry.row;

    final details = <Widget>[
      if (row.author.isNotEmpty) Text(row.author),
      Text(
        row.status == null
            ? 'Статус не распознан'
            : readingStatuses[row.status]!,
      ),
      Text(row.rating == null ? 'Без оценки' : 'Оценка: ${row.rating} / 5'),
      Text(
        row.finishedAt == null
            ? 'Дата завершения: не указана'
            : 'Дата завершения: ${_dateLabel(row.finishedAt!)}',
      ),
      if (row.comment.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text('Отзыв:\n${row.comment}'),
      ],
      for (final error in row.errors)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Ошибка: $error',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      for (final note in entry.notes)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Внимание: $note'),
        ),
    ];

    return Card(
      child: CheckboxListTile(
        value: entry.selected,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(
          row.title.isEmpty
              ? 'Запись №${row.recordNumber} без названия'
              : row.title,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: details,
          ),
        ),
        onChanged: _saving || !entry.canSelect
            ? null
            : (value) {
                setState(() {
                  entry.selected = value ?? false;
                });
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedCount = _selectedCount;

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Импорт StoryGraph')),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: _saving,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Предпросмотр. До нажатия «Импортировать» '
                        'библиотека не изменится.\n\n'
                        'Существующие книги не перезаписываются. '
                        'Записи с ошибками недоступны для выбора. '
                        'Похожие названия по умолчанию не выбраны.',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Записей в файле: ${_entries.length}. '
                        'Выбрано: $selectedCount.',
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: selectedCount == 0
                              ? null
                              : _clearSelection,
                          child: const Text('Снять выбор'),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    itemCount: _entries.length,
                    itemBuilder: (_, index) => _entryTile(_entries[index]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _saving || selectedCount == 0 ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download),
                      label: Text(
                        _saving ? 'Импорт…' : 'Импортировать: $selectedCount',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
