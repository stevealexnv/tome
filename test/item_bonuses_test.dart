// Items in the hero page's stats: which lines count and the stacking rules.
// Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/item_bonuses.dart';
import 'package:tome/data/models.dart';
import 'package:tome/ui/detail_view.dart';
import 'package:tome/ui/item_slots.dart';

void main() {
  late GameData data;
  late HeroData axe, sniper, universal;

  setUpAll(() {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
      heroStatsJson: read('hero_stats'),
    );
    axe = data.heroes['axe']!; // melee, Strength
    sniper = data.heroes['sniper']!; // ranged, Agility
    universal = data.heroes.values.firstWhere((h) => h.primaryAttr == 'all');
  });

  List<ItemAtLevel> items(List<String> keys, {int? level}) => [
        for (final k in keys) (item: data.items[k]!, level: levelOf(data.items[k]!, level)),
      ];

  /// What [keys] change in [hero]'s numbers at level 1.
  Map<String, num> gain(HeroData hero, List<String> keys, {String treads = 'str', int? level}) {
    final before = hero.numbersAt(1);
    final after = hero.numbersAt(1, mods: itemMods(hero, items(keys, level: level), treads: treads));
    return {for (final k in after.keys) k: after[k]! - (before[k] ?? 0)};
  }

  test('item lines are read with their sign and levels', () {
    final shako = data.items['witless_shako']!.bonusValues;
    expect({for (final b in shako) b.label: b.value}, {'max health increase': 1350, 'max mana': -400});
    // Written as "- {value}" = "-30 / -60": the first level, still negative.
    final stone = data.items['philosophers_stone']!.bonusValues.firstWhere((b) => b.label == 'attack damage');
    expect((stone.label, stone.value), ('attack damage', -30));
    expect(stone.values, [-30, -60]);
    final sliver = data.items['titan_sliver']!.bonusValues.firstWhere((b) => b.label == 'base attack damage');
    expect((sliver.label, sliver.percent, sliver.value), ('base attack damage', true, 15));
  });

  test('plain bonuses add up', () {
    final g = gain(axe, ['heart', 'black_king_bar']);
    // Heart: +40 Strength (20 health each) and 1% of max health as regen.
    expect(g['str'], 50); // + BKB's 10
    expect(g['health'], 50 * 20);
    final health = axe.numbersAt(1)['health']! + 1000;
    expect(g['health_regen'], closeTo(50 * 0.1 + health * 0.01, 1e-9));
    expect(g['damage_bonus'], 50 + 24); // Strength is Axe's primary, + BKB's damage
  });

  test('melee and ranged lines follow the hero', () {
    expect(gain(axe, ['dragon_lance'])['attack_range'], 25);
    expect(gain(sniper, ['dragon_lance'])['attack_range'], 130);
    expect(gain(axe, ['phase_boots'])['move_speed'], 55);
    expect(gain(sniper, ['phase_boots'])['move_speed'], 45);
  });

  test("boots' speed doesn't stack, other speed does", () {
    expect(gain(axe, ['phase_boots', 'power_treads'])['move_speed'], 55);
    expect(gain(axe, ['phase_boots', 'wind_lace'])['move_speed'], 55 + data.items['wind_lace']!.bonusValues.single.value);
  });

  test('% movement speed: only the highest counts', () {
    final base = axe.numbersAt(1)['move_speed']!;
    final yasha = gain(axe, ['yasha'])['move_speed']!;
    final both = gain(axe, ['yasha', 'sange_and_yasha'])['move_speed']!;
    expect(yasha, closeTo(base * 0.06, 1e-9));
    expect(both, closeTo(base * 0.10, 1e-9)); // not 16%
  });

  test('Power Treads: the attribute it is set to', () {
    expect(gain(axe, ['power_treads'], treads: 'agi')['agi'], 10);
    expect(gain(axe, ['power_treads'], treads: 'agi')['str'], 0);
    expect(gain(axe, ['power_treads'])['str'], 10);
  });

  test('magic resistance stacks multiplicatively', () {
    final base = axe.numbersAt(1)['magic_resistance']!;
    final g = gain(axe, ['cloak', 'cloak'])['magic_resistance']!;
    final cloak = data.items['cloak']!.bonusValues.single.value; // 18% in this data
    final expected = 100 - (100 - base) * (1 - cloak / 100) * (1 - cloak / 100) - base;
    expect(g, closeTo(expected, 1e-9));
  });

  test("primary attribute items don't guess for Universal heroes", () {
    final apex = data.items['apex'];
    if (apex == null) return; // not in every data version
    expect(gain(axe, ['apex'])['str'], 40);
    expect(gain(universal, ['apex'])['str'], 0);
  });

  test('what Tome can pick and what it leaves out', () {
    expect(canPickItem(data.items['heart']!), isTrue);
    expect(canPickItem(data.items['blink']!), isFalse); // no stats
    expect(canPickItem(data.items['enhancement_brawny']!), isTrue);
    expect(isEnchantment(data.items['enhancement_brawny']!) && !isNeutralItem(data.items['enhancement_brawny']!), isTrue);
    expect(uncountedLines(data.items['kaya']!, axe), contains(startsWith('+ ')));
    expect(uncountedLines(data.items['dragon_lance']!, axe), isEmpty); // the ranged line isn't Axe's
  });

  test('Dagon 1-5 and the like: the level their key names', () {
    expect(data.items['dagon_3']!.keyLevel, 3);
    expect(data.items['dagon']!.keyLevel, 1);
    expect(hasLevelChoice(data.items['dagon_3']!), isFalse);
    final all = data.items['dagon_3']!.bonusValues.firstWhere((b) => b.label == 'all attributes');
    expect(gain(axe, ['dagon_3'])['str'], all.valueAt(3));
    expect(gain(axe, ['dagon'])['str'], all.valueAt(1));
    expect(all.valueAt(3), greaterThan(all.valueAt(1)));
  });

  test('enchantment tiers and artifact levels', () {
    final brawny = data.items['enhancement_brawny']!;
    expect((hasLevelChoice(brawny), brawny.levels), (true, 3));
    final health = brawny.bonusValues.firstWhere((b) => b.label == 'health');
    expect(gain(axe, ['enhancement_brawny'])['health'], health.valueAt(1));
    expect(gain(axe, ['enhancement_brawny'], level: 3)['health'], health.valueAt(3));
    // Lifesteal only from tier 3 (0 / 0 / 16%).
    expect(gain(axe, ['enhancement_brawny'])['lifesteal'], 0);
    expect(gain(axe, ['enhancement_brawny'], level: 3)['lifesteal'], greaterThan(0));
    expect(hasLevelChoice(data.items['titan_sliver']!), isTrue);
  });

  test('percent of total: health, max mana, attack speed, Intelligence, BAT', () {
    final base = axe.numbersAt(1);
    num pct(String item, String label) =>
        data.items[item]!.bonusValues.firstWhere((b) => b.percent && b.label == label).value;
    final hulking = gain(axe, ['enhancement_hulking']);
    expect(hulking['health'], closeTo(base['health']! * pct('enhancement_hulking', 'health') / 100, 1e-6));
    expect(hulking['attack_speed'], closeTo(base['attack_speed']! * pct('enhancement_hulking', 'attack speed') / 100, 1e-6));
    expect(gain(axe, ['enhancement_wise'])['mana'], closeTo(base['mana']! * pct('enhancement_wise', 'max mana') / 100, 1e-6));
    final manic = pct('enhancement_manic', 'base attack time');
    expect(manic, lessThan(0)); // "- 18% Base Attack Time"
    expect(gain(axe, ['enhancement_manic'])['bat'], closeTo(base['bat']! * manic / 100, 1e-9));
    final crude = gain(axe, ['enhancement_crude']);
    expect(crude['int'], closeTo(base['int']! * pct('enhancement_crude', 'intelligence') / 100, 1e-9));
  });

  group('hero page', () {
    tearDown(() {
      itemPicks.clear('axe');
      heroLevel.value = 1;
    });

    Future<void> showAxe(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DetailView(data: data, ref: const EntryRef(EntryKind.hero, 'axe'), onOpen: (_) {})),
      ));
    }

    testWidgets('picking an item from an empty slot counts it in the stats', (tester) async {
      await showAxe(tester);
      expect(find.text('Stats'), findsNothing); // section titles are upper case
      final healthBefore = axe.numbersAt(1)['health']!.round();
      await tester.tap(find.byTooltip('Add an item').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'heart');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(itemPicks.slotsOf('axe').first, 'heart');
      expect(find.text('STATS · WITH 1 ITEM'), findsOneWidget);
      expect(find.textContaining('${healthBefore + 800}'), findsWidgets);
    });

    testWidgets('an enchantment in its slot, at the tier chosen', (tester) async {
      itemPicks.set('axe', ItemPicks.enchantmentSlot, 'enhancement_brawny');
      await showAxe(tester);
      expect(find.byTooltip('Brawny · Tier 1'), findsOneWidget);
      await tester.tap(find.byTooltip('Brawny · Tier 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Tier 3'));
      await tester.pumpAndSettle();
      expect(itemPicks.levelAt('axe', ItemPicks.enchantmentSlot), 3);
      expect(find.byTooltip('Brawny · Tier 3'), findsOneWidget);
      expect(itemPicks.itemsAtLevel('axe', data).single.level, 3);
    });

    testWidgets('Power Treads shows its attribute choice; uncounted lines are listed', (tester) async {
      itemPicks.set('axe', 0, 'power_treads');
      itemPicks.set('axe', 1, 'kaya');
      await showAxe(tester);
      expect(find.text('Power Treads on  '), findsOneWidget);
      await tester.tap(find.text('Agility'));
      await tester.pump();
      expect(itemPicks.treadsOf(axe), 'agi');
      expect(find.textContaining('Not in the stats:'), findsOneWidget);
      expect(find.textContaining('(Kaya)'), findsOneWidget);
    });
  });
}
