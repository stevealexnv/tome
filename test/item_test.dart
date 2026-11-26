// Item pages. Run with: flutter test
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

  testWidgets('the item page shows the health cost', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DetailView(data: data, ref: const EntryRef(EntryKind.item, 'bloodslinger'), onOpen: (_) {}),
      ),
    ));
    expect(find.text('Health 75'), findsOneWidget);
  });
}
