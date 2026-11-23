// Which imported voice lines belong to which hero and ability. Pure Dart:
// works on the import's index.json and the game data, no files or audio.

import '../data/models.dart';

/// The import's index: hero key -> category -> file names. Categories are
/// "spawn", "cast" and `ability_` plus a short name from the voice files
/// ("ability_berserk").
typedef VoiceIndex = Map<String, Map<String, List<String>>>;

const _abilityPrefix = 'ability_';

VoiceIndex parseVoiceIndex(Object? json) {
  final heroes = json is Map ? json['heroes'] : null;
  if (heroes is! Map) return const {};
  // Version 1 indexes stored ability categories without the prefix.
  final v1 = json is Map && json['version'] == 1;
  String category(String c) =>
      v1 && c != 'spawn' && c != 'cast' && !c.startsWith(_abilityPrefix) ? '$_abilityPrefix$c' : c;
  return {
    for (final MapEntry(:key, :value) in heroes.entries)
      if (key is String && value is Map)
        key: {
          for (final MapEntry(key: c, value: files) in value.entries)
            if (c is String && files is List) category(c): files.whereType<String>().toList(),
        },
  };
}

/// An ability as the matcher sees it.
class VoiceAbility {
  const VoiceAbility(this.key, this.name, {this.slot});

  /// Game data key, like "axe_berserkers_call".
  final String key;

  /// Display name, like "Berserker's Call".
  final String name;

  /// 1-based ability slot (Q, W, E, R...), for heroes whose lines are
  /// numbered ("pangolin_ability1"). Null when not a slot ability.
  final int? slot;
}

/// [hero]'s abilities as the matcher sees them, with slots counted the way
/// the game numbers them: skipping innates, hidden sub-abilities ("Stop
/// Rolling") and abilities granted by Aghanim's (Snapfire's Spit Out).
List<VoiceAbility> voiceAbilities(GameData data, String hero) {
  final h = data.heroes[hero];
  if (h == null) return const [];
  final granted = {for (final u in h.aghs) if (u.newSkill && u.abilityKey != null) u.abilityKey};
  var slot = 0;
  return [
    for (final k in h.abilityKeys)
      if (data.abilities[k] case final a?)
        VoiceAbility(
          k,
          a.name,
          slot: a.isInnate || a.behavior.contains('Hidden') || granted.contains(k) ? null : ++slot,
        ),
  ];
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

int _commonPrefix(String a, String b) {
  var i = 0;
  while (i < a.length && i < b.length && a.codeUnitAt(i) == b.codeUnitAt(i)) {
    i++;
  }
  return i;
}

/// True when every letter of [s] appears in [c] in order ("brnspear" in
/// "burningspear"), starting with the same letter.
bool _isAbbreviation(String s, String c) {
  if (s.isEmpty || c.isEmpty || s[0] != c[0]) return false;
  var i = 0;
  for (var j = 0; j < c.length && i < s.length; j++) {
    if (c.codeUnitAt(j) == s.codeUnitAt(i)) i++;
  }
  return i == s.length;
}

/// How well a voice short name ("berserk") fits an ability: the key without
/// the hero prefix ("berserkers_call"), the full key, or the display name.
/// From best to worst: exact; one starts with the other; the short name is
/// inside ("hook" in "Meat Hook"); an abbreviation ("brnspear"); a shared
/// beginning of 4+ letters. 0 means no match.
int _score(String short, VoiceAbility a, String heroKey) {
  // Some names carry a number or variant prefix: "incarn1", "81_raptor_sai".
  final s = _norm(short.replaceAll(RegExp(r'^\d+_|\d+$'), ''));
  if (s.isEmpty) return 0;
  final candidates = {
    _norm(a.key.startsWith('${heroKey}_') ? a.key.substring(heroKey.length + 1) : a.key),
    _norm(a.key),
    _norm(a.name),
  };
  var best = 0;
  for (final c in candidates) {
    if (c.isEmpty) continue;
    final int score;
    if (c == s) {
      score = 1000;
    } else if (c.startsWith(s) || s.startsWith(c)) {
      score = 500 + (s.length < c.length ? s.length : c.length);
    } else if (s.length >= 3 && c.contains(s)) {
      score = 300 + s.length;
    } else if (s.length >= 4 && _isAbbreviation(s, c)) {
      score = 200 + s.length;
    } else {
      final p = _commonPrefix(c, s);
      score = p >= 4 ? p : 0;
    }
    if (score > best) best = score;
  }
  return best;
}

/// Maps a hero's ability voice categories to its abilities: each category
/// goes to the best-fitting ability, if any fits. Returns ability key ->
/// file names. Abilities with no lines are absent.
Map<String, List<String>> matchAbilityLines(
  String heroKey,
  Map<String, List<String>> categories,
  List<VoiceAbility> abilities,
) {
  final out = <String, List<String>>{};
  categories.forEach((category, files) {
    if (!category.startsWith(_abilityPrefix)) return; // spawn, cast
    final short = category.substring(_abilityPrefix.length);
    // Numbered by slot: "ability1" (stored as "ability_1").
    final slot = int.tryParse(short);
    if (slot != null) {
      for (final a in abilities) {
        if (a.slot == slot) out.putIfAbsent(a.key, () => []).addAll(files);
      }
      return;
    }
    VoiceAbility? best;
    var bestScore = 0;
    for (final a in abilities) {
      final s = _score(short, a, heroKey);
      if (s > bestScore) {
        best = a;
        bestScore = s;
      }
    }
    if (best != null) out.putIfAbsent(best.key, () => []).addAll(files);
  });
  return out;
}
