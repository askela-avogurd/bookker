import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bookker/main.dart';

void main() {
  testWidgets('Форма добавления книги показывает обязательное название', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: BookEditScreen()));

    expect(find.text('Добавить книгу'), findsOneWidget);
    expect(find.text('Название *'), findsOneWidget);
    expect(find.text('Сохранить'), findsOneWidget);

    await tester.tap(find.text('Сохранить'));
    await tester.pump();

    expect(find.text('Укажи название книги'), findsOneWidget);
  });
}
