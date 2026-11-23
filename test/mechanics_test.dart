// Search by mechanic ("stun", "lion stun", "silence item"). Uses the
// bundled game data. Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/mechanics.dart';
import 'package:tome/data/models.dart';
import 'package:tome/search/search_index.dart';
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
    );
    index = SearchIndex.fromGameData(data);
  });

  Set<String> keys(String q) => {for (final r in index.search(q)) r.entry.ref.key};
  Set<String> of(String ability) => abilityMechanics(data.abilities[ability]!);

  test('query words are split into mechanics and the rest', () {
    final p = parseMechanics('lion stun');
    expect(p.mechanics, {'stun'});
    expect(p.rest, 'lion');
    // The longest phrase wins.
    expect(parseMechanics('strong dispel').mechanics, {'strong_dispel'});
    expect(parseMechanics('stun pierces bkb').mechanics, {'stun', 'pierces'});
    expect(parseMechanics('silencer').mechanics, isEmpty);
  });

  test('abilities are tagged from their wording and data', () {
    expect(of('lion_impale'), containsAll(['stun', 'magical']));
    // Disables the game words differently.
    expect(of('bane_fiends_grip'), contains('stun'));
    expect(of('lion_voodoo'), contains('hex'));
    expect(of('death_prophet_silence'), contains('silence'));
    expect(of('ember_spirit_searing_chains'), contains('root'));
    expect(of('antimage_blink'), contains('teleport'));
    expect(of('doom_bringer_doom'), containsAll(['silence', 'dispels']));
    expect(of('silencer_global_silence'), containsAll(['silence', 'pierces', 'global']));
    // Mentioning stunned units isn't a stun.
    expect(of('morphling_morph_agi'), isNot(contains('pull')));
  });

  test('items are tagged from their effects', () {
    expect(itemMechanics(data.items['orchid']!), contains('silence'));
    expect(itemMechanics(data.items['black_king_bar']!), containsAll(['debuff_immunity', 'dispels']));
    expect(itemMechanics(data.items['silver_edge']!), containsAll(['break', 'invisibility']));
  });

  test('a mechanic lists every ability and item that has it', () {
    final stuns = keys('stun');
    expect(stuns, containsAll(['lion_impale', 'sven_storm_bolt', 'abyssal_blade']));
    expect(stuns, isNot(contains('lion'))); // heroes only when asked
    expect(stuns.length, greaterThan(50)); // not cut off at the usual 50
  });

  test('other words narrow it down', () {
    expect(keys('lion stun'), {'lion_impale'});
    expect(keys('silence item'), containsAll(['orchid', 'bloodthorn']));
    expect(keys('silence item').every((k) => data.items.containsKey(k)), isTrue);
    expect(keys('stun heroes'), contains('lion'));
    expect(keys('stun pierces bkb'), contains('enigma_black_hole'));
    expect(keys('stun pierces bkb'), isNot(contains('lion_impale')));
  });

  test('exact names come first and are always found', () {
    expect(index.search('silence').first.entry.ref.key, 'death_prophet_silence');
    expect(keys('crippling fear'), contains('night_stalker_crippling_fear'));
    expect(index.search('blink dagger').first.entry.ref.key, 'blink');
    expect(index.search('bkb').first.entry.ref.key, 'black_king_bar');
  });

  testWidgets('clicking a mechanic tag searches for it', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: TomeHome(data: data, index: index)));
    await tester.enterText(find.byType(TextField), 'earth spike');
    await tester.pump();

    await tester.tap(find.text('Stun').first);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'stun');
    // Grouped by hero, so Alchemist's comes first.
    expect(find.text('Unstable Concoction'), findsWidgets);
  });
}
