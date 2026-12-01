// Current abilities missing from a hero's list (summons', souvenirs,
// Aghanim's skills), and removed ones the data still keeps staying out.
// Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/models.dart';
import 'package:tome/search/search_index.dart';
import 'package:tome/ui/detail_view.dart';

/// A patch whose notes change Spirit Bear's Demolish, under Lone Druid.
final _notes = {
  'patch_number': '7.42',
  'patch_timestamp': DateTime.utc(2026, 11, 18).millisecondsSinceEpoch ~/ 1000,
  'heroes': [
    {
      'hero_id': 80, // Lone Druid
      'abilities': [
        {
          'ability_id': 1348, // lone_druid_spirit_bear_demolish
          'ability_notes': [
            {'indent_level': 1, 'note': 'Demolish bonus building damage increased'},
          ],
        },
      ],
    },
  ],
};

void main() {
  late GameData data;
  late GameData noNotes;

  setUpAll(() {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    GameData load(List<Object?> notes) => GameData.fromRaw(
          heroesJson: read('heroes') as Map<String, dynamic>,
          itemsJson: read('items') as Map<String, dynamic>,
          abilitiesJson: read('abilities') as Map<String, dynamic>,
          heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
          aghsJson: read('aghs_desc'),
          abilityIdsJson: read('ability_ids'),
          patchNotesJson: notes,
        );
    data = load([_notes]);
    noNotes = load(const []);
  });

  test("named by the hero's Aghanim's text: added", () {
    final bm = noNotes.heroes['beastmaster']!;
    expect(bm.otherAbilityKeys, contains('beastmaster_thunderhide_drum'));
    expect(noNotes.abilities['beastmaster_thunderhide_drum']!.heroKey, 'beastmaster');
  });

  test('listed in recent patch notes under the hero: added', () {
    expect(noNotes.heroes['lone_druid']!.otherAbilityKeys, isNot(contains('lone_druid_spirit_bear_demolish')));
    expect(data.heroes['lone_druid']!.otherAbilityKeys, contains('lone_druid_spirit_bear_demolish'));
  });

  test('removed abilities the data still keeps stay out', () {
    // Blood Mist was Bloodseeker's old Shard; now his Shard upgrades Bloodrage.
    expect(data.heroes['bloodseeker']!.otherAbilityKeys, isEmpty);
    expect(data.abilities.containsKey('bloodseeker_blood_mist'), isFalse);
    // Most heroes have nothing extra.
    expect(data.heroes.values.where((h) => h.otherAbilityKeys.isNotEmpty).length, lessThan(15));
  });

  test("a name the hero already has isn't added again (Shadowraze 2 and 3)", () {
    final sf = data.heroes['nevermore']!;
    final names = [for (final k in sf.otherAbilityKeys) data.abilities[k]!.name];
    expect(names, isNot(contains('Shadowraze')));
  });

  test("Spirit Bear's notes (Valve's own entry) show on Lone Druid's page", () {
    final changes = data.heroChanges(data.heroes['lone_druid']!);
    expect(changes.single.$2.abilities.single.abilityKey, 'lone_druid_spirit_bear_demolish');
    expect(data.heroChanges(data.heroes['axe']!), isEmpty);
  });

  test("they don't change the hero's own abilities (ultimates, buffs)", () {
    expect(data.heroes['lone_druid']!.abilityKeys, isNot(contains('lone_druid_spirit_bear_demolish')));
  });

  test('search finds them, under their hero', () {
    final r = SearchIndex.fromGameData(data).search('demolish');
    expect(r.map((x) => x.entry.ref.key), contains('lone_druid_spirit_bear_demolish'));
    final e = r.firstWhere((x) => x.entry.ref.key == 'lone_druid_spirit_bear_demolish').entry;
    expect(e.subtitle, 'Ability · Lone Druid');
  });

  testWidgets('the hero page shows them under Other abilities', (tester) async {
    tester.view.physicalSize = const Size(1400, 8000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DetailView(data: data, ref: const EntryRef(EntryKind.hero, 'lone_druid'), onOpen: (_) {})),
    ));
    expect(find.text('OTHER ABILITIES'), findsOneWidget);
    expect(find.text(data.abilities['lone_druid_spirit_bear_demolish']!.name), findsWidgets);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DetailView(data: data, ref: const EntryRef(EntryKind.hero, 'axe'), onOpen: (_) {})),
    ));
    expect(find.text('OTHER ABILITIES'), findsNothing);
  });
}
