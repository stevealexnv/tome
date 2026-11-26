// Health costs on item and ability pages. Run with: flutter test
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
    );
  });

  test('items that cost health', () {
    final costs = {
      for (final i in data.items.values)
        if (i.healthCost != null) i.key: i.healthCost,
    };
    expect(costs, containsPair('blood_grenade', '75'));
    expect(costs, containsPair('bloodslinger', '75'));
    expect(costs, containsPair('soul_ring', '170'));
    expect(data.items['blink']!.healthCost, isNull);
  });

  test('abilities that cost health', () {
    final a = data.abilities;
    expect(a['huskar_inner_fire']!.healthCost, '75/100/125/150');
    expect(a['huskar_burning_spear']!.healthCost, '2% of max');
    expect(a['huskar_life_break']!.healthCost, '32%/38%/44%'); // the tooltip's, not 0.32
    expect(a['terrorblade_demon_zeal']!.healthCost, '20% of current');
    expect(a['phoenix_sun_ray']!.healthCost, '5%/s');
    expect(a['centaur_double_edge']!.healthCost, 'same as damage dealt');
    final unused = AbilityData.fromJson('x', {
      'dname': 'X',
      'attrib': [
        {'key': 'activation_healthcost_pct', 'header': 'CURRENT HP COST:', 'value': '0%'},
      ],
    });
    expect(unused!.healthCost, isNull); // like Berserker's Blood's unused activation
    // A pill, not also a row.
    expect(a['huskar_inner_fire']!.attribs.map((v) => v.label), isNot(contains('Health Cost')));
  });

  testWidgets('ability cards show the health cost', (tester) async {
    tester.view.physicalSize = const Size(1400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DetailView(data: data, ref: const EntryRef(EntryKind.hero, 'huskar'), onOpen: (_) {}),
      ),
    ));
    expect(find.text('Health 75/100/125/150'), findsOneWidget);
    expect(find.text('Health 2% of max'), findsOneWidget);
  });

  testWidgets('the item page shows the health cost', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DetailView(data: data, ref: const EntryRef(EntryKind.item, 'bloodslinger'), onOpen: (_) {}),
      ),
    ));
    expect(find.text('Health 75'), findsOneWidget);
  });
}
