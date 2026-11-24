// Abilities that change their hero's stats. Run with: flutter test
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

  AbilityData ability(String k) => data.abilities[k]!;
  AbilityBuff buff(String k) => abilityBuffByKey[k]!;
  Talent talent(String hero, String name) => data.heroes[hero]!.talents.firstWhere((t) => t.name == name);

  test('every listed ability is in the data and finds all its values', () {
    // If this fails after a data update, a label changed or an ability was
    // removed: fix the entry in lib/data/ability_buffs.dart.
    for (final b in abilityBuffs) {
      final a = data.abilities[b.ability];
      expect(a, isNotNull, reason: b.ability);
      for (final e in b.effects) {
        final values = a!.values[e.label];
        expect(values, isNotNull, reason: '${b.ability}: "${e.label}"');
        expect(values!.any((v) => num.tryParse(v.replaceAll('%', '')) != 0), isTrue,
            reason: '${b.ability}: "${e.label}" is all zeros');
      }
      if (b.kind == BuffKind.stacks) expect(buffMaxStacks(a!, b, 1), greaterThan(0), reason: b.ability);
      if (b.kind == BuffKind.condition) expect(b.condition, isNotNull, reason: b.ability);
    }
  });

  test('ultimates unlock at 6, 12 and 18; other abilities at 1, 3, 5 and 7', () {
    final rage = ability('alchemist_chemical_rage'), b = buff('alchemist_chemical_rage');
    expect([for (final l in [5, 6, 11, 12, 18, 30]) maxBuffLevel(rage, b, l, ultimate: true)], [0, 1, 1, 2, 3, 3]);
    final blood = ability('dragon_knight_dragon_blood'), db = buff('dragon_knight_dragon_blood');
    expect(maxBuffLevel(blood, db, 1, ultimate: false), 1);
    final edf = ability('dragon_knight_elder_dragon_form');
    expect(isUltimate(data.heroes['dragon_knight']!, 'dragon_knight_elder_dragon_form', data), isTrue);
    expect(maxBuffLevel(edf, buff('dragon_knight_elder_dragon_form'), 30, ultimate: true), 3);
  });

  test('Chemical Rage sets base attack time, and its talent lowers it', () {
    final alch = data.heroes['alchemist']!;
    final rage = ability('alchemist_chemical_rage'), b = buff('alchemist_chemical_rage');
    final mods = buffMods(rage, b, level: 3);
    final v = alch.numbersAt(18, mods: mods);
    expect(v['bat'], 1.0); // 1.2 / 1.1 / 1
    expect(v['health_regen']! - alch.numbersAt(18)['health_regen']!, closeTo(120, 1e-9));
    expect(v['move_speed']! - alch.numbersAt(18)['move_speed']!, closeTo(40, 1e-9)); // flat
    final withTalent = buffMods(rage, b,
        level: 3, talents: [talent('alchemist', '-0.1s Chemical Rage Base Attack Time')], heroLevel: 25);
    expect(alch.numbersAt(25, mods: withTalent)['bat'], closeTo(0.9, 1e-9));
    // The talent only counts from its level.
    final early = buffMods(rage, b,
        level: 3, talents: [talent('alchemist', '-0.1s Chemical Rage Base Attack Time')], heroLevel: 18);
    expect(alch.numbersAt(18, mods: early)['bat'], 1.0);
  });

  test("God's Strength adds a percentage of base damage, in green", () {
    final sven = data.heroes['sven']!;
    final mods = buffMods(ability('sven_gods_strength'), buff('sven_gods_strength'), level: 3);
    expect(mods.single.op, StatOp.baseDamagePercent);
    final plain = sven.numbersAt(18), buffed = sven.numbersAt(18, mods: mods);
    final white = (plain['damage_min']! + plain['damage_max']!) / 2;
    expect(buffed['damage_bonus']! - plain['damage_bonus']!, closeTo(white * 1.9, 1e-6)); // 190%
  });

  test('percentage movement speed applies after flat bonuses, capped at 550', () {
    final ns = data.heroes['night_stalker']!;
    final mods = buffMods(ability('night_stalker_hunter_in_the_night'), buff('night_stalker_hunter_in_the_night'),
        level: 1);
    final base = ns.numbersAt(1)['move_speed']!;
    expect(ns.numbersAt(1, mods: mods)['move_speed'], closeTo((base * 1.24).clamp(0, 550), 1e-9));
    final wr = data.heroes['windrunner']!;
    final windrun = buffMods(ability('windrunner_windrun'), buff('windrunner_windrun'), level: 4);
    expect(wr.numbersAt(30, mods: [...windrun, ...windrun, ...windrun])['move_speed'], 550);
  });

  test('stacks multiply, up to the maximum in the data', () {
    final jugg = data.heroes['juggernaut']!;
    final a = ability('juggernaut_bladeform'), b = buff('juggernaut_bladeform');
    expect(buffMaxStacks(a, b, 1), 10);
    final mods = buffMods(a, b, level: 1, stacks: 10);
    final v = jugg.numbersAt(10, mods: mods);
    expect(v['agi_bonus'], closeTo(jugg.attributeAt('agi', 10) * 0.25, 1e-9)); // 10 x 2.5%
    final none = buffMods(a, b, level: 1, stacks: 0);
    expect(none, isEmpty);
  });

  test('magic resistance from abilities stacks multiplicatively', () {
    final am = data.heroes['antimage']!;
    final mods = buffMods(ability('antimage_counterspell'), buff('antimage_counterspell'), level: 4);
    final base = am.numbersAt(7)['magic_resistance']!; // 25
    final counter = buffValue(ability('antimage_counterspell'), 'magic resistance', 4)!.value;
    expect(am.numbersAt(7, mods: mods)['magic_resistance'], closeTo(100 - (100 - base) * (100 - counter) / 100, 1e-9));
  });

  test('talents that improve a listed ability are recognised', () {
    final alch = data.heroes['alchemist']!;
    expect(talentImprovesBuff(talent('alchemist', '-0.1s Chemical Rage Base Attack Time'), alch, data), isTrue);
    final sven = data.heroes['sven']!;
    expect(talentImprovesBuff(talent('sven', '+50% God\'s Strength Damage'), sven, data), isTrue);
    final cleaveTalents = sven.talents.where((t) => t.name.contains('Cleave'));
    for (final t in cleaveTalents) {
      expect(talentImprovesBuff(t, sven, data), isFalse, reason: t.name);
    }
  });

  test('passives are on by default; casts are off until ticked', () {
    final picks = BuffPicks();
    final dk = data.heroes['dragon_knight']!;
    expect(picks.isOn('dragon_knight', buff('dragon_knight_dragon_blood')), isTrue);
    expect(picks.isOn('dragon_knight', buff('dragon_knight_elder_dragon_form')), isFalse);
    final plain = dk.numbersAt(10)['armor']!;
    expect(dk.numbersAt(10, mods: picks.modsFor(dk, data, 10, const []))['armor'], greaterThan(plain));
    // A picked level above what the hero can have is lowered.
    final edf = ability('dragon_knight_elder_dragon_form'), b = buff('dragon_knight_elder_dragon_form');
    picks.setLevel('dragon_knight', b, 3);
    expect(picks.levelFor('dragon_knight', edf, b, 6, ultimate: true), 1);
  });

  testWidgets('ticking Chemical Rage changes the base attack time on the page', (tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    heroLevel.value = 18;
    buffPicks.clear('alchemist');
    addTearDown(() {
      heroLevel.value = 1;
      buffPicks.clear('alchemist');
    });
    await tester.pumpWidget(MaterialApp(home: TomeHome(data: data, index: SearchIndex.fromGameData(data))));
    await tester.enterText(find.byType(TextField), 'alchemist');
    await tester.pump();

    expect(find.text('1.70'), findsWidgets); // Alchemist's base attack time
    await tester.tap(find.byKey(const ValueKey('buff:alchemist_chemical_rage')));
    await tester.pump();
    expect(find.text('1'), findsWidgets);
    // Level 18 also has 3 attribute points by default (18 - 15).
    expect(find.text('STATS · WITH 1 ABILITY AND 3 ATTRIBUTE POINTS'), findsOneWidget);
  });

  group('talents worded differently from the data', () {
    num? stat(List<StatMod> mods, String s, [StatOp op = StatOp.add]) {
      final hit = mods.where((m) => m.op == op && m.stat == s);
      return hit.isEmpty ? null : hit.fold<num>(0, (sum, m) => sum + m.value);
    }

    List<StatMod> withTalent(String hero, String key, String talentName, {int level = 3, int stacks = 1}) =>
        buffMods(ability(key), buff(key), level: level, stacks: stacks, talents: [talent(hero, talentName)]);

    test('"Regeneration", "Regen" and "HP Regen" mean health regen', () {
      expect(stat(withTalent('alchemist', 'alchemist_chemical_rage', '+50 Chemical Rage Regeneration'), 'health_regen'),
          120 + 50);
      expect(stat(withTalent('slark', 'slark_shadow_dance', '+30 Shadow Dance Regen'), 'health_regen'), 120 + 30);
    });

    test('one talent for two values: "HP Regen/Armor"', () {
      final plain = buffMods(ability('dragon_knight_dragon_blood'), buff('dragon_knight_dragon_blood'), level: 4);
      final mods = withTalent('dragon_knight', 'dragon_knight_dragon_blood', '+12 Dragon Blood HP Regen/Armor', level: 4);
      expect(stat(mods, 'health_regen')! - stat(plain, 'health_regen')!, 12);
      expect(stat(mods, 'armor')! - stat(plain, 'armor')!, 12);
    });

    test('"+10/1% Fiery Soul Per Stack" improves both values, per stack', () {
      final mods = withTalent('lina', 'lina_fiery_soul', '+10/1% Fiery Soul Per Stack', level: 4, stacks: 2);
      expect(stat(mods, 'attack_speed'), (28 + 10) * 2);
      expect(stat(mods, '', StatOp.movePercent), (2.5 + 1) * 2);
    });

    test('"Armor Per Stack" names "roar armor bonus per stack"; "Attack Speed" names "per stack"', () {
      final uproar = withTalent('primal_beast', 'primal_beast_uproar', '+6 Uproar Armor Per Stack', level: 4);
      final plainUproar = buffMods(ability('primal_beast_uproar'), buff('primal_beast_uproar'), level: 4);
      expect(stat(uproar, 'armor')! - stat(plainUproar, 'armor')!, 6);
      final fervor = withTalent('troll_warlord', 'troll_warlord_fervor', '+4 Fervor Attack Speed', level: 4);
      expect(stat(fervor, 'attack_speed'), 30 + 4);
    });

    test('a stat the ability doesn\'t give, and other wordings', () {
      expect(stat(withTalent('slark', 'slark_shadow_dance', '+100 Shadow Dance Attack Speed'), 'attack_speed'), 100);
      expect(stat(withTalent('mirana', 'mirana_invis', 'Moonlight Shadow gives +20% Evasion'), 'evasion'), 20);
      expect(
          stat(withTalent('broodmother', 'broodmother_insatiable_hunger', '-0.15s BAT during Insatiable Hunger'), 'bat'),
          -0.15);
      expect(
          stat(withTalent('night_stalker', 'night_stalker_hunter_in_the_night', '20% Hunter in the Night Status Resistance',
              level: 1), 'status_resistance'),
          20);
    });

    test('"Self" takes the hero\'s value: "+20/35 Bloodlust / Self Attack Speed"', () {
      final mods = withTalent('ogre_magi', 'ogre_magi_bloodlust', '+20/35 Bloodlust / Self Attack Speed', level: 4);
      expect(stat(mods, 'attack_speed'), 80 + 35);
    });

    test('"Max Souls" raises the stack limit', () {
      final a = ability('nevermore_necromastery'), b = buff('nevermore_necromastery');
      expect(buffMaxStacks(a, b, 1), 20);
      expect(buffMaxStacks(a, b, 1, talents: [talent('nevermore', '+5 Necromastery Max Souls')]), 25);
    });

    test('duration, cooldown, range and other talents don\'t count', () {
      for (final h in data.heroes.values) {
        for (final t in h.talents) {
          if (RegExp(r'\b(Duration|Cooldown|Cast Range|AoE|Radius|Charges?|Distance|Dispels?)\b', caseSensitive: false)
              .hasMatch(t.name)) {
            expect(talentImprovesBuff(t, h, data), isFalse, reason: '${h.name}: ${t.name}');
          }
        }
      }
    });
  });
}
