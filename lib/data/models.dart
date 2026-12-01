// Data models for Tome, parsed from the dotaconstants JSON files.
// Pure Dart (no Flutter imports) so it can run in a background isolate
// and in plain unit tests.

import 'patch_notes.dart';

export 'patch_notes.dart';

/// What a page shows: a hero, item or ability, two heroes compared, pro
/// matches (key: '' for all tournaments, or one league's id) or one pro
/// match (key: its match id).
enum EntryKind { hero, item, ability, compare, pro, match }

/// Identifies one hero, item or ability by its dotaconstants key, or two
/// heroes to compare ("axe|sven", see [EntryRef.compare]).
class EntryRef {
  const EntryRef(this.kind, this.key);

  /// Heroes [a] and [b] side by side.
  EntryRef.compare(String a, String b) : this(EntryKind.compare, '$a|$b');

  final EntryKind kind;
  final String key;

  /// The two hero keys of a comparison.
  (String, String) get compared {
    final i = key.indexOf('|');
    return i < 0 ? (key, key) : (key.substring(0, i), key.substring(i + 1));
  }

  @override
  bool operator ==(Object other) =>
      other is EntryRef && other.kind == kind && other.key == key;

  @override
  int get hashCode => Object.hash(kind, key);
}

const _cdnBase = 'https://cdn.cloudflare.steamstatic.com';

/// Turns a dotaconstants image path into a full CDN URL.
String? cdnUrl(String? path) {
  if (path == null || path.isEmpty) return null;
  return path.startsWith('http') ? path : '$_cdnBase$path';
}

/// dotaconstants mixes strings, numbers, lists and booleans for the same
/// field. This flattens any of them into a list of strings.
List<String> asStringList(Object? v) {
  if (v == null || v is bool) return const [];
  if (v is List) {
    return v.where((e) => e != null && e is! bool).map((e) => '$e').toList();
  }
  final s = '$v'.trim();
  return s.isEmpty ? const [] : [s];
}

/// "25 / 30 / 35" style display of a per-level value, or null if empty.
String? joinLevels(Object? v) {
  final l = asStringList(v);
  if (l.isEmpty) return null;
  // Collapse "0 / 0 / 0" and identical values to one value.
  if (l.toSet().length == 1) return l.first;
  return l.join(' / ');
}

String _titleCase(String s) {
  final cleaned = s.replaceAll(':', '').replaceAll('_', ' ').trim().toLowerCase();
  if (cleaned.isEmpty) return cleaned;
  return cleaned
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join(' ');
}

class LabelValue {
  const LabelValue(this.label, this.value, {this.bonus});
  final String label;
  final String value;

  /// The game's green number after [value] ("+15"), for stats it splits
  /// into base and bonus; null when there is none.
  final String? bonus;
}

// ---------------------------------------------------------------- Abilities

class AbilityData {
  AbilityData({
    required this.key,
    required this.name,
    this.description,
    this.lore,
    this.img,
    this.damageType,
    this.piercesSpellImmunity,
    this.dispellable,
    this.cooldown,
    this.manaCost,
    this.healthCost,
    this.behavior = const [],
    this.targetTeam,
    this.attribs = const [],
    this.values = const {},
    this.isInnate = false,
    this.heroKey,
  });

  final String key;
  final String name;
  final String? description;
  final String? lore;
  final String? img;
  final String? damageType;
  final String? piercesSpellImmunity; // "Yes", "No", or a note
  final String? dispellable;
  final String? cooldown;
  final String? manaCost;

  /// Health it costs: "75/100/125/150", "2% of max", "7%/s", or a note
  /// ("same as damage dealt"). See [_healthCostOf].
  final String? healthCost;
  final List<String> behavior;
  final String? targetTeam;
  final List<LabelValue> attribs;

  /// Every value by lowercase label without the colon ("base attack time"
  /// -> ["1.2", "1.1", "1"]), including the internal ones [attribs] hides.
  /// When a label repeats, the non-zero one wins. For ability buffs.
  final Map<String, List<String>> values;
  final bool isInnate;

  /// Set by the repository for abilities that belong to a hero.
  String? heroKey;

  /// The hero's Scepter and/or Shard upgrade when it changes (or grants)
  /// this ability.
  List<AghsUpgrade> aghs = const [];

  /// Health costs the data has no value for: only the description says so.
  static const _healthCostNotes = {
    'centaur_double_edge': 'same as damage dealt',
  };

  /// The health an ability costs, from one of its values ("HEALTH COST",
  /// "HP COST", "MAX HEALTH COST", "CURRENT HP SELF DAMAGE", "HP PER SECOND
  /// COST/DAMAGE"), like "75/100/125/150", "2% of max" or "7%/s". Null for
  /// other values and for zeros (Berserker's Blood's unused activation).
  static String? _healthCostOf(Map a) {
    final key = '${a['key']}'.toLowerCase();
    if (!RegExp(r'health_?cost|hp_cost').hasMatch(key)) return null;
    final v = asStringList(a['value']);
    if (v.isEmpty || v.every((s) => num.tryParse(s.replaceAll('%', '')) == 0)) return null;
    // Life Break's generated 0.32 is the tooltip's 32%; the tooltip wins.
    final header = '${a['header'] ?? ''}'.toUpperCase();
    var text = v.join('/');
    if (header.contains('MAX')) text += ' of max';
    if (header.contains('CURRENT')) text += ' of current';
    if (key.contains('per_second') || header.contains('PER SECOND')) text += '/s';
    return text;
  }

  static AbilityData? fromJson(String key, Map<String, dynamic> j) {
    final name = j['dname'];
    if (name is! String || name.isEmpty) return null;

    final attribs = <LabelValue>[];
    final values = <String, List<String>>{};
    String? healthCost;
    var healthCostShown = false; // from a value the card shows, not a generated one
    for (final a in (j['attrib'] as List? ?? const [])) {
      if (a is! Map) continue;
      final h = a['header'];
      if (h is String && h.isNotEmpty) {
        final label = h.replaceAll(':', '').trim().toLowerCase();
        final v = asStringList(a['value']);
        final zero = v.every((s) => num.tryParse(s.replaceAll('%', '')) == 0);
        if (v.isNotEmpty && (!values.containsKey(label) || !zero)) values[label] = v;
      }
      final cost = _healthCostOf(a);
      if (cost != null) {
        final shown = a['generated'] != true;
        if (healthCost == null || (shown && !healthCostShown)) {
          healthCost = cost;
          healthCostShown = shown;
        }
        continue; // a pill next to the mana cost, not a row
      }
      if (a['generated'] == true) continue; // internal values, mostly zeros
      final header = a['header'];
      final value = joinLevels(a['value']);
      if (header is! String || header.isEmpty || value == null) continue;
      attribs.add(LabelValue(_titleCase(header), value));
    }

    return AbilityData(
      key: key,
      name: name,
      description: j['desc'] as String?,
      lore: j['lore'] as String?,
      img: cdnUrl(j['img'] as String?),
      damageType: asStringList(j['dmg_type']).join(', ').nullIfEmpty,
      piercesSpellImmunity: asStringList(j['bkbpierce']).join(', ').nullIfEmpty,
      dispellable: asStringList(j['dispellable']).join(', ').nullIfEmpty,
      cooldown: joinLevels(j['cd']),
      manaCost: joinLevels(j['mc']),
      healthCost: healthCost ?? _healthCostNotes[key],
      behavior: asStringList(j['behavior']),
      targetTeam: asStringList(j['target_team']).join(', ').nullIfEmpty,
      attribs: attribs,
      values: values,
      isInnate: j['is_innate'] == true,
    );
  }
}

// ------------------------------------------------------------------- Heroes

/// How a [StatMod] changes a hero's stats.
enum StatOp {
  /// Adds [StatMod.value] to [StatMod.stat] (green, like a talent). Magic
  /// resistance, evasion and status resistance stack multiplicatively.
  add,

  /// Movement speed +value%, after flat bonuses.
  movePercent,

  /// Green damage of value% of the white (base) damage.
  baseDamagePercent,

  /// Base attack time becomes value (the lowest wins).
  setBat,

  /// Attack range becomes value (the highest wins).
  setAttackRange,

  /// Health regen of value% of max health per second.
  maxHealthRegenPercent,

  /// Mana regen of value% of max mana per second.
  maxManaRegenPercent,

  /// Health regen of value% of Strength.
  strengthRegenPercent,

  /// Green Agility of value% of the Agility from levelling.
  baseAgilityPercent,

  /// Max health, max mana, attack speed and Intelligence changed by
  /// value% of their total, and base attack time by value% (neutral
  /// enchantments: Hulking, Wise, Titanic, Crude, Manic).
  healthPercent,
  manaPercent,
  attackSpeedPercent,
  intelligencePercent,
  batPercent,
}

/// One change to a hero's stats, from an ability buff (see ability_buffs.dart).
class StatMod {
  const StatMod(this.op, this.value, {this.stat = ''});
  final StatOp op;
  final num value;

  /// For [StatOp.add]: health, health_regen, mana, mana_regen, armor,
  /// damage, attack_speed, move_speed, attack_range, magic_resistance,
  /// evasion, status_resistance, lifesteal, night_vision, bat, str, agi,
  /// int.
  final String stat;

  @override
  String toString() => 'StatMod($op, $stat, $value)';
}

class Talent {
  Talent(this.level, this.name) : bonus = talentBonus(name);
  final int level; // 1..4 -> hero level 10, 15, 20, 25
  final String name;

  /// What it adds to the hero's stats (keys as in [HeroData.numbersAt],
  /// plus "all" for all attributes); empty for talents that change an
  /// ability, which is most of them.
  final Map<String, num> bonus;

  /// The hero level it unlocks at.
  int get heroLevel => 5 + level * 5;
}

/// The stat bonus of a plain stat talent ("+200 Health", "+15 Strength",
/// "+10% Magic Resistance"); empty for anything else.
Map<String, num> talentBonus(String name) {
  final m = RegExp(r'^\+(\d+(?:\.\d+)?)(%?) ([A-Za-z ]+)$').firstMatch(name.trim());
  if (m == null) return const {};
  final value = num.parse(m[1]!);
  final percent = m[2] == '%';
  final key = switch (m[3]!.toLowerCase()) {
    'health' || 'max health' || 'hp' => 'health',
    'health regen' || 'hp regen' => 'health_regen',
    'mana' || 'max mana' => 'mana',
    'mana regen' => 'mana_regen',
    'armor' => 'armor',
    'strength' => 'str',
    'agility' => 'agi',
    'intelligence' => 'int',
    'all attributes' || 'all stats' => 'all',
    // Base damage is the game's white number: things that scale with base
    // damage (Enchant Totem, illusions) scale with it too.
    'base damage' => 'base_damage',
    'damage' || 'attack damage' => 'damage',
    'attack speed' => 'attack_speed',
    'movement speed' || 'move speed' => 'move_speed',
    'attack range' => 'attack_range',
    'magic resistance' => 'magic_resistance',
    _ => null,
  };
  if (key == null) return const {};
  // Only magic resistance is a percentage; "+10% Movement Speed" isn't flat.
  if (percent != (key == 'magic_resistance')) return const {};
  return {key: value};
}

enum AghsKind {
  scepter('Aghanim\'s Scepter', 'ultimate_scepter'),
  shard('Aghanim\'s Shard', 'aghanims_shard');

  const AghsKind(this.label, this.itemKey);
  final String label;

  /// The item in items.json, for its icon.
  final String itemKey;
}

/// What a hero gets from Aghanim's Scepter or Shard, from aghs_desc.json.
class AghsUpgrade {
  AghsUpgrade({
    required this.kind,
    required this.description,
    required this.skillName,
    required this.newSkill,
  });

  final AghsKind kind;
  final String description;

  /// The ability it upgrades, or the new ability it grants.
  final String skillName;

  /// True when it grants a new ability rather than upgrading one.
  final bool newSkill;

  /// The matching ability in this data, when one was found by name.
  String? abilityKey;

  /// Reads one hero's entry. Null when the hero has no such upgrade.
  static AghsUpgrade? fromJson(Map j, AghsKind kind) {
    final p = kind == AghsKind.scepter ? 'scepter' : 'shard';
    final desc = j['${p}_desc'];
    if (j['has_$p'] != true || desc is! String || desc.trim().isEmpty) return null;
    return AghsUpgrade(
      kind: kind,
      description: desc.trim(),
      skillName: (j['${p}_skill_name'] as String?)?.trim() ?? '',
      newSkill: j['${p}_new_skill'] == true,
    );
  }
}

class HeroData {
  HeroData({
    required this.key,
    required this.id,
    required this.name,
    required this.primaryAttr,
    required this.attackType,
    required this.roles,
    required this.aliases,
    required this.img,
    required this.icon,
    required this.attributes,
    this.base = const {},
    this.abilityKeys = const [],
    this.talents = const [],
  });

  final String key; // e.g. "antimage"
  final int id;
  final String name; // e.g. "Anti-Mage"
  final String primaryAttr; // str, agi, int, all
  final String attackType; // Melee, Ranged
  final List<String> roles;
  final List<String> aliases;
  final String? img;
  final String? icon;

  /// (base, gain) for strength, agility, intelligence.
  final Map<String, (num, num)> attributes;

  /// The hero's numbers from dotaconstants (base_health, attack_range...).
  final Map<String, num> base;

  /// Level 1 health, mana, their regen and armor from Valve's datafeed
  /// (hero_feed.dart), which [statsAt] builds on; empty without it.
  Map<String, num> levelOne = const {};

  static const maxLevel = 30;

  List<String> abilityKeys;
  List<Talent> talents;

  /// Current abilities the hero's ability list leaves out: its summons'
  /// (Spirit Bear's Demolish), souvenirs (Ringmaster), and ones its
  /// Aghanim's upgrades grant or name. See [GameData.fromRaw].
  List<String> otherAbilityKeys = [];

  /// Role -> level 1 to 3, strongest first ("Support": 2, "Carry": 1), from
  /// Valve's hero datafeed (see hero_feed.dart). Empty without it; [roles]
  /// still lists the roles then.
  Map<String, int> roleLevels = const {};

  /// 1 (easy) to 3 (hard), from the same datafeed; null without it.
  int? complexity;

  /// The hero's place in the order heroes were added to Dota 2 (Anti-Mage
  /// 1, Arc Warden 111), shown next to the name on dota2.com.
  int? releaseOrder;

  /// Scepter first, then Shard; only the ones the hero has.
  List<AghsUpgrade> aghs = const [];

  /// Strength, agility or intelligence at [level], from levelling alone.
  num attributeAt(String attr, int level) {
    final (b, gain) = attributes[attr] ?? (0, 0);
    return b + gain * (level - 1);
  }

  /// The stats at level 1.
  List<LabelValue> get stats => statsAt(1);

  /// The stats at [level] (1 to [maxLevel]), from attributes gained by
  /// levelling: talents, items and abilities aren't counted. Each point of
  /// Strength gives 20 health and 0.1 health regen, Agility 1/6 armor and
  /// 1 attack speed, Intelligence 12 mana and 0.05 mana regen (checked
  /// against Valve's level 1 numbers for every hero). Attack damage gets 1
  /// per point of the primary attribute, or 0.45 per point of each for
  /// Universal heroes (since 7.38).
  List<LabelValue> statsAt(int level, {Iterable<Talent> talents = const [], Iterable<StatMod> mods = const []}) {
    final v = numbersAt(level, talents: talents, mods: mods);
    num n(String k) => v[k] ?? 0;
    String fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
    // Regen: up to 2 decimals, no trailing zeros (0.95, 3.1, 4).
    String fmt1(num v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    // Percentages: up to 1 decimal (25%, 51.3%).
    String pct(num v) => '${v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')}%';

    return [
      LabelValue('Health', '${n('health').round()} (+${fmt1(n('health_regen'))}/s)'),
      LabelValue('Mana', '${n('mana').round()} (+${fmt1(n('mana_regen'))}/s)'),
      // White base, green bonus, as in the game: "56–60 +15".
      LabelValue(
        'Attack',
        '${(n('damage_min') - n('damage_bonus')).floor()}–${(n('damage_max') - n('damage_bonus')).floor()}',
        bonus: n('damage_bonus').floor() > 0 ? '+${n('damage_bonus').floor()}' : null,
      ),
      LabelValue('Attack range', fmt(n('attack_range'))),
      if (v.containsKey('attacks_per_second'))
        LabelValue('Attack speed', '${n('attack_speed').round()} (${n('attacks_per_second').toStringAsFixed(2)} attacks/s)'),
      LabelValue('Base attack time', fmt(n('bat'))),
      LabelValue('Attack point', fmt(n('attack_point'))),
      if (n('projectile_speed') > 0) LabelValue('Projectile speed', fmt(n('projectile_speed'))),
      LabelValue('Move speed', '${n('move_speed').round()}'),
      LabelValue(
        'Armor',
        (n('armor') - n('armor_bonus')).toStringAsFixed(1),
        bonus: n('armor_bonus') >= 0.05 ? '+${n('armor_bonus').toStringAsFixed(1)}' : null,
      ),
      LabelValue('Magic resistance', pct(n('magic_resistance'))),
      // Only when an ability gives them.
      if (n('evasion') > 0) LabelValue('Evasion', pct(n('evasion'))),
      if (n('status_resistance') > 0) LabelValue('Status resistance', pct(n('status_resistance'))),
      if (n('lifesteal') > 0) LabelValue('Lifesteal', pct(n('lifesteal'))),
      LabelValue('Vision', '${fmt(n('day_vision'))} day / ${fmt(n('night_vision'))} night'),
      if (v.containsKey('turn_rate')) LabelValue('Turn rate', fmt(n('turn_rate'))),
    ];
  }

  /// The numbers behind [statsAt], by name (health, health_regen, mana,
  /// mana_regen, damage_min, damage_max, attack_speed, attacks_per_second,
  /// bat, attack_range, attack_point, projectile_speed, move_speed, armor,
  /// magic_resistance, day_vision, night_vision, turn_rate, str, agi, int).
  /// For comparing heroes.
  Map<String, num> numbersAt(int level, {Iterable<Talent> talents = const [], Iterable<StatMod> mods = const []}) {
    num n(String k) => base[k] ?? 0;
    // Flat bonuses: stat talents picked and reached by [level] (10, 15,
    // 20, 25), and ability buffs ([mods] with StatOp.add).
    final bonus = <String, num>{};
    void add(String k, num v) => bonus[k] = (bonus[k] ?? 0) + v;
    for (final t in talents) {
      if (t.heroLevel > level) continue;
      t.bonus.forEach(add);
    }
    num? setBat, setRange;
    final pct = <StatOp, num>{};
    final multiplicative = <String, List<num>>{}; // percentages that stack multiplicatively
    for (final m in mods) {
      switch (m.op) {
        case StatOp.add when const {'magic_resistance', 'evasion', 'status_resistance'}.contains(m.stat):
          multiplicative.putIfAbsent(m.stat, () => []).add(m.value);
        case StatOp.add:
          add(m.stat, m.value);
        case StatOp.setBat:
          setBat = setBat == null ? m.value : (m.value < setBat ? m.value : setBat);
        case StatOp.setAttackRange:
          setRange = setRange == null ? m.value : (m.value > setRange ? m.value : setRange);
        default:
          pct[m.op] = (pct[m.op] ?? 0) + m.value;
      }
    }
    num b(String k) => bonus[k] ?? 0;
    num p(StatOp op) => pct[op] ?? 0;
    // Talents' magic resistance stacks multiplicatively too.
    if (b('magic_resistance') != 0) multiplicative.putIfAbsent('magic_resistance', () => []).add(b('magic_resistance'));

    final strBase = attributeAt('str', level), agiBase = attributeAt('agi', level), intBase = attributeAt('int', level);
    final str = strBase + b('str') + b('all');
    final agi = agiBase + b('agi') + b('all') + agiBase * p(StatOp.baseAgilityPercent) / 100;
    final intelFlat = intBase + b('int') + b('all');
    final intel = intelFlat + intelFlat * p(StatOp.intelligencePercent) / 100;
    // Level 1 from Valve when there, else from the same formulas; then
    // what each attribute point gained since level 1 adds.
    final str1 = attributeAt('str', 1), agi1 = attributeAt('agi', 1), int1 = attributeAt('int', 1);
    num one(String k, num computed) => levelOne[k] ?? computed;
    final health = (one('health', n('base_health') + 20 * str1) + 20 * (str - str1) + b('health')) *
        (1 + p(StatOp.healthPercent) / 100);
    final mana = (one('mana', n('base_mana') + 12 * int1) + 12 * (intel - int1) + b('mana')) *
        (1 + p(StatOp.manaPercent) / 100);
    final healthRegen = one('health_regen', n('base_health_regen') + 0.1 * str1) +
        0.1 * (str - str1) +
        b('health_regen') +
        health * p(StatOp.maxHealthRegenPercent) / 100 +
        str * p(StatOp.strengthRegenPercent) / 100;
    final manaRegen = one('mana_regen', n('base_mana_regen') + 0.05 * int1) +
        0.05 * (intel - int1) +
        b('mana_regen') +
        mana * p(StatOp.maxManaRegenPercent) / 100;
    final armor = one('armor', n('base_armor') + agi1 / 6) + (agi - agi1) / 6 + b('armor');
    // The game splits damage, armor and attributes into a white base and a
    // green bonus: base is from levelling (and "Base Damage" talents),
    // bonus from talents and abilities, including what bonus attributes add.
    num attrDamage(num s, num a, num i) => switch (primaryAttr) {
          'str' => s,
          'agi' => a,
          'int' => i,
          _ => 0.45 * (s + a + i),
        };
    final damageBase = attrDamage(strBase, agiBase, intBase) + b('base_damage');
    // Percent-of-base-damage buffs (God's Strength) use the average white damage.
    final whiteAverage = (n('base_attack_min') + n('base_attack_max')) / 2 + damageBase;
    final damageGreen = attrDamage(str, agi, intel) -
        attrDamage(strBase, agiBase, intBase) +
        b('damage') +
        whiteAverage * p(StatOp.baseDamagePercent) / 100;
    final damageBonus = damageBase + damageGreen;
    final armorGreen = (agi - agiBase) / 6 + b('armor');
    // dotaconstants' "base_attack_time" is the base attack speed.
    final attackSpeed = (n('base_attack_time') + agi + b('attack_speed')) * (1 + p(StatOp.attackSpeedPercent) / 100);
    // Set by an ability (Chemical Rage), then lowered by talents and
    // enchantments (Crude: -7%).
    final bat = (setBat ?? n('attack_rate')) * (1 + p(StatOp.batPercent) / 100) + b('bat');
    num stack(num base, List<num>? extra) {
      var remaining = 100 - base;
      for (final e in extra ?? const <num>[]) {
        remaining *= (100 - e) / 100;
      }
      return 100 - remaining;
    }

    // Movement speed: flat first, then percentages; the game caps it at 550.
    final moveSpeed = ((n('move_speed') + b('move_speed')) * (1 + p(StatOp.movePercent) / 100)).clamp(0, 550);

    return {
      'str': str,
      'agi': agi,
      'int': intel,
      // The green parts of str/agi/int, damage_min/max and armor.
      'str_bonus': str - strBase,
      'agi_bonus': agi - agiBase,
      'int_bonus': intel - intBase,
      'damage_bonus': damageGreen,
      'armor_bonus': armorGreen,
      'health': health,
      'health_regen': healthRegen,
      'mana': mana,
      'mana_regen': manaRegen,
      'damage_min': n('base_attack_min') + damageBonus,
      'damage_max': n('base_attack_max') + damageBonus,
      'attack_speed': attackSpeed,
      if (bat > 0) 'attacks_per_second': attackSpeed / 100 / bat,
      'bat': bat,
      'attack_range': (setRange ?? n('attack_range')) + b('attack_range'),
      'attack_point': n('attack_point'),
      'projectile_speed': n('projectile_speed'),
      'move_speed': moveSpeed,
      'armor': armor,
      'magic_resistance': stack(n('base_mr'), multiplicative['magic_resistance']),
      'evasion': stack(0, multiplicative['evasion']),
      'status_resistance': stack(0, multiplicative['status_resistance']),
      'lifesteal': b('lifesteal'),
      'day_vision': n('day_vision'),
      'night_vision': n('night_vision') + b('night_vision'),
      if (base['turn_rate'] != null) 'turn_rate': n('turn_rate'),
    };
  }

  String get primaryAttrName => switch (primaryAttr) {
        'str' => 'Strength',
        'agi' => 'Agility',
        'int' => 'Intelligence',
        _ => 'Universal',
      };

  static HeroData? fromJson(Map<String, dynamic> j) {
    final npc = j['name'];
    final name = j['localized_name'];
    if (npc is! String || name is! String) return null;

    num n(String k) => (j[k] as num?) ?? 0;

    return HeroData(
      key: npc.replaceFirst('npc_dota_hero_', ''),
      id: (j['id'] as num?)?.toInt() ?? 0,
      name: name,
      primaryAttr: (j['primary_attr'] as String?) ?? 'all',
      attackType: (j['attack_type'] as String?) ?? '',
      roles: asStringList(j['roles']),
      aliases: asStringList(j['aliases']),
      img: cdnUrl(j['img'] as String?),
      icon: cdnUrl(j['icon'] as String?),
      base: {
        for (final MapEntry(:key, :value) in j.entries)
          if (value is num) key: value,
      },
      attributes: {
        'str': (n('base_str'), n('str_gain')),
        'agi': (n('base_agi'), n('agi_gain')),
        'int': (n('base_int'), n('int_gain')),
      },
    );
  }
}

// -------------------------------------------------------------------- Items

/// One of an item's bonus lines ("+ {value} Strength" = 10), for counting
/// it in a hero's stats (item_bonuses.dart).
class ItemBonus {
  const ItemBonus(this.label, this.values, {this.minus = false, this.percent = false, this.text = ''});

  /// Lowercase, without the value, sign and "%": "strength", "movement
  /// speed", "attack range (melee only)", "secondary stats".
  final String label;

  /// One per item level; most items have one.
  final List<num> values;

  /// Shown as "- {value}" (Shako's "- 400 Max Mana").
  final bool minus;
  final bool percent;

  /// As the item page shows it: "+ 10 Strength".
  final String text;

  /// The first level's value with its sign: the data writes some negatives
  /// as "- {value}" = 400 and others as "- {value}" = -30.
  num get value => valueAt(1);

  /// The value at item [level] (1-based; the last one past the end).
  num valueAt(int level) {
    final v = values.isEmpty ? 0 : values[(level - 1).clamp(0, values.length - 1)];
    return minus && v > 0 ? -v : v;
  }

  static ItemBonus? parse(String display, Object? value) {
    if (!display.contains('{value}')) return null;
    final values = [
      // A list per level, or one string like "-30 / -60".
      for (final s in asStringList(value))
        for (final part in s.split('/'))
          ?num.tryParse(part.replaceAll('%', '').trim()),
    ];
    if (values.isEmpty) return null;
    final label = display
        .replaceAll('{value}', ' ')
        .replaceAll('%', ' ')
        .replaceAll(':', ' ')
        .replaceAll(RegExp(r'^\s*[+-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    return ItemBonus(label, values,
        minus: display.trimLeft().startsWith('-'),
        percent: display.contains('{value}%'),
        text: display.replaceAll('{value}', joinLevels(value) ?? '').trim());
  }
}

class ItemEffect {
  const ItemEffect(this.type, this.title, this.description);
  final String type; // active, passive, toggle, use, upgrade
  final String title;
  final String description;
}

class ItemData {
  ItemData({
    required this.key,
    required this.name,
    required this.cost,
    required this.quality,
    this.id = 0,
    this.img,
    this.lore,
    this.notes,
    this.cooldown,
    this.manaCost,
    this.healthCost,
    this.effects = const [],
    this.bonuses = const [],
    this.bonusValues = const [],
    this.components = const [],
  });

  final String key;
  final String name;
  final int cost;
  final String? quality;

  /// The game's item number, as match data names items (item_0: 1 = Blink Dagger).
  final int id;
  final String? img;
  final String? lore;
  final String? notes;
  final String? cooldown;
  final String? manaCost;

  /// Health spent to use it (Blood Grenade, Soul Ring): the data's `hc`.
  final String? healthCost;
  final List<ItemEffect> effects;
  final List<String> bonuses; // "+ 10 Strength"

  /// The same lines as numbers, for the hero page's items.
  final List<ItemBonus> bonusValues;
  final List<String> components; // item keys

  /// Item keys this item builds into. Filled by the repository.
  List<String> usedIn = [];

  /// How many levels its bonus lines have values for (1 for most items;
  /// enchantment tiers, neutral artifact levels, Dagon's 5).
  int get levels => bonusValues.fold(1, (n, b) => b.values.length > n ? b.values.length : n);

  /// For items whose levels are separate items (dagon_3, necronomicon_2,
  /// diffusal_blade_2), the level the key names; else null. Their data
  /// lists every level's values.
  int? get keyLevel {
    if (levels < 2) return null;
    final m = RegExp(r'_(\d)$').firstMatch(key);
    return m == null ? (_hasLevelledSiblings ? 1 : null) : int.parse(m[1]!);
  }

  /// Dagon and Necronomicon level 1 have no "_1" in their keys.
  bool get _hasLevelledSiblings => const {'dagon', 'necronomicon', 'diffusal_blade'}.contains(key);

  bool get isNeutralOrSpecial => cost <= 0;

  static const _hiddenPrefixes = [
    'recipe_',
    'river_painter',
    'mutation_',
    'ofrenda',
  ];

  static ItemData? fromJson(String key, Map<String, dynamic> j) {
    final name = j['dname'];
    if (name is! String || name.isEmpty) return null;
    if (_hiddenPrefixes.any(key.startsWith)) return null;
    if (RegExp(r'^tier\d_token$').hasMatch(key)) return null;

    final effects = <ItemEffect>[];
    for (final a in (j['abilities'] as List? ?? const [])) {
      if (a is! Map) continue;
      effects.add(ItemEffect(
        '${a['type'] ?? ''}',
        '${a['title'] ?? ''}',
        '${a['description'] ?? ''}'.trim(),
      ));
    }

    final bonuses = <String>[];
    final bonusValues = <ItemBonus>[];
    for (final a in (j['attrib'] as List? ?? const [])) {
      if (a is! Map) continue;
      final display = a['display'];
      final value = joinLevels(a['value']);
      if (display is! String || value == null) continue;
      bonuses.add(display.replaceAll('{value}', value).trim());
      if (ItemBonus.parse(display, a['value']) case final b?) bonusValues.add(b);
    }

    final cd = j['cd'];
    final mc = j['mc'];
    final hc = j['hc'];
    return ItemData(
      key: key,
      name: name,
      cost: (j['cost'] as num?)?.toInt() ?? 0,
      quality: j['qual'] as String?,
      id: (j['id'] as num?)?.toInt() ?? 0,
      img: cdnUrl(j['img'] as String?),
      lore: (j['lore'] as String?)?.nullIfEmpty,
      notes: (j['notes'] as String?)?.nullIfEmpty,
      cooldown: cd is num && cd > 0 ? '$cd' : null,
      manaCost: mc is num && mc > 0 ? '$mc' : null,
      healthCost: hc is num && hc > 0 ? '$hc' : null,
      effects: effects,
      bonuses: bonuses,
      bonusValues: bonusValues,
      components: asStringList(j['components']),
    );
  }
}

// ----------------------------------------------------------------- GameData

/// The newest patch name ("7.42") in dotaconstants' patch.json, a list of
/// {name, date, id}. Major patches only: letter patches aren't listed.
String? latestPatch(Object? patchJson) {
  if (patchJson is! List) return null;
  String? best;
  var bestId = -1;
  for (final p in patchJson) {
    if (p is! Map) continue;
    final id = (p['id'] as num?)?.toInt() ?? -1;
    final name = p['name'];
    if (name is String && id > bestId) {
      best = name;
      bestId = id;
    }
  }
  return best;
}

class GameData {
  GameData({
    required this.heroes,
    required this.items,
    required this.abilities,
    this.patch,
    this.patchNotes = const [],
    this.abilityIds = const {},
  });

  final Map<String, HeroData> heroes;
  final Map<String, ItemData> items;
  final Map<String, AbilityData> abilities;

  /// The game patch this data is for, like "7.42". Null if unknown.
  final String? patch;

  /// The last few patches' notes from Valve, newest first (patch_notes.dart).
  final List<PatchNotes> patchNotes;

  /// Ability keys to the game's ability ids (dotaconstants' ability_ids.json).
  final Map<String, int> abilityIds;

  /// What each patch changed for [hero]: its own notes, talents and
  /// abilities, and its units' (Valve lists Spirit Bear as its own entry,
  /// matched here by its abilities' keys).
  List<(PatchNotes, HeroChanges)> heroChanges(HeroData hero) => [
        for (final p in patchNotes)
          if (_merge([
            ?p.heroes[hero.id],
            for (final MapEntry(key: id, value: c) in p.heroes.entries)
              if (heroesById[id] == null &&
                  c.abilities.isNotEmpty &&
                  c.abilities.every((a) => a.abilityKey?.startsWith('${hero.key}_') ?? false))
                c,
          ])
              case final c?)
            (p, c),
      ];

  static HeroChanges? _merge(List<HeroChanges> parts) => switch (parts) {
        [] => null,
        [final one] => one,
        _ => HeroChanges(
            hero: [for (final c in parts) ...c.hero],
            talents: [for (final c in parts) ...c.talents],
            abilities: [for (final c in parts) ...c.abilities],
          ),
      };

  List<(PatchNotes, List<PatchNote>)> itemChanges(ItemData item) => [
        for (final p in patchNotes)
          if (p.items[item.id] case final n?) (p, n),
      ];

  List<(PatchNotes, List<PatchNote>)> abilityChanges(AbilityData ability) => [
        if (abilityIds[ability.key] case final id?)
          for (final p in patchNotes)
            if (p.abilities[id] case final n?) (p, n),
      ];

  /// Heroes and items by the numbers match data uses.
  late final Map<int, HeroData> heroesById = {for (final h in heroes.values) h.id: h};
  late final Map<int, ItemData> itemsById = {
    for (final i in items.values)
      if (i.id > 0) i.id: i,
  };

  /// Every image URL the UI can show, for prefetching.
  Iterable<String> get imageUrls => <String?>[
        for (final h in heroes.values) ...[h.img, h.icon],
        for (final i in items.values) i.img,
        for (final a in abilities.values) a.img,
      ].nonNulls;

  /// Builds everything from the four raw dotaconstants JSON maps.
  factory GameData.fromRaw({
    required Map<String, dynamic> heroesJson,
    required Map<String, dynamic> itemsJson,
    required Map<String, dynamic> abilitiesJson,
    required Map<String, dynamic> heroAbilitiesJson,
    Object? patchJson,
    Object? aghsJson,
    Object? heroStatsJson,
    Object? abilityIdsJson,
    List<Object?> patchNotesJson = const [],
  }) {
    final heroes = <String, HeroData>{};
    for (final v in heroesJson.values) {
      if (v is! Map<String, dynamic>) continue;
      final h = HeroData.fromJson(v);
      if (h != null) heroes[h.key] = h;
    }

    final allAbilities = <String, AbilityData>{};
    abilitiesJson.forEach((k, v) {
      if (v is! Map<String, dynamic>) return;
      final a = AbilityData.fromJson(k, v);
      if (a != null) allAbilities[k] = a;
    });

    // Keep only abilities that belong to a hero, and attach talents.
    final abilities = <String, AbilityData>{};
    heroAbilitiesJson.forEach((npc, v) {
      if (v is! Map) return;
      final hero = heroes[npc.replaceFirst('npc_dota_hero_', '')];
      if (hero == null) return;

      final keys = <String>[];
      final seenNames = <String>{};
      for (final k in asStringList(v['abilities'])) {
        if (k.startsWith('special_bonus') || k == 'generic_hidden') continue;
        if (k.contains('_empty')) continue; // Invoker's placeholder slots
        final a = allAbilities[k];
        if (a == null) continue;
        // Hidden abilities include Aghanim's/Shard skills and Invoker's
        // spells: keep them if they have a description.
        final hasText = (a.description ?? '').trim().isNotEmpty;
        final hidden = a.behavior.contains('Hidden');
        if (hidden && !hasText && !a.isInnate) continue;
        if (!seenNames.add(a.name)) continue; // e.g. Shadowraze x3
        a.heroKey = hero.key;
        abilities[k] = a;
        keys.add(k);
      }
      hero.abilityKeys = keys;

      final talents = <Talent>[];
      for (final t in (v['talents'] as List? ?? const [])) {
        if (t is! Map) continue;
        final name = allAbilities[t['name']]?.name;
        final level = (t['level'] as num?)?.toInt();
        if (name != null && level != null) talents.add(Talent(level, name));
      }
      hero.talents = talents;
    });

    // Aghanim's upgrades: attach each to its hero, and to the ability it
    // names when that ability is one of the hero's (matched by name).
    for (final v in aghsJson is List ? aghsJson : const []) {
      if (v is! Map) continue;
      final hero = heroes[(v['hero_name'] as String? ?? '').replaceFirst('npc_dota_hero_', '')];
      if (hero == null) continue;
      final upgrades = [
        for (final kind in AghsKind.values) ?AghsUpgrade.fromJson(v, kind),
      ];
      for (final u in upgrades) {
        final wanted = u.skillName.toLowerCase();
        for (final k in hero.abilityKeys) {
          final a = abilities[k]!;
          if (wanted.isNotEmpty && a.name.toLowerCase() == wanted) {
            u.abilityKey = k;
            a.aghs = [...a.aghs, u];
            break;
          }
        }
      }
      hero.aghs = upgrades;
    }

    final idToKey = parseAbilityIds(abilityIdsJson);
    final notes = sortPatches([
      for (final j in patchNotesJson) ?PatchNotes.fromJson(j, abilityKeys: idToKey),
    ]);

    // Abilities named after a hero but missing from its list: summons'
    // abilities, Ringmaster's souvenirs, and skills Aghanim's upgrades
    // grant. The data also keeps many removed abilities (Bloodseeker's
    // Blood Mist), so one only counts as current when the hero's
    // Aghanim's text names it or recent patch notes list it under the hero.
    // Under any entry: Valve lists Spirit Bear as its own "hero" (1961);
    // the key's prefix says whose it is.
    final noted = <String>{
      for (final p in notes)
        for (final c in p.heroes.values)
          for (final a in c.abilities) ?a.abilityKey,
    };
    final heroKeys = heroes.keys.toList()..sort((a, b) => b.length.compareTo(a.length)); // longest prefix first
    for (final MapEntry(:key, value: a) in allAbilities.entries) {
      if (abilities.containsKey(key) || key.startsWith('special_bonus')) continue;
      if ((a.description ?? '').trim().isEmpty) continue;
      final hero = heroes[heroKeys.where((h) => key.startsWith('${h}_')).firstOrNull];
      if (hero == null) continue;
      // Shadowraze 2 and 3 are folded into one card on purpose.
      final names = [for (final k in [...hero.abilityKeys, ...hero.otherAbilityKeys]) abilities[k]!.name];
      if (names.contains(a.name)) continue;
      final nameWord = RegExp('\\b${RegExp.escape(a.name)}\\b');
      final named = hero.aghs.any((u) => u.skillName == a.name || nameWord.hasMatch(u.description));
      if (!named && !noted.contains(key)) continue;
      a.heroKey = hero.key;
      abilities[key] = a;
      hero.otherAbilityKeys.add(key);
    }

    final items = <String, ItemData>{};
    itemsJson.forEach((k, v) {
      if (v is! Map<String, dynamic>) return;
      final i = ItemData.fromJson(k, v);
      if (i != null) items[k] = i;
    });
    for (final item in items.values) {
      for (final c in item.components) {
        final comp = items[c];
        if (comp != null && !comp.usedIn.contains(item.key)) {
          comp.usedIn.add(item.key);
        }
      }
    }

    _applyHeroStats(heroes, heroStatsJson);

    return GameData(
      heroes: heroes,
      items: items,
      abilities: abilities,
      patch: latestPatch(patchJson),
      patchNotes: notes,
      abilityIds: {for (final MapEntry(:key, :value) in idToKey.entries) value: key},
    );
  }
}

/// Adds level 1 health, mana, regen and armor, and role levels, from
/// hero_stats.json (Valve's datafeed, keyed by hero id).
void _applyHeroStats(Map<String, HeroData> heroes, Object? json) {
  if (json is! Map) return;
  final roleNames = asStringList(json['roles']);
  final byId = json['heroes'];
  if (byId is! Map) return;

  for (final hero in heroes.values) {
    final h = byId['${hero.id}'];
    if (h is! Map) continue;
    final levels = <String, int>{};
    final r = h['roles'];
    if (r is List) {
      for (var i = 0; i < r.length && i < roleNames.length; i++) {
        final l = r[i];
        if (l is num && l > 0) levels[roleNames[i]] = l.toInt();
      }
    }
    hero.roleLevels = Map.fromEntries(levels.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
    if (h['complexity'] case final num c) hero.complexity = c.toInt();
    if (h['order'] case final num o) hero.releaseOrder = o.toInt();
    hero.levelOne = {
      for (final k in const ['health', 'health_regen', 'mana', 'mana_regen', 'armor'])
        if (h[k] case final num v) k: v,
    };
  }
}

extension on String {
  String? get nullIfEmpty => trim().isEmpty ? null : this;
}
