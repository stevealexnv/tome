// Comparing two heroes: "axe vs sven" in search, and the comparison page.
// Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/models.dart';
import 'package:tome/search/search_index.dart';
import 'package:tome/ui/detail_view.dart';
import 'package:tome/ui/home_view.dart';

void main() {
  late GameData data;
  late SearchIndex index;

  setUpAll(() {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
      heroStatsJson: read('hero_stats'),
    );
    index = SearchIndex.fromGameData(data);
  });

  test('a comparison remembers its two heroes', () {
    final ref = EntryRef.compare('axe', 'sven');
    expect(ref.kind, EntryKind.compare);
    expect(ref.compared, ('axe', 'sven'));
    expect(ref, EntryRef.compare('axe', 'sven'));
  });

  test('"a vs b" finds the comparison first, then both heroes', () {
    final r = index.search('axe vs sven');
    expect(r.first.entry.ref, EntryRef.compare('axe', 'sven'));
    expect(r.first.entry.name, 'Axe vs Sven');
    expect([for (final x in r.skip(1)) x.entry.ref.key], ['axe', 'sven']);
    // Aliases, prefixes and "v" / "versus" work too.
    expect(index.search('am v pa').first.entry.ref, EntryRef.compare('antimage', 'phantom_assassin'));
    expect(index.search('crystal versus lina').first.entry.ref.kind, EntryKind.compare);
  });

  test('other searches with "v" in them are left alone', () {
    expect(index.search('vengeful spirit').first.entry.ref.key, 'vengefulspirit');
    expect(index.search('axe vs').first.entry.ref.kind, isNot(EntryKind.compare));
    expect(index.search('axe vs axe').any((r) => r.entry.ref.kind == EntryKind.compare), isFalse);
  });

  testWidgets('the comparison page shows both heroes and highlights the better value', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    heroLevel.value = 1;
    await tester.pumpWidget(MaterialApp(home: TomeHome(data: data, index: index)));
    await tester.enterText(find.byType(TextField), 'axe vs crystal maiden');
    await tester.pump();

    expect(find.text('Axe vs Crystal Maiden'), findsOneWidget); // the result row
    expect(find.text('Crystal Maiden'), findsWidgets); // header
    // Axe has more health at level 1: his number is the highlighted one.
    final axe = data.heroes['axe']!.numbersAt(1)['health']!.round();
    final cm = data.heroes['crystal_maiden']!.numbersAt(1)['health']!.round();
    expect(axe, greaterThan(cm));
    final axeText = tester.widget<Text>(find.text('$axe').first);
    final cmText = tester.widget<Text>(find.text('$cm').first);
    expect(axeText.style?.fontWeight, FontWeight.w700);
    expect(cmText.style?.fontWeight, isNot(FontWeight.w700));

    // Moving the level changes both columns.
    heroLevel.value = 30;
    await tester.pump();
    // At 30 a hero has all its talents, Axe's +15 Strength included.
    final axeHero = data.heroes['axe']!;
    final axe30 = axeHero
        .numbersAt(30, talents: axeHero.talents, mods: attributePoints.modsFor('axe', 30))['health']!
        .round(); // with the 7 attribute points a level 30 hero has by default
    expect(find.text('$axe30'), findsOneWidget);
    heroLevel.value = 1;
  });

  testWidgets('Compare on a hero page asks for the other hero', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: TomeHome(data: data, index: index)));
    await tester.enterText(find.byType(TextField), 'axe');
    await tester.pump();

    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), 'sven');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('Swap'), findsOneWidget); // the comparison page
    expect(find.text('Sven'), findsWidgets);
  });
}
