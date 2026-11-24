// Stat talents in the level slider and comparisons. Run with: flutter test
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

  setUpAll(() {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
      heroStatsJson: read('hero_stats'),
    );
  });

  test('plain stat talents are read; ability talents are not', () {
    expect(talentBonus('+200 Health'), {'health': 200});
    expect(talentBonus('+15 Strength'), {'str': 15});
    expect(talentBonus('+8 All Attributes'), {'all': 8});
    expect(talentBonus('+1.5 Mana Regen'), {'mana_regen': 1.5});
    expect(talentBonus('+10% Magic Resistance'), {'magic_resistance': 10});
    expect(talentBonus('+25 Base Damage'), {'base_damage': 25});
    expect(talentBonus('+30 Damage'), {'damage': 30});
    // Changes an ability, or isn't flat.
    expect(talentBonus('+40 Counter Helix Damage'), isEmpty);
    expect(talentBonus('+10% Movement Speed'), isEmpty);
    expect(talentBonus('-10s Borrowed Time Cooldown'), isEmpty);
    expect(talentBonus('2 Aphotic Shield Charges'), isEmpty);
  });

  test('about one talent in ten changes stats, on most heroes', () {
    final all = [for (final h in data.heroes.values) ...h.talents];
    final stat = all.where((t) => t.bonus.isNotEmpty).length;
    expect(stat, greaterThan(80));
    expect(data.heroes.values.where((h) => h.talents.any((t) => t.bonus.isNotEmpty)).length, greaterThan(60));
  });

  test('a picked talent counts from its level, and its attribute feeds health', () {
    final axe = data.heroes['axe']!;
    final str15 = axe.talents.firstWhere((t) => t.name == '+15 Strength');
    expect(str15.heroLevel, 20);
    final without = axe.numbersAt(20);
    final withIt = axe.numbersAt(20, talents: [str15]);
    expect(withIt['str']! - without['str']!, closeTo(15, 1e-9));
    expect(withIt['health']! - without['health']!, closeTo(300, 1e-9)); // 20 per Strength
    expect(withIt['damage_min']! - without['damage_min']!, closeTo(15, 1e-9)); // Strength hero
    // Not before level 20.
    expect(axe.numbersAt(19, talents: [str15]), axe.numbersAt(19));
  });

  test('base and bonus are split as in the game (white and green)', () {
    // Earthshaker's +25 Base Damage goes into the white number.
    final es = data.heroes['earthshaker']!;
    final baseDmg = es.talents.firstWhere((t) => t.name == '+25 Base Damage');
    final esPlain = es.numbersAt(10), esTalent = es.numbersAt(10, talents: [baseDmg]);
    expect(esTalent['damage_min']! - esPlain['damage_min']!, closeTo(25, 1e-9));
    expect(esTalent['damage_bonus'], 0);
    final attack = es.statsAt(10, talents: [baseDmg]).firstWhere((s) => s.label == 'Attack');
    expect(attack.bonus, isNull);

    // Axe's +15 Strength is green, and so is the damage it adds.
    final axe = data.heroes['axe']!;
    final str15 = axe.talents.firstWhere((t) => t.name == '+15 Strength');
    final v = axe.numbersAt(20, talents: [str15]);
    expect(v['str_bonus'], closeTo(15, 1e-9));
    expect(v['damage_bonus'], closeTo(15, 1e-9));
    final axeAttack = axe.statsAt(20, talents: [str15]).firstWhere((s) => s.label == 'Attack');
    expect(axeAttack.bonus, '+15');
    expect(axeAttack.value, startsWith('${(v['damage_min']! - 15).floor()}–'));

    // An armor talent is green armor.
    final armorTalent = data.heroes.values
        .expand((h) => h.talents.map((t) => (h, t)))
        .firstWhere((p) => p.$2.bonus.containsKey('armor'));
    final (h, t) = armorTalent;
    final armor = h.statsAt(25, talents: [t]).firstWhere((s) => s.label == 'Armor');
    expect(armor.bonus, '+${t.bonus['armor']!.toStringAsFixed(1)}');
    // Nothing picked: no green anywhere.
    expect(h.statsAt(25).every((s) => s.bonus == null), isTrue);
  });

  test('magic resistance talents stack multiplicatively', () {
    final h = data.heroes.values.firstWhere((h) => h.talents.any((t) => t.bonus.containsKey('magic_resistance')));
    final t = h.talents.firstWhere((t) => t.bonus.containsKey('magic_resistance'));
    final base = h.numbersAt(25)['magic_resistance']!;
    final withIt = h.numbersAt(25, talents: [t])['magic_resistance']!;
    final b = t.bonus['magic_resistance']!;
    expect(withIt, closeTo(100 - (100 - base) * (100 - b) / 100, 1e-9));
  });

  test('one pick per tier; picking again clears it', () {
    final picks = TalentPicks();
    final axe = data.heroes['axe']!;
    final [left, right] = axe.talents.where((t) => t.level == 3).toList();
    picks.toggle('axe', left);
    expect(picks.of('axe'), [left]);
    picks.toggle('axe', right);
    expect(picks.of('axe'), [right]);
    picks.toggle('axe', right);
    expect(picks.of('axe'), isEmpty);
  });

  testWidgets('clicking a stat talent changes the stats once the level is reached', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    heroLevel.value = 20;
    talentPicks.clear('axe');
    addTearDown(() {
      heroLevel.value = 1;
      talentPicks.clear('axe');
    });
    await tester.pumpWidget(MaterialApp(home: TomeHome(data: data, index: SearchIndex.fromGameData(data))));
    await tester.enterText(find.byType(TextField), 'axe');
    await tester.pump();

    final axe = data.heroes['axe']!;
    String health(List<Talent> t) => axe.statsAt(20, talents: t).first.value;
    final str15 = axe.talents.firstWhere((t) => t.name == '+15 Strength');
    expect(find.text(health(const [])), findsOneWidget);

    await tester.tap(find.textContaining('+15 Strength'));
    await tester.pump();
    expect(find.text(health([str15])), findsOneWidget);
    expect(find.text('STATS · WITH 1 TALENT'), findsOneWidget);
  });
}
