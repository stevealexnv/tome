// Items in a hero's stats: which of an item's bonus lines Tome counts, and
// the game's rules for lines that don't simply add up. Only the item's
// own bonuses: actives, auras and procs aren't stats. Pure Dart.

import 'models.dart';

/// Boots: their movement speed doesn't stack with other boots' (the
/// highest counts), but does with other items' (Wind Lace).
const bootsKeys = {
  'boots',
  'phase_boots',
  'power_treads',
  'arcane_boots',
  'tranquil_boots',
  'travel_boots',
  'travel_boots_2',
  'guardian_greaves',
  'boots_of_bearing',
  'berserkers_sabatons',
};

/// Items whose bonus lines change with a choice: Power Treads' attribute.
const choiceItems = {'power_treads'};

/// An inventory: up to six items, a neutral item and its enchantment.
const inventorySlots = 6;

bool canPickItem(ItemData i) => i.bonusValues.any((b) => _known(b.label, b.percent));

/// Neutral enchantments (Vast, Crude...): their own slot, values per tier.
bool isEnchantment(ItemData i) => i.key.startsWith('enhancement_');

/// Neutral artifacts (Titan Sliver...); not enchantments.
bool isNeutralItem(ItemData i) => i.cost <= 0 && !isEnchantment(i);

/// An item and the level its values are counted at (1-based).
typedef ItemAtLevel = ({ItemData item, int level});

/// Whether the page should offer a level for [i]: enchantment tiers and
/// neutral artifact levels. Items whose levels are separate items (Dagon
/// 1-5) take the level from their key.
bool hasLevelChoice(ItemData i) => i.levels > 1 && i.keyLevel == null;

/// The level [i] counts at: its key's for Dagon and the like, else
/// [chosen] (1 by default) within its levels.
int levelOf(ItemData i, int? chosen) => i.keyLevel ?? (chosen ?? 1).clamp(1, i.levels);

/// One item line's change to [hero], or null when Tome doesn't count it
/// (cast range, spell amplification, vision rules...). [treads] is the
/// attribute Power Treads is set to.
StatMod? itemLineMod(ItemBonus b, HeroData hero, {String treads = 'str', int level = 1}) {
  final v = b.valueAt(level);
  final melee = hero.attackType == 'Melee';
  StatMod add(String stat) => StatMod(StatOp.add, v, stat: stat);
  if (b.percent) {
    return switch (b.label) {
      'magic resistance' => add('magic_resistance'),
      'evasion' => add('evasion'),
      'status resistance' => add('status_resistance'),
      'lifesteal' => add('lifesteal'),
      'movement speed' => StatMod(StatOp.movePercent, v),
      'max health regen' => StatMod(StatOp.maxHealthRegenPercent, v),
      'base attack damage' => StatMod(StatOp.baseDamagePercent, v),
      'health' => StatMod(StatOp.healthPercent, v),
      'max mana' => StatMod(StatOp.manaPercent, v),
      'attack speed' => StatMod(StatOp.attackSpeedPercent, v),
      'intelligence' => StatMod(StatOp.intelligencePercent, v),
      'base attack time' => StatMod(StatOp.batPercent, v),
      _ => null,
    };
  }
  return switch (b.label) {
    'damage' || 'attack damage' => add('damage'),
    'strength' => add('str'),
    'agility' => add('agi'),
    'intelligence' => add('int'),
    'all attributes' => add('all'),
    'health' || 'max health increase' => add('health'),
    'mana' || 'max mana' => add('mana'),
    'health regeneration' => add('health_regen'),
    'mana regeneration' => add('mana_regen'),
    'armor' => add('armor'),
    'attack speed' => add('attack_speed'),
    'movement speed' => add('move_speed'),
    'move speed (melee heroes)' => melee ? add('move_speed') : null,
    'move speed (ranged heroes)' => melee ? null : add('move_speed'),
    'attack range (melee only)' => melee ? add('attack_range') : null,
    'attack range (ranged only)' => melee ? null : add('attack_range'),
    'attack range (melee & ranged)' => add('attack_range'),
    'night vision' || 'bonus night vision' => add('night_vision'),
    'selected attribute' => add(treads),
    // Universal heroes have no single primary attribute; the game's rule
    // for them isn't in the data, so these don't count for them.
    'primary attribute' => hero.primaryAttr == 'all' ? null : add(hero.primaryAttr),
    _ => null,
  };
}

/// Lines [itemLineMod] can count for some hero.
bool _known(String label, bool percent) => percent
    ? const {
        'magic resistance',
        'evasion',
        'status resistance',
        'lifesteal',
        'movement speed',
        'max health regen',
        'base attack damage',
        'health',
        'max mana',
        'attack speed',
        'intelligence',
        'base attack time',
      }.contains(label)
    : const {
        'damage',
        'attack damage',
        'strength',
        'agility',
        'intelligence',
        'all attributes',
        'health',
        'max health increase',
        'mana',
        'max mana',
        'health regeneration',
        'mana regeneration',
        'armor',
        'attack speed',
        'movement speed',
        'move speed (melee heroes)',
        'move speed (ranged heroes)',
        'attack range (melee only)',
        'attack range (ranged only)',
        'attack range (melee & ranged)',
        'night vision',
        'bonus night vision',
        'selected attribute',
        'primary attribute',
        'secondary stats',
      }.contains(label);

/// All [items]' changes to [hero]'s stats, with the game's stacking rules:
/// boots' movement speed and % movement speed (Yasha, Manta, Trident...)
/// don't stack, so only the highest of each counts. Pupil's Gift's
/// "secondary stats" are the two attributes that aren't the primary one.
List<StatMod> itemMods(HeroData hero, Iterable<ItemAtLevel> items, {String treads = 'str'}) {
  final mods = <StatMod>[];
  num bootsSpeed = 0, movePercent = 0;
  for (final (:item, :level) in items) {
    for (final b in item.bonusValues) {
      if (!b.percent && b.label == 'secondary stats') {
        if (hero.primaryAttr == 'all') continue;
        for (final a in const ['str', 'agi', 'int']) {
          if (a != hero.primaryAttr) mods.add(StatMod(StatOp.add, b.valueAt(level), stat: a));
        }
        continue;
      }
      final m = itemLineMod(b, hero, treads: treads, level: level);
      if (m == null) continue;
      if (m.op == StatOp.movePercent) {
        if (m.value > movePercent) movePercent = m.value;
      } else if (m.stat == 'move_speed' && bootsKeys.contains(item.key)) {
        if (m.value > bootsSpeed) bootsSpeed = m.value;
      } else {
        mods.add(m);
      }
    }
  }
  if (bootsSpeed > 0) mods.add(StatMod(StatOp.add, bootsSpeed, stat: 'move_speed'));
  if (movePercent > 0) mods.add(StatMod(StatOp.movePercent, movePercent));
  return mods;
}

/// [item]'s lines that don't count for [hero], as shown on the item page
/// ("+ 15% Spell Amplification"), for the "not counted" note.
List<String> uncountedLines(ItemData item, HeroData hero) => [
      for (final b in item.bonusValues)
        if (!(b.label == 'secondary stats' && hero.primaryAttr != 'all') &&
            itemLineMod(b, hero) == null &&
            // Lines for the other attack type aren't "not counted", just not this hero's.
            !b.label.contains('(melee') &&
            !b.label.contains('(ranged'))
          b.text,
    ];
