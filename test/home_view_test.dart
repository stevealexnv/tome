// Keyboard behavior of the home view. Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/models.dart';
import 'package:tome/search/search_index.dart';
import 'package:tome/ui/home_view.dart';

void main() {
  // Desktop behavior: a mouse click outside a text field normally unfocuses it.
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  late GameData data;
  late SearchIndex index;

  setUpAll(() {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
    );
    index = SearchIndex.fromGameData(data);
  });

  Future<int Function()> pumpHome(WidgetTester tester) async {
    // Wide layout: search left, details right. Wider than the real popup
    // because the test font's glyphs are all full-width boxes, which would
    // overflow the stat rows at the real size.
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var escapes = 0;
    await tester.pumpWidget(MaterialApp(
      home: TomeHome(data: data, index: index, onEscape: () => escapes++),
    ));
    await tester.pump();
    return () => escapes;
  }

  Future<void> clickDetailPane(WidgetTester tester) async {
    // A spot in the right-hand pane, well clear of any link.
    await tester.tapAt(const Offset(1300, 880), kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  testWidgets('Esc hides the popup after clicking the detail pane', (tester) async {
    final escapes = await pumpHome(tester);
    await clickDetailPane(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(escapes(), 1);
  }, variant: windows);

  testWidgets('typing after clicking the detail pane still searches', (tester) async {
    await pumpHome(tester);
    await clickDetailPane(tester);
    await tester.enterText(find.byType(TextField), 'bkb');
    await tester.pump();
    expect(find.text('Black King Bar'), findsWidgets);
  }, variant: windows);

  testWidgets('Esc clears the search before it hides the popup', (tester) async {
    final escapes = await pumpHome(tester);
    await tester.enterText(find.byType(TextField), 'axe');
    await tester.pump();
    await clickDetailPane(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(escapes(), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(escapes(), 1);
  }, variant: windows);
}
