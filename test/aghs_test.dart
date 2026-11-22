// Aghanim's Scepter and Shard: parsing and display. Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/models.dart';
import 'package:tome/ui/detail_view.dart';

void main() {
  late GameData data;

  setUpAll(() {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
      aghsJson: read('aghs_desc'),
    );
  });

  test('heroes have their Scepter and Shard, nearly all tied to an ability', () {
    final all = [for (final h in data.heroes.values) ...h.aghs];
    for (final h in data.heroes.values) {
      // Scepter first, then Shard. A hero can lack one (in 7.42 Oracle has
      // no Scepter upgrade), but every hero has at least one.
      final kinds = h.aghs.map((u) => u.kind).toList();
      expect(kinds, isNotEmpty, reason: h.name);
      expect(kinds, orderedEquals(AghsKind.values.where(kinds.contains)), reason: h.name);
    }
    expect(all.length, greaterThan(data.heroes.length * 2 - 5));
    final matched = all.where((u) => u.abilityKey != null).length;
    // A few new abilities aren't in the data (e.g. Broodmother's Spinner's
    // Snare); they show on the hero page instead. Catch a matching regression.
    expect(matched, greaterThan(all.length * 0.95));
  });

  test("an upgrade is attached to the ability it names", () {
    final axe = data.heroes['axe']!;
    final scepter = axe.aghs.firstWhere((u) => u.kind == AghsKind.scepter);
    expect(scepter.skillName, 'Counter Helix');
    final helix = data.abilities[scepter.abilityKey]!;
    expect(helix.name, 'Counter Helix');
    expect(helix.aghs, contains(scepter));
  });

  test('a hero without the file still loads, just without upgrades', () {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    final bare = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
    );
    expect(bare.heroes['axe']!.aghs, isEmpty);
  });

  Future<void> showHero(WidgetTester tester, String key) async {
    tester.view.physicalSize = const Size(1400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DetailView(data: data, ref: EntryRef(EntryKind.hero, key), onOpen: (_) {})),
    ));
  }

  testWidgets('hero page shows Scepter and Shard in the ability cards', (tester) async {
    await showHero(tester, 'axe');
    final axe = data.heroes['axe']!;
    expect(find.text("Aghanim's Scepter · Upgrade"), findsOneWidget);
    expect(find.text("Aghanim's Shard · Upgrade"), findsOneWidget);
    for (final u in axe.aghs) {
      expect(find.text(u.description), findsOneWidget);
    }
    // All tied to cards, so no separate section.
    expect(find.text("AGHANIM'S SCEPTER AND SHARD"), findsNothing);
  });

  testWidgets('an upgrade without a card gets its own section', (tester) async {
    await showHero(tester, 'broodmother');
    expect(find.text("AGHANIM'S SCEPTER AND SHARD"), findsOneWidget);
    expect(find.textContaining("Aghanim's Scepter · New ability: Spinner's Snare"), findsOneWidget);
  });
}
