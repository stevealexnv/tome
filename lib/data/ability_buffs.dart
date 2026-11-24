// Abilities that change their own hero's stats (Chemical Rage, God's
// Strength, Grow...), and how. The data only says "Bonus Damage: 110%" or
// "Movement Speed: 60%": not whether that's the hero's own stat, a slow on
// enemies or a proc. So the list of which abilities count, and what each
// value does, is written here by hand; the numbers themselves come from the
// data, so patches that change them need nothing here. A test checks that
// every entry still finds its values (test/ability_buffs_test.dart).
// Pure Dart.

import 'models.dart';

enum BuffKind {
  /// Always on (Dragon Blood, Psi Blades); can be switched off.
  passive,

  /// Cast to get it (Chemical Rage); off until switched on.
  active,

  /// On only in a situation the hero page asks about ([AbilityBuff.condition]).
  condition,

  /// Per stack, up to the ability's maximum ([AbilityBuff.maxStacks]).
  stacks,
}

/// One value of an ability and what it does to the hero.
class BuffEffect {
  const BuffEffect(this.label, this.stat, {this.op = StatOp.add, this.scale = 1});

  /// The value's label in the data, lowercase ("bonus armor").
  final String label;

  /// For [StatOp.add]. "move_speed" and "damage" switch to the percentage
  /// ops by themselves when the value is a percentage ("12%").
  final String stat;
  final StatOp op;

  /// For buffs that are stronger on the hero itself (Vengeance Aura x1.25).
  final num scale;
}

class AbilityBuff {
  const AbilityBuff(this.ability, this.kind, this.effects, {this.condition, this.maxStacks});

  /// The ability key ("alchemist_chemical_rage").
  final String ability;
  final BuffKind kind;
  final List<BuffEffect> effects;

  /// For [BuffKind.condition]: what to ask ("At night").
  final String? condition;

  /// For [BuffKind.stacks]: the label of the maximum stacks in the data.
  final String? maxStacks;
}

/// Every ability Tome applies, by hero (alphabetical by ability key).
const abilityBuffs = <AbilityBuff>[
  // Always on.
  AbilityBuff('antimage_counterspell', BuffKind.passive, [BuffEffect('magic resistance', 'magic_resistance')]),
  AbilityBuff('beastmaster_inner_beast', BuffKind.passive, [BuffEffect('bonus attack speed', 'attack_speed')]),
  AbilityBuff('crystal_maiden_brilliance_aura', BuffKind.passive, [BuffEffect('mana regen', 'mana_regen')]),
  AbilityBuff('dragon_knight_dragon_blood', BuffKind.passive, [
    BuffEffect('bonus hp regen', 'health_regen'),
    BuffEffect('bonus armor', 'armor'),
  ]),
  AbilityBuff('lycan_feral_impulse', BuffKind.passive, [
    BuffEffect('bonus damage', 'damage'),
    BuffEffect('bonus hp regen', 'health_regen'),
  ]),
  AbilityBuff('magnataur_empower', BuffKind.passive, [
    // "Empower is always on Magnus with 30% larger bonus."
    BuffEffect('bonus damage', 'damage', scale: 1.3),
  ]),
  AbilityBuff('marci_bodyguard', BuffKind.passive, [BuffEffect('lifesteal', 'lifesteal')]),
  AbilityBuff('obsidian_destroyer_objurgation', BuffKind.passive, [BuffEffect('bonus mana', 'mana')]),
  AbilityBuff('phantom_assassin_immaterial', BuffKind.passive, [BuffEffect('bonus evasion', 'evasion')]),
  AbilityBuff('skeleton_king_vampiric_spirit', BuffKind.passive, [BuffEffect('lifesteal', 'lifesteal')]),
  AbilityBuff('templar_assassin_psi_blades', BuffKind.passive, [BuffEffect('bonus attack range', 'attack_range')]),
  AbilityBuff('tiny_grow', BuffKind.passive, [
    BuffEffect('bonus armor', 'armor'),
    BuffEffect('bonus damage', 'damage'),
    BuffEffect('movement speed bonus', 'move_speed'),
  ]),
  AbilityBuff('vengefulspirit_command_aura', BuffKind.passive, [
    // "Vengeful Spirit herself receives 25% extra bonus."
    BuffEffect('base damage bonus', 'damage', scale: 1.25),
  ]),
  AbilityBuff('viper_corrosive_skin', BuffKind.passive, [BuffEffect('magic resistance', 'magic_resistance')]),

  // Only in some situations.
  AbilityBuff('broodmother_spin_web', BuffKind.condition, [BuffEffect('movespeed bonus', 'move_speed')],
      condition: 'On a web'),
  AbilityBuff('huskar_berserkers_blood', BuffKind.condition, [
    BuffEffect('max attack speed', 'attack_speed'),
    BuffEffect('max str regen', '', op: StatOp.strengthRegenPercent),
    BuffEffect('max magic resist', 'magic_resistance'),
  ], condition: 'At low health (full bonus)'),
  AbilityBuff('night_stalker_hunter_in_the_night', BuffKind.condition, [
    BuffEffect('move speed', 'move_speed'),
    BuffEffect('attack speed', 'attack_speed'),
  ], condition: 'At night'),
  AbilityBuff('nyx_assassin_scarab_metabolism', BuffKind.condition, [
    BuffEffect('max hp regen', '', op: StatOp.maxHealthRegenPercent),
    BuffEffect('max mana regen', '', op: StatOp.maxManaRegenPercent),
    BuffEffect('bonus movement speed', 'move_speed'),
  ], condition: 'Not damaged for 3s'),
  AbilityBuff('slardar_seaborn_sentinel', BuffKind.condition, [
    BuffEffect('bonus move speed', 'move_speed'),
    BuffEffect('hp regen', 'health_regen'),
    BuffEffect('bonus armor', 'armor'),
    BuffEffect('bonus attack damage', 'damage'),
  ], condition: 'In water'),
  AbilityBuff('slark_shadow_dance', BuffKind.condition, [
    BuffEffect('bonus movement speed', 'move_speed'),
    BuffEffect('health gained per second', 'health_regen'),
  ], condition: 'Not visible to enemies'),
  AbilityBuff('templar_assassin_inner_peace', BuffKind.condition, [
    BuffEffect('max health regen', 'health_regen'),
    BuffEffect('max mana regen', 'mana_regen'),
  ], condition: 'Meditating'),
  AbilityBuff('treant_natures_guise', BuffKind.condition, [BuffEffect('movement speed bonus', 'move_speed')],
      condition: 'Near trees'),
  AbilityBuff('troll_warlord_berserkers_rage', BuffKind.condition, [
    BuffEffect('bonus move speed', 'move_speed'),
    BuffEffect('base attack time', '', op: StatOp.setBat),
  ], condition: 'Melee form'),

  // Per stack.
  AbilityBuff('juggernaut_bladeform', BuffKind.stacks, [
    BuffEffect('base agility per stack', '', op: StatOp.baseAgilityPercent),
    BuffEffect('movement speed per stack', 'move_speed'),
  ], maxStacks: 'max stacks'),
  AbilityBuff('largo_amphibian_rhapsody', BuffKind.stacks, [BuffEffect('armor per stack', 'armor')],
      maxStacks: 'max stacks'),
  AbilityBuff('lina_fiery_soul', BuffKind.stacks, [
    BuffEffect('attack speed bonus', 'attack_speed'),
    BuffEffect('move speed bonus', 'move_speed'),
  ], maxStacks: 'max stacks'),
  AbilityBuff('nevermore_necromastery', BuffKind.stacks, [BuffEffect('damage per soul', 'damage')],
      maxStacks: 'base max souls'),
  AbilityBuff('primal_beast_uproar', BuffKind.stacks, [
    BuffEffect('bonus damage per stack', 'damage'),
    BuffEffect('roar armor bonus per stack', 'armor'),
  ], maxStacks: 'max stacks'),
  AbilityBuff('shredder_reactive_armor', BuffKind.stacks, [
    BuffEffect('bonus armor', 'armor'),
    BuffEffect('bonus hp regen', 'health_regen'),
  ], maxStacks: 'max stacks'),
  AbilityBuff('troll_warlord_fervor', BuffKind.stacks, [BuffEffect('attack speed per stack', 'attack_speed')],
      maxStacks: 'max stacks'),

  // Cast (including on themselves when they're ally buffs).
  AbilityBuff('alchemist_berserk_potion', BuffKind.active, [
    BuffEffect('attack speed', 'attack_speed'),
    BuffEffect('hp regen', 'health_regen'),
    BuffEffect('move speed', 'move_speed'),
  ]),
  AbilityBuff('alchemist_chemical_rage', BuffKind.active, [
    BuffEffect('base attack time', '', op: StatOp.setBat),
    BuffEffect('bonus health regen', 'health_regen'),
    BuffEffect('bonus move speed', 'move_speed'),
  ]),
  AbilityBuff('arc_warden_magnetic_field', BuffKind.active, [
    BuffEffect('attack speed bonus', 'attack_speed'),
    BuffEffect('evasion bonus', 'evasion'),
  ]),
  AbilityBuff('axe_berserkers_call', BuffKind.active, [BuffEffect('bonus armor', 'armor')]),
  AbilityBuff('bloodseeker_bloodrage', BuffKind.active, [BuffEffect('attack speed', 'attack_speed')]),
  AbilityBuff('broodmother_insatiable_hunger', BuffKind.active, [
    BuffEffect('base attack damage bonus', 'damage'),
    BuffEffect('lifesteal', 'lifesteal'),
  ]),
  AbilityBuff('chen_divine_favor', BuffKind.active, [
    BuffEffect('armor', 'armor'),
    BuffEffect('regen per sec', 'health_regen'),
  ]),
  AbilityBuff('clinkz_death_pact', BuffKind.active, [BuffEffect('bonus health', 'health')]),
  AbilityBuff('clinkz_wind_walk', BuffKind.active, [BuffEffect('bonus movement speed', 'move_speed')]),
  AbilityBuff('doom_bringer_scorched_earth', BuffKind.active, [
    BuffEffect('bonus hp regen', 'health_regen'),
    BuffEffect('bonus move speed', 'move_speed'),
  ]),
  AbilityBuff('dragon_knight_elder_dragon_form', BuffKind.active, [
    BuffEffect('bonus move speed', 'move_speed'),
    BuffEffect('bonus attack range', 'attack_range'),
  ]),
  AbilityBuff('hoodwink_scurry', BuffKind.active, [BuffEffect('bonus movement speed', 'move_speed')]),
  AbilityBuff('legion_commander_overwhelming_odds', BuffKind.active, [
    BuffEffect('bonus attack speed', 'attack_speed'),
  ]),
  AbilityBuff('legion_commander_press_the_attack', BuffKind.active, [
    BuffEffect('bonus move speed', 'move_speed'),
    BuffEffect('hp regen', 'health_regen'),
  ]),
  AbilityBuff('life_stealer_rage', BuffKind.active, [
    BuffEffect('magic resistance', 'magic_resistance'),
    BuffEffect('movespeed bonus', 'move_speed'),
  ]),
  AbilityBuff('lina_flame_cloak', BuffKind.active, [BuffEffect('magic resistance', 'magic_resistance')]),
  AbilityBuff('lone_druid_true_form', BuffKind.active, [
    BuffEffect('bonus armor', 'armor'),
    BuffEffect('bonus attack damage', 'damage'),
  ]),
  AbilityBuff('lycan_shapeshift', BuffKind.active, [
    BuffEffect('health bonus', 'health'),
    BuffEffect('bonus night vision', 'night_vision'),
  ]),
  AbilityBuff('mirana_invis', BuffKind.active, [BuffEffect('movement speed', 'move_speed')]),
  AbilityBuff('mirana_leap', BuffKind.active, [BuffEffect('attack speed bonus', 'attack_speed')]),
  AbilityBuff('monkey_king_mischief', BuffKind.active, [BuffEffect('bonus move speed', 'move_speed')]),
  AbilityBuff('monkey_king_wukongs_command', BuffKind.active, [BuffEffect('bonus armor', 'armor')]),
  AbilityBuff('nevermore_frenzy', BuffKind.active, [
    BuffEffect('bonus attack speed', 'attack_speed'),
    BuffEffect('bonus move speed', 'move_speed'),
  ]),
  AbilityBuff('night_stalker_darkness', BuffKind.active, [BuffEffect('bonus damage', 'damage')]),
  AbilityBuff('ogre_magi_bloodlust', BuffKind.active, [
    BuffEffect('bonus move speed', 'move_speed'),
    BuffEffect('bonus attack speed', 'attack_speed'),
  ]),
  AbilityBuff('omniknight_martyr', BuffKind.active, [
    BuffEffect('bonus hp regen', 'health_regen'),
    BuffEffect('magic resistance', 'magic_resistance'),
  ]),
  AbilityBuff('pangolier_gyroshell', BuffKind.active, [BuffEffect('magic resistance', 'magic_resistance')]),
  AbilityBuff('phantom_assassin_blur', BuffKind.active, [BuffEffect('bonus movement speed', 'move_speed')]),
  AbilityBuff('ringmaster_the_box', BuffKind.active, [
    BuffEffect('bonus movement speed', 'move_speed'),
    BuffEffect('bonus magic resistance', 'magic_resistance'),
  ]),
  AbilityBuff('slardar_sprint', BuffKind.active, [BuffEffect('bonus move speed', 'move_speed')]),
  AbilityBuff('spirit_breaker_bulldoze', BuffKind.active, [
    BuffEffect('movement speed', 'move_speed'),
    BuffEffect('status resistance', 'status_resistance'),
  ]),
  AbilityBuff('spirit_breaker_planar_pocket', BuffKind.active, [
    BuffEffect('self magic resistance', 'magic_resistance'),
  ]),
  AbilityBuff('sven_gods_strength', BuffKind.active, [BuffEffect('bonus damage', 'damage')]),
  AbilityBuff('sven_warcry', BuffKind.active, [BuffEffect('bonus armor', 'armor')]),
  AbilityBuff('templar_assassin_refraction', BuffKind.active, [BuffEffect('bonus damage', 'damage')]),
  AbilityBuff('terrorblade_demon_zeal', BuffKind.active, [
    BuffEffect('bonus attack speed', 'attack_speed'),
    BuffEffect('bonus movement speed', 'move_speed'),
    BuffEffect('bonus health regen', 'health_regen'),
  ]),
  AbilityBuff('terrorblade_metamorphosis', BuffKind.active, [
    BuffEffect('base attack time', '', op: StatOp.setBat),
    BuffEffect('attack range', '', op: StatOp.setAttackRange),
    BuffEffect('bonus damage', 'damage'),
  ]),
  AbilityBuff('troll_warlord_battle_trance', BuffKind.active, [
    BuffEffect('lifesteal', 'lifesteal'),
    BuffEffect('attack speed', 'attack_speed'),
    BuffEffect('movement speed', 'move_speed'),
    BuffEffect('status resistance', 'status_resistance'),
  ]),
  AbilityBuff('tusk_drinking_buddies', BuffKind.active, [
    BuffEffect('bonus movement speed', 'move_speed'),
    BuffEffect('bonus armor', 'armor'),
  ]),
  AbilityBuff('undying_flesh_golem', BuffKind.active, [BuffEffect('bonus movespeed', 'move_speed')]),
  AbilityBuff('ursa_enrage', BuffKind.active, [BuffEffect('status resistance', 'status_resistance')]),
  AbilityBuff('ursa_overpower', BuffKind.active, [BuffEffect('bonus attack speed', 'attack_speed')]),
  AbilityBuff('visage_silent_as_the_grave', BuffKind.active, [
    BuffEffect('bonus movespeed', 'move_speed'),
    BuffEffect('bonus damage', 'damage'),
  ]),
  AbilityBuff('windrunner_windrun', BuffKind.active, [
    BuffEffect('move speed bonus', 'move_speed'),
    BuffEffect('evasion', 'evasion'),
  ]),
  AbilityBuff('winter_wyvern_arctic_burn', BuffKind.active, [BuffEffect('bonus attack range', 'attack_range')]),
  AbilityBuff('wisp_overcharge', BuffKind.active, [
    BuffEffect('bonus attack speed', 'attack_speed'),
    BuffEffect('max health regen', '', op: StatOp.maxHealthRegenPercent),
  ]),
];

final Map<String, AbilityBuff> abilityBuffByKey = {for (final b in abilityBuffs) b.ability: b};

/// The value of [label] at ability [level] (1-based; the last one when
/// the data has fewer), and whether it's a percentage. Null if missing.
({num value, bool percent})? buffValue(AbilityData a, String label, int level) {
  final list = a.values[label];
  if (list == null || list.isEmpty) return null;
  final raw = list[(level - 1).clamp(0, list.length - 1)].trim();
  final v = num.tryParse(raw.replaceAll('%', ''));
  return v == null ? null : (value: v, percent: raw.endsWith('%'));
}

/// How many levels the buff's values have (1 for single values).
int buffLevels(AbilityData a, AbilityBuff b) {
  var levels = 1;
  for (final e in b.effects) {
    final n = a.values[e.label]?.length ?? 1;
    if (n > levels) levels = n;
  }
  return levels;
}

/// Whether [key] is [hero]'s ultimate: the last of its regular abilities
/// (not innate, not hidden). The value count doesn't tell: Elder Dragon
/// Form has 4 levels, the last from Aghanim's Scepter.
bool isUltimate(HeroData hero, String key, GameData data) {
  final regular = [
    for (final k in hero.abilityKeys)
      if (data.abilities[k] case final a? when !a.isInnate && !a.behavior.contains('Hidden')) k,
  ];
  return regular.isNotEmpty && regular.last == key;
}

/// The highest ability level a hero can have at [heroLevel]: an
/// [ultimate] at 6, 12 and 18; other abilities at 1, 3, 5 and 7; single
/// values always. 0 when it can't be learned yet. Never above the levels
/// the data has.
int maxBuffLevel(AbilityData a, AbilityBuff b, int heroLevel, {required bool ultimate}) {
  final levels = buffLevels(a, b);
  if (levels == 1) return 1;
  if (ultimate) return (heroLevel ~/ 6).clamp(0, levels < 3 ? levels : 3);
  return ((heroLevel + 1) ~/ 2).clamp(0, levels < 4 ? levels : 4);
}

/// The most stacks the data allows at ability [level], plus what picked
/// [talents] reached by [heroLevel] add ("+5 Necromastery Max Souls"), or
/// null for buffs without stacks.
int? buffMaxStacks(AbilityData a, AbilityBuff b, int level,
    {Iterable<Talent> talents = const [], int heroLevel = 30}) {
  final label = b.maxStacks;
  if (label == null) return null;
  final base = buffValue(a, label, level)?.value;
  if (base == null) return null;
  var extra = 0 as num;
  for (final t in talents) {
    if (t.heroLevel > heroLevel) continue;
    final m = _talentAbout(t.name, a.name);
    if (m == null) continue;
    for (final (i, part) in m.parts.indexed) {
      if (_matches(part, label)) extra += m.valueFor(i);
    }
  }
  return (base + extra).toInt();
}

/// What a talent says about one ability: its number(s) and what they're
/// for ("+12 Dragon Blood HP Regen/Armor" -> [12], ["hp regen", "armor"]).
class _TalentAbout {
  _TalentAbout(this.values, this.percent, this.parts, {this.text = '', this.unit = ''});
  final List<num> values;
  final bool percent;
  final List<String> parts;

  /// The number as written ("+40", "-3s", "2.5x"), and its unit ("%",
  /// "s", "x" or "").
  final String text;
  final String unit;

  /// The value for part [i]: its own when the talent has one per part;
  /// for "+20/35 Bloodlust / Self Attack Speed" (allies / the hero) the
  /// last one on a "self" part; else the first.
  num valueFor(int i) {
    if (values.length == parts.length) return values[i];
    if (values.length > 1 && parts[i].split(' ').contains('self')) return values.last;
    return values.first;
  }
}

/// Reads a talent about the ability [abilityName], in the ways talents are
/// worded, or null when it's about something else:
/// "-0.1s Chemical Rage Base Attack Time", "+10/1% Fiery Soul Per Stack",
/// "Moonlight Shadow gives +20% Evasion", "-0.15s BAT during Insatiable Hunger".
_TalentAbout? _talentAbout(String talent, String abilityName) {
  final name = RegExp.escape(abilityName.toLowerCase());
  final t = talent.trim().toLowerCase();
  const number = r'([+-]?\d+(?:\.\d+)?(?:/[+-]?\d+(?:\.\d+)?)*)(%|s|x)?';
  final m = RegExp('^$number $name (.+)\$').firstMatch(t) ??
      RegExp('^$name (?:gives|grants|provides) $number (.+)\$').firstMatch(t) ??
      RegExp('^$number (.+) during $name\$').firstMatch(t);
  if (m == null) return null;
  final values = [for (final v in m[1]!.split('/')) num.parse(v)];
  final parts = [for (final p in m[3]!.split('/')) p.trim()]..removeWhere((p) => p.isEmpty);
  return parts.isEmpty ? null : _TalentAbout(values, m[2] == '%', parts, text: '${m[1]}${m[2] ?? ''}', unit: m[2] ?? '');
}

/// One learned talent's change to an ability card.
class AbilityTalentChange {
  const AbilityTalentChange(this.talent, this.target, this.text);
  final Talent talent;

  /// What it changes on the card: an attribute label as shown ("Damage"),
  /// "cooldown", "mana", or null when it has no number there ("+1 Multishot
  /// Arrow Per Wave").
  final String? target;

  /// The change as the talent writes it: "+40", "-3s", "-50%", "2.5x".
  final String text;
}

/// What [talents] say about ability [a], matched to its values by words:
/// "+40 Counter Helix Damage" -> "damage", "-3s Blade Fury Cooldown" ->
/// cooldown, "+70 Berserker's Call AoE" -> "radius", "+125 Blink Cast
/// Range" -> "cast range" (a value the card hides until a talent changes
/// it). Targets are lowercase labels of [AbilityData.values].
List<AbilityTalentChange> talentChanges(AbilityData a, Iterable<Talent> talents) {
  final labels = a.values.keys;
  final out = <AbilityTalentChange>[];
  for (final t in talents) {
    final m = _talentAbout(t.name, a.name);
    if (m == null) continue;
    for (final part in m.parts) {
      var words = _words(part);
      String? target;
      if (words.contains('cooldown')) {
        target = 'cooldown';
      } else if (words.containsAll({'mana', 'cost'}) && words.length == 2) {
        target = 'mana';
      } else {
        if (words.contains('aoe')) words = {...words}..remove('aoe')..add('radius');
        // The row with exactly these words, else the one containing them
        // with the fewest other words.
        var best = 1 << 30;
        for (final label in labels) {
          final lw = _words(label);
          if (!lw.containsAll(words) || words.isEmpty) continue;
          final extra = lw.length - words.length;
          if (extra < best) {
            best = extra;
            target = label;
          }
        }
      }
      // "Damage/Heal" can name the same "heal/damage" value twice.
      if (target != null && out.any((c) => c.talent == t && c.target == target)) continue;
      out.add(AbilityTalentChange(t, target, m.text));
    }
    if (m.parts.isEmpty) out.add(AbilityTalentChange(t, null, m.text));
  }
  return out;
}

/// Whether talent [t] is about ability [a] at all.
bool talentIsAbout(Talent t, AbilityData a) => _talentAbout(t.name, a.name) != null;

/// Words of a label, compared loosely: "Bonus HP Regen", "Regeneration"
/// and "health regen" share "regen"; "BAT" is base attack time.
Set<String> _words(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\bbat\b'), 'base attack time')
    .replaceAll(RegExp(r'\bcd\b'), 'cooldown')
    .replaceAll(RegExp(r'\bhp\b'), 'health')
    .replaceAll('regeneration', 'regen')
    .replaceAll(RegExp(r'move ?speed|movement speed|movespeed'), 'movespeed')
    .split(RegExp(r'[^a-z]+'))
    .where((w) => w.isNotEmpty && !const {'bonus', 'max', 'self', 'the'}.contains(w))
    .toSet();

/// Whether a talent's [part] names the data [label]: all its words are in
/// the label ("armor per stack" names "roar armor bonus per stack").
bool _matches(String part, String label) {
  final p = _words(part);
  return p.isNotEmpty && _words(label).containsAll(p);
}

/// A stat a talent can add while its ability is on, though the ability
/// itself doesn't give it ("+100 Shadow Dance Attack Speed"). Damage isn't
/// one: "+12% Bodyguard Damage" means more of a bonus Tome doesn't have.
StatMod? _extraStat(String part, num value, bool percent) {
  final w = _words(part);
  bool isJust(String label) => w.length == _words(label).length && w.containsAll(_words(label));
  if (isJust('attack speed')) return StatMod(StatOp.add, value, stat: 'attack_speed');
  if (isJust('armor')) return StatMod(StatOp.add, value, stat: 'armor');
  if (isJust('health regen') || isJust('regen')) return StatMod(StatOp.add, value, stat: 'health_regen');
  if (isJust('mana regen')) return StatMod(StatOp.add, value, stat: 'mana_regen');
  if (isJust('base attack time')) return StatMod(StatOp.add, value, stat: 'bat');
  if (isJust('movespeed')) {
    return percent ? StatMod(StatOp.movePercent, value) : StatMod(StatOp.add, value, stat: 'move_speed');
  }
  if (!percent) return null;
  if (isJust('evasion')) return StatMod(StatOp.add, value, stat: 'evasion');
  if (isJust('status resistance')) return StatMod(StatOp.add, value, stat: 'status_resistance');
  if (isJust('magic resistance')) return StatMod(StatOp.add, value, stat: 'magic_resistance');
  if (isJust('lifesteal')) return StatMod(StatOp.add, value, stat: 'lifesteal');
  return null;
}

/// What a picked talent does to buff [b] of ability [a]: amounts added to
/// effects (by index), and stats it adds on its own.
({Map<int, num> effects, List<StatMod> extra, bool maxStacks}) _talentEffect(Talent t, AbilityData a, AbilityBuff b) {
  final effects = <int, num>{};
  final extra = <StatMod>[];
  var maxStacks = false;
  final m = _talentAbout(t.name, a.name);
  if (m == null) return (effects: effects, extra: extra, maxStacks: false);
  // "+10/1% Fiery Soul Per Stack": one value per effect, in order.
  if (m.values.length > 1 && m.parts.length == 1 && _words(m.parts.single).difference({'per', 'stack'}).isEmpty) {
    for (var i = 0; i < m.values.length && i < b.effects.length; i++) {
      effects[i] = m.values[i];
    }
    return (effects: effects, extra: extra, maxStacks: false);
  }
  for (final (i, part) in m.parts.indexed) {
    final value = m.valueFor(i);
    final hit = b.effects.indexWhere((e) => _matches(part, e.label));
    if (hit >= 0) {
      effects[hit] = (effects[hit] ?? 0) + value;
    } else if (b.maxStacks != null && _matches(part, b.maxStacks!)) {
      maxStacks = true;
    } else if (_extraStat(part, value, m.percent) case final s?) {
      extra.add(s);
    }
  }
  return (effects: effects, extra: extra, maxStacks: maxStacks);
}

/// The stat changes of buff [b] (ability [a]) at ability [level], times
/// [stacks] for stacking buffs, with the picked [talents] that improve it
/// (only those reached by [heroLevel]).
List<StatMod> buffMods(AbilityData a, AbilityBuff b,
    {required int level, int stacks = 1, Iterable<Talent> talents = const [], int heroLevel = 30}) {
  final added = <int, num>{};
  final extra = <StatMod>[];
  for (final t in talents) {
    if (t.heroLevel > heroLevel) continue;
    final effect = _talentEffect(t, a, b);
    effect.effects.forEach((i, v) => added[i] = (added[i] ?? 0) + v);
    extra.addAll(effect.extra);
  }
  final mods = <StatMod>[];
  for (final (i, e) in b.effects.indexed) {
    final v = buffValue(a, e.label, level);
    if (v == null) continue;
    var value = (v.value + (added[i] ?? 0)) * e.scale;
    if (b.kind == BuffKind.stacks) value *= stacks;
    if (value == 0) continue;
    final op = switch ((e.op, e.stat, v.percent)) {
      (StatOp.add, 'move_speed', true) => StatOp.movePercent,
      (StatOp.add, 'damage', true) => StatOp.baseDamagePercent,
      _ => e.op,
    };
    mods.add(StatMod(op, value, stat: op == StatOp.add ? e.stat : ''));
  }
  // Stacking buffs with no stacks give nothing, talents included.
  if (b.kind != BuffKind.stacks || stacks > 0) mods.addAll(extra);
  return mods;
}

/// Whether talent [t] changes what one of [hero]'s ability buffs gives.
bool talentImprovesBuff(Talent t, HeroData hero, GameData data) => improvedBuff(t, hero, data) != null;

/// The ability buff talent [t] improves, or null.
AbilityBuff? improvedBuff(Talent t, HeroData hero, GameData data) {
  for (final key in hero.abilityKeys) {
    final b = abilityBuffByKey[key];
    final a = data.abilities[key];
    if (b == null || a == null) continue;
    final e = _talentEffect(t, a, b);
    if (e.effects.isNotEmpty || e.extra.isNotEmpty || e.maxStacks) return b;
  }
  return null;
}
