// Stat talents in the level slider and comparisons. Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/ability_buffs.dart';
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

  test('from 27 the other talents can be learned too; at 30 a hero has all', () {
    final picks = TalentPicks();
    final axe = data.heroes['axe']!;
    List<Talent> tier(int t) => axe.talents.where((x) => x.level == t).toList();

    // Below 27: picking the other one replaces.
    picks.toggle('axe', tier(1)[0], level: 20);
    picks.toggle('axe', tier(1)[1], level: 20);
    expect(picks.of('axe'), [tier(1)[1]]);

    // From 27: both of a tier can be picked.
    for (final t in [tier(1)[0], tier(2)[0], tier(2)[1], tier(3)[0], tier(3)[1], tier(4)[0], tier(4)[1]]) {
      picks.toggle('axe', t, level: 27);
    }
    expect(picks.of('axe'), hasLength(8));
    // But the second ones count only with the skill points at 27, 28, 29, 30,
    // lowest tier first.
    expect(picks.counted(axe, 26), hasLength(4));
    final at27 = picks.counted(axe, 27);
    expect(at27, hasLength(5));
    expect(at27, containsAll(tier(1))); // tier 1's second pick got the point
    expect(picks.counted(axe, 28), hasLength(6));
    expect(picks.counted(axe, 29), hasLength(7));
    // At 30, all eight, picked or not.
    picks.clear('axe');
    expect(picks.counted(axe, 30), unorderedEquals(axe.talents));
    expect(picks.counted(axe, 29), isEmpty);
  });

  test('attribute bonus: +2 all attributes per point, up to 7, from level 2', () {
    expect(AttributePoints.maxAt(1), 0);
    expect(AttributePoints.maxAt(5), 4);
    expect(AttributePoints.maxAt(30), 7);
    // By default the points left after maxing abilities (15 points).
    expect([for (final l in [1, 15, 16, 18, 22, 30]) AttributePoints.defaultAt(l)], [0, 0, 1, 3, 7, 7]);

    final points = AttributePoints();
    points.set('axe', 6);
    expect(points.pointsFor('axe', 5), 4); // never more than the level allows
    expect(points.pointsFor('axe', 30), 6);
    points.reset('axe');
    expect(points.pointsFor('axe', 30), 7);

    final axe = data.heroes['axe']!;
    final plain = axe.numbersAt(30), withPoints = axe.numbersAt(30, mods: points.modsFor('axe', 30));
    for (final attr in ['str', 'agi', 'int']) {
      expect(withPoints['${attr}_bonus']! - plain['${attr}_bonus']!, 14, reason: attr);
    }
    expect(withPoints['health']! - plain['health']!, closeTo(14 * 20, 1e-9)); // 20 per Strength
    expect(withPoints['damage_bonus']! - plain['damage_bonus']!, closeTo(14, 1e-9)); // Strength hero
  });

  test('talents about an ability are matched to its values', () {
    final axe = data.heroes['axe']!;
    final helix = data.abilities['axe_counter_helix']!;
    final call = data.abilities['axe_berserkers_call']!;
    final changes = [
      ...talentChanges(helix, axe.talents),
      ...talentChanges(call, axe.talents),
    ];
    String? target(String talent) => changes.firstWhere((c) => c.talent.name == talent).target;
    expect(target('+40 Counter Helix Damage'), 'damage');
    expect(target('+70 Berserker\'s Call AoE'), 'radius');
    expect(target('+10 Berserker\'s Call Armor'), 'bonus armor');
    final am = data.heroes['antimage']!;
    final blink = talentChanges(data.abilities['antimage_blink']!, am.talents);
    expect({for (final c in blink) c.target}, containsAll(['cooldown', 'cast range']));
  });

  testWidgets('ability cards show learned talents in green', (tester) async {
    tester.view.physicalSize = const Size(1400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    heroLevel.value = 30; // all talents learned
    addTearDown(() => heroLevel.value = 1);
    await tester.pumpWidget(MaterialApp(home: TomeHome(data: data, index: SearchIndex.fromGameData(data))));
    await tester.enterText(find.byType(TextField), 'axe');
    await tester.pump();

    // Counter Helix: "+40" after its damage; Berserker's Call: "+70" after
    // its radius; and the talents listed under the cards.
    expect(find.text(' +40'), findsOneWidget);
    expect(find.text(' +70'), findsOneWidget);
    expect(find.textContaining('+40 Counter Helix Damage'), findsWidgets);

    // At level 1 no talent is learned, so nothing is added.
    heroLevel.value = 1;
    await tester.pump();
    expect(find.text(' +40'), findsNothing);
  });

  test('at 30, all of a hero\'s stat talents add up', () {
    final axe = data.heroes['axe']!;
    final all = TalentPicks().counted(axe, 30);
    final str15 = axe.talents.firstWhere((t) => t.name == '+15 Strength');
    expect(axe.numbersAt(30, talents: all)['str_bonus'], closeTo(str15.bonus['str']!, 1e-9));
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
    // Level 20 has 5 attribute points by default.
    String health(List<Talent> t) =>
        axe.statsAt(20, talents: t, mods: attributePoints.modsFor('axe', 20)).first.value;
    final str15 = axe.talents.firstWhere((t) => t.name == '+15 Strength');
    expect(find.text(health(const [])), findsOneWidget);

    await tester.tap(find.textContaining('+15 Strength'));
    await tester.pump();
    expect(find.text(health([str15])), findsOneWidget);
    expect(find.text('STATS · WITH 1 TALENT AND 5 ATTRIBUTE POINTS'), findsOneWidget);
  });

  testWidgets('the innate ability comes first in the abilities section', (tester) async {
    tester.view.physicalSize = const Size(1400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: TomeHome(data: data, index: SearchIndex.fromGameData(data))));
    await tester.enterText(find.byType(TextField), 'axe');
    await tester.pump();
    final axe = data.heroes['axe']!;
    final innate = data.abilities[axe.abilityKeys.firstWhere((k) => data.abilities[k]!.isInnate)]!;
    final firstRegular = data.abilities[axe.abilityKeys.firstWhere((k) => !data.abilities[k]!.isInnate)]!;
    // The card titles (the last of each name on the page).
    final innateY = tester.getTopLeft(find.text(innate.name).last).dy;
    final regularY = tester.getTopLeft(find.text(firstRegular.name).last).dy;
    expect(innateY, lessThan(regularY));
  });
}
