// Data models for Tome, parsed from the dotaconstants JSON files.
// Pure Dart (no Flutter imports) so it can run in a background isolate
// and in plain unit tests.

enum EntryKind { hero, item, ability }

/// Identifies one hero, item or ability by its dotaconstants key.
class EntryRef {
  const EntryRef(this.kind, this.key);
  final EntryKind kind;
  final String key;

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
  const LabelValue(this.label, this.value);
  final String label;
  final String value;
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
    this.behavior = const [],
    this.targetTeam,
    this.attribs = const [],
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
  final List<String> behavior;
  final String? targetTeam;
  final List<LabelValue> attribs;
  final bool isInnate;

  /// Set by the repository for abilities that belong to a hero.
  String? heroKey;

  /// The hero's Scepter and/or Shard upgrade when it changes (or grants)
  /// this ability.
  List<AghsUpgrade> aghs = const [];

  static AbilityData? fromJson(String key, Map<String, dynamic> j) {
    final name = j['dname'];
    if (name is! String || name.isEmpty) return null;

    final attribs = <LabelValue>[];
    for (final a in (j['attrib'] as List? ?? const [])) {
      if (a is! Map) continue;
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
      behavior: asStringList(j['behavior']),
      targetTeam: asStringList(j['target_team']).join(', ').nullIfEmpty,
      attribs: attribs,
      isInnate: j['is_innate'] == true,
    );
  }
}

// ------------------------------------------------------------------- Heroes

class Talent {
  const Talent(this.level, this.name);
  final int level; // 1..4 -> hero level 10, 15, 20, 25
  final String name;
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
    required this.stats,
    required this.attributes,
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
  final List<LabelValue> stats;

  /// (base, gain) for strength, agility, intelligence.
  final Map<String, (num, num)> attributes;

  List<String> abilityKeys;
  List<Talent> talents;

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
    String fmt(num v) =>
        v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

    final stats = <LabelValue>[
      LabelValue('Attack', '${fmt(n('base_attack_min'))}–${fmt(n('base_attack_max'))} base'),
      LabelValue('Attack range', fmt(n('attack_range'))),
      LabelValue('Attack rate', fmt(n('attack_rate'))),
      LabelValue('Attack point', fmt(n('attack_point'))),
      if (n('projectile_speed') > 0)
        LabelValue('Projectile speed', fmt(n('projectile_speed'))),
      LabelValue('Move speed', fmt(n('move_speed'))),
      LabelValue('Base armor', fmt(n('base_armor'))),
      LabelValue('Magic resistance', '${fmt(n('base_mr'))}%'),
      LabelValue('Vision', '${fmt(n('day_vision'))} day / ${fmt(n('night_vision'))} night'),
      if (j['turn_rate'] != null) LabelValue('Turn rate', fmt(n('turn_rate'))),
    ];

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
      stats: stats,
      attributes: {
        'str': (n('base_str'), n('str_gain')),
        'agi': (n('base_agi'), n('agi_gain')),
        'int': (n('base_int'), n('int_gain')),
      },
    );
  }
}

// -------------------------------------------------------------------- Items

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
    this.img,
    this.lore,
    this.notes,
    this.cooldown,
    this.manaCost,
    this.effects = const [],
    this.bonuses = const [],
    this.components = const [],
  });

  final String key;
  final String name;
  final int cost;
  final String? quality;
  final String? img;
  final String? lore;
  final String? notes;
  final String? cooldown;
  final String? manaCost;
  final List<ItemEffect> effects;
  final List<String> bonuses; // "+ 10 Strength"
  final List<String> components; // item keys

  /// Item keys this item builds into. Filled by the repository.
  List<String> usedIn = [];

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
    for (final a in (j['attrib'] as List? ?? const [])) {
      if (a is! Map) continue;
      final display = a['display'];
      final value = joinLevels(a['value']);
      if (display is! String || value == null) continue;
      bonuses.add(display.replaceAll('{value}', value).trim());
    }

    final cd = j['cd'];
    final mc = j['mc'];
    return ItemData(
      key: key,
      name: name,
      cost: (j['cost'] as num?)?.toInt() ?? 0,
      quality: j['qual'] as String?,
      img: cdnUrl(j['img'] as String?),
      lore: (j['lore'] as String?)?.nullIfEmpty,
      notes: (j['notes'] as String?)?.nullIfEmpty,
      cooldown: cd is num && cd > 0 ? '$cd' : null,
      manaCost: mc is num && mc > 0 ? '$mc' : null,
      effects: effects,
      bonuses: bonuses,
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
  });

  final Map<String, HeroData> heroes;
  final Map<String, ItemData> items;
  final Map<String, AbilityData> abilities;

  /// The game patch this data is for, like "7.42". Null if unknown.
  final String? patch;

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

    return GameData(heroes: heroes, items: items, abilities: abilities, patch: latestPatch(patchJson));
  }
}

/// Adds level 1 health, mana, regen and armor, and role levels, from
/// hero_stats.json (Valve's datafeed, keyed by hero id).
void _applyHeroStats(Map<String, HeroData> heroes, Object? json) {
  if (json is! Map) return;
  final roleNames = asStringList(json['roles']);
  final byId = json['heroes'];
  if (byId is! Map) return;
  String fmt(Object? v) {
    if (v is! num) return '?';
    return v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
  }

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
    if (h['health'] is num) {
      hero.stats.insertAll(0, [
        LabelValue('Health', '${fmt(h['health'])} (+${fmt(h['health_regen'])}/s)'),
        LabelValue('Mana', '${fmt(h['mana'])} (+${fmt(h['mana_regen'])}/s)'),
      ]);
      // The datafeed's armor includes Agility; dotaconstants' doesn't.
      final i = hero.stats.indexWhere((s) => s.label == 'Base armor');
      if (i >= 0 && h['armor'] is num) hero.stats[i] = LabelValue('Armor', fmt(h['armor']));
    }
  }
}

extension on String {
  String? get nullIfEmpty => trim().isEmpty ? null : this;
}
