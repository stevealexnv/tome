// Patch notes from Valve's datafeed, matched to heroes, items and
// abilities by id, and the "Recent changes" section. Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/models.dart';
import 'package:tome/ui/detail_view.dart';

/// In the shape of dota2.com/datafeed/patchnotes?version=...
Map<String, Object?> patch(String name, int day, {List<Object?> heroes = const [], List<Object?> items = const []}) => {
      'patch_number': name,
      'patch_name': name,
      'patch_timestamp': DateTime.utc(2026, 11, day).millisecondsSinceEpoch ~/ 1000,
      'general_notes': [
        {
          'title': 'Global Mechanics',
          'generic': [
            {'indent_level': 1, 'note': 'Something global'},
          ],
        },
      ],
      'items': items,
      'neutral_items': const [],
      'heroes': heroes,
    };

final axe742 = {
  'hero_id': 2,
  'hero_notes': [
    {'indent_level': 1, 'note': 'Agility gain decreased from 1.7 to 1.5', 'icon': 'agility'},
  ],
  'talent_notes': [
    {
      'indent_level': 1,
      'note': "Level 25 Talent Berserker's Call AoE decreased from +85 to +70",
      'info': 'As a part of the comprehensive Spell Power Reduction',
    },
  ],
  'abilities': [
    {
      'ability_id': 5009,
      'ability_notes': [
        {'indent_level': 1, 'note': 'Attacks that miss Axe now count towards the Counter Helix counter'},
        {'indent_level': 1, 'note': "Aghanim's Scepter Debuff Duration increased from 6s to 7s", 'aghanims': 'scepter'},
      ],
    },
  ],
};

final p742 = patch('7.42', 18, heroes: [axe742], items: [
  {
    'ability_id': -1,
    'title': 'Global Changes',
    'is_general_note': true,
    'ability_notes': [
      {'indent_level': 1, 'note': 'Number of item tiers decreased from 5 to 4'},
    ],
  },
  {
    'ability_id': 1942, // Bloodslinger
    'ability_notes': [
      {'indent_level': 1, 'note': "<font color='#e03e2e'>Sling Grenade</font> Health Cost increased from 75 to 100"},
      {'indent_level': 2, 'note': '<br>'},
    ],
  },
]);

final p742a = patch('7.42a', 25, heroes: [
  {
    'hero_id': 2,
    'abilities': [
      {
        'ability_id': 5009,
        'ability_notes': [
          {'indent_level': 1, 'note': 'Counter Helix damage increased from 100 to 110'},
        ],
      },
    ],
  },
]);

void main() {
  late GameData data;

  setUpAll(() {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
      abilityIdsJson: read('ability_ids'),
      patchNotesJson: [p742, p742a],
    );
  });

  test("Valve's HTML is removed, and empty lines dropped", () {
    expect(cleanNote("<font color='#e03e2e'>Attack Damage penalty</font> increased from <b>30/60</b>"),
        'Attack Damage penalty increased from 30/60');
    expect(cleanNote('<br>'), '');
    expect(cleanNote('Damage &amp; Duration'), 'Damage & Duration');
  });

  test('patches newest first; general notes are not any page', () {
    expect([for (final p in data.patchNotes) p.patch], ['7.42a', '7.42']);
    expect(data.patchNotes.last.items.containsKey(-1), isFalse);
  });

  test('a hero: its notes, talents and abilities by key', () {
    final changes = data.heroChanges(data.heroes['axe']!);
    expect([for (final (p, _) in changes) p.patch], ['7.42a', '7.42']);
    final c = changes.last.$2;
    expect(c.hero.single.text, startsWith('Agility gain'));
    expect(c.talents.single.info, contains('Spell Power'));
    expect(c.abilities.single.abilityKey, 'axe_counter_helix');
    expect(c.abilities.single.notes.last.aghanims, 'scepter');
    expect(data.heroChanges(data.heroes['sven']!), isEmpty);
  });

  test('an ability by its id, and an item by its id', () {
    final helix = data.abilityChanges(data.abilities['axe_counter_helix']!);
    expect([for (final (p, n) in helix) '${p.patch}: ${n.length}'], ['7.42a: 1', '7.42: 2']);
    final sling = data.itemChanges(data.items['bloodslinger']!).single.$2;
    expect(sling.single.text, 'Sling Grenade Health Cost increased from 75 to 100'); // and the <br> line dropped
  });

  Future<void> show(WidgetTester tester, EntryRef ref, GameData d) async {
    tester.view.physicalSize = const Size(1400, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DetailView(data: d, ref: ref, onOpen: (_) {}))));
  }

  testWidgets("a hero page's recent changes", (tester) async {
    await show(tester, const EntryRef(EntryKind.hero, 'axe'), data);
    expect(find.text('RECENT CHANGES'), findsOneWidget);
    expect(find.text('7.42a'), findsOneWidget);
    expect(find.text('Talents'), findsWidgets);
    expect(find.text('Counter Helix'), findsWidgets);
    expect(find.textContaining('Counter Helix damage increased'), findsOneWidget);
    expect(find.textContaining("Aghanim's Scepter: "), findsOneWidget);
  });

  testWidgets('item and ability pages', (tester) async {
    await show(tester, const EntryRef(EntryKind.item, 'bloodslinger'), data);
    expect(find.text('Sling Grenade Health Cost increased from 75 to 100'), findsOneWidget);
    await show(tester, const EntryRef(EntryKind.item, 'blink'), data);
    expect(find.text('No changes in 7.42a, 7.42.'), findsOneWidget);
  });

  testWidgets('no notes downloaded yet: no section', (tester) async {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    final bare = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
    );
    await show(tester, const EntryRef(EntryKind.hero, 'axe'), bare);
    expect(find.text('RECENT CHANGES'), findsNothing);
  });
}
