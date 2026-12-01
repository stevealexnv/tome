// Patch notes from Valve's public datafeed
// (dota2.com/datafeed/patchnotes?version=7.42a), matched to Tome's pages by
// the game's ids: heroes by hero id, items by item id, abilities by ability
// id (dotaconstants' ability_ids.json gives their keys). Pure Dart.

/// One line of a patch note.
class PatchNote {
  const PatchNote(this.text, {this.indent = 1, this.info, this.aghanims});

  final String text;

  /// 1 for a top-level line, 2 and up for lines under it.
  final int indent;

  /// Valve's grey explanation under some notes ("As a part of the
  /// comprehensive Spell Power Reduction").
  final String? info;

  /// "scepter" or "shard" when the note is about that upgrade.
  final String? aghanims;

  static PatchNote? fromJson(Object? j) {
    if (j is! Map) return null;
    final text = cleanNote('${j['note'] ?? ''}');
    if (text.isEmpty) return null;
    final info = cleanNote('${j['info'] ?? ''}');
    final aghs = j['aghanims'];
    return PatchNote(
      text,
      indent: j['indent_level'] is num ? (j['indent_level'] as num).toInt().clamp(1, 4) : 1,
      info: info.isEmpty ? null : info,
      aghanims: aghs is String && aghs.isNotEmpty ? aghs : null,
    );
  }
}

/// Valve's notes have a little HTML (`<br>`, `<font color=...>`, `<span>`):
/// the text without it.
String cleanNote(String s) => s
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// One ability's notes on a hero's page.
class AbilityChanges {
  const AbilityChanges(this.abilityId, this.abilityKey, this.notes);
  final int abilityId;

  /// Null when the ability isn't in Tome's data (removed, or never shown).
  final String? abilityKey;
  final List<PatchNote> notes;
}

/// What one patch changed for one hero.
class HeroChanges {
  const HeroChanges({this.hero = const [], this.talents = const [], this.abilities = const []});
  final List<PatchNote> hero;
  final List<PatchNote> talents;
  final List<AbilityChanges> abilities;

  bool get isEmpty => hero.isEmpty && talents.isEmpty && abilities.isEmpty;
}

/// One patch's notes, by the ids they're about.
class PatchNotes {
  PatchNotes({
    required this.patch,
    required this.released,
    this.heroes = const {},
    this.items = const {},
    this.abilities = const {},
  });

  final String patch;
  final DateTime released;

  /// By hero id.
  final Map<int, HeroChanges> heroes;

  /// By item id: shop and neutral items.
  final Map<int, List<PatchNote>> items;

  /// By ability id, from every hero's section.
  final Map<int, List<PatchNote>> abilities;

  /// One patch's JSON from Valve. [abilityKeys] turns ability ids into
  /// dotaconstants keys. Null if it isn't a patch.
  static PatchNotes? fromJson(Object? j, {Map<int, String> abilityKeys = const {}}) {
    if (j is! Map || j['patch_number'] is! String) return null;
    List<PatchNote> notes(Object? list) => [
          if (list is List)
            for (final n in list) ?PatchNote.fromJson(n),
        ];
    int id(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

    final items = <int, List<PatchNote>>{};
    for (final section in ['items', 'neutral_items']) {
      for (final i in (j[section] as List?) ?? const []) {
        if (i is! Map || i['is_general_note'] == true || id(i['ability_id']) <= 0) continue;
        final n = notes(i['ability_notes']);
        if (n.isNotEmpty) items.putIfAbsent(id(i['ability_id']), () => []).addAll(n);
      }
    }

    final heroes = <int, HeroChanges>{};
    final abilities = <int, List<PatchNote>>{};
    for (final h in (j['heroes'] as List?) ?? const []) {
      if (h is! Map || id(h['hero_id']) <= 0) continue;
      final abilityChanges = <AbilityChanges>[];
      for (final a in (h['abilities'] as List?) ?? const []) {
        if (a is! Map) continue;
        final n = notes(a['ability_notes']);
        if (n.isEmpty) continue;
        final aid = id(a['ability_id']);
        abilityChanges.add(AbilityChanges(aid, abilityKeys[aid], n));
        abilities.putIfAbsent(aid, () => []).addAll(n);
      }
      final changes = HeroChanges(
        hero: notes(h['hero_notes']),
        talents: notes(h['talent_notes']),
        abilities: abilityChanges,
      );
      if (!changes.isEmpty) heroes[id(h['hero_id'])] = changes;
    }

    return PatchNotes(
      patch: j['patch_number'] as String,
      released: DateTime.fromMillisecondsSinceEpoch(id(j['patch_timestamp']) * 1000, isUtc: true),
      heroes: heroes,
      items: items,
      abilities: abilities,
    );
  }
}

/// dotaconstants' ability_ids.json ({"5009": "axe_counter_helix"}) as ids
/// to keys.
Map<int, String> parseAbilityIds(Object? j) => {
      if (j is Map)
        for (final MapEntry(:key, :value) in j.entries)
          if (int.tryParse('$key') case final id? when value is String) id: value,
    };

/// Patches newest first, for "Recent changes" on a page.
List<PatchNotes> sortPatches(Iterable<PatchNotes> patches) =>
    patches.toList()..sort((a, b) => b.released.compareTo(a.released));
