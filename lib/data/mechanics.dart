// Mechanics: what an ability or item does (stuns, silences, dispels...),
// read from the data's own fields where it has them and from the wording
// of descriptions and stat names where it doesn't. Used to search by
// mechanic ("stun", "silence pierces bkb") and to tag ability pages.
// Pure Dart.

import 'models.dart';

/// One mechanic Tome can search for.
class Mechanic {
  const Mechanic(this.id, this.label, this.words);

  final String id;

  /// Shown as a tag, like "Stun".
  final String label;

  /// What a user may type for it, normalized (lowercase, single spaces).
  /// Multi-word entries are matched as phrases.
  final List<String> words;
}

/// All mechanics, in the order tags are shown.
const mechanics = <Mechanic>[
  // Disables.
  Mechanic('stun', 'Stun', ['stun', 'stuns', 'stunned']),
  Mechanic('silence', 'Silence', ['silence', 'silences', 'silenced']),
  Mechanic('root', 'Root', ['root', 'roots', 'rooted', 'ensnare']),
  Mechanic('hex', 'Hex', ['hex', 'hexes', 'sheep']),
  Mechanic('sleep', 'Sleep', ['sleep']),
  Mechanic('fear', 'Fear', ['fear', 'fears', 'feared']),
  Mechanic('taunt', 'Taunt', ['taunt', 'taunts']),
  Mechanic('disarm', 'Disarm', ['disarm', 'disarms']),
  Mechanic('break', 'Break', ['break', 'breaks', 'passive disable']),
  Mechanic('mute', 'Mute', ['mute', 'mutes']),
  Mechanic('slow', 'Slow', ['slow', 'slows']),
  Mechanic('knockback', 'Knockback', ['knockback', 'knock back', 'push']),
  Mechanic('pull', 'Pull', ['pull', 'pulls']),
  // Removes effects.
  Mechanic('dispels', 'Dispels', ['dispel', 'dispels', 'purge', 'purges']),
  Mechanic('strong_dispel', 'Strong dispel', ['strong dispel']),
  // Defence and support.
  Mechanic('heal', 'Heal', ['heal', 'heals', 'healing']),
  Mechanic('barrier', 'Barrier', ['barrier', 'shield']),
  Mechanic('debuff_immunity', 'Debuff immunity', ['debuff immunity', 'spell immunity', 'magic immunity']),
  Mechanic('invisibility', 'Invisibility', ['invis', 'invisible', 'invisibility']),
  Mechanic('evasion', 'Evasion', ['evasion', 'evade']),
  // Offence.
  Mechanic('armor_reduction', 'Armor reduction', ['armor reduction', 'minus armor', 'reduce armor']),
  Mechanic('magic_res_reduction', 'Magic resistance reduction',
      ['magic resistance reduction', 'magic res reduction', 'reduce magic resistance', 'magic amp']),
  Mechanic('true_strike', 'True Strike', ['true strike', 'cannot miss', 'cant miss']),
  Mechanic('lifesteal', 'Lifesteal', ['lifesteal', 'life steal']),
  Mechanic('critical', 'Critical strike', ['crit', 'critical', 'critical strike']),
  Mechanic('bash', 'Bash', ['bash', 'bashes']),
  Mechanic('cleave', 'Cleave', ['cleave']),
  Mechanic('illusions', 'Illusions', ['illusion', 'illusions']),
  Mechanic('summon', 'Summons', ['summon', 'summons']),
  // Movement.
  Mechanic('teleport', 'Teleport or blink', ['teleport', 'blink', 'mobility', 'escape']),
  Mechanic('global', 'Global', ['global']),
  // From the data's own fields.
  Mechanic('pierces', 'Pierces debuff immunity',
      ['pierces', 'pierce', 'pierces bkb', 'pierces spell immunity', 'pierces debuff immunity', 'bkb piercing']),
  Mechanic('undispellable', 'Undispellable', ['undispellable', 'cant be dispelled', 'not dispellable']),
  Mechanic('pure', 'Pure damage', ['pure', 'pure damage']),
  Mechanic('magical', 'Magical damage', ['magical', 'magical damage', 'magic damage']),
  Mechanic('physical', 'Physical damage', ['physical', 'physical damage']),
  Mechanic('channeled', 'Channeled', ['channeled', 'channelled', 'channel']),
  Mechanic('passive', 'Passive', ['passive']),
  Mechanic('autocast', 'Autocast', ['autocast']),
];

final Map<String, Mechanic> mechanicById = {for (final m in mechanics) m.id: m};

/// Text patterns, matched against a lowercased description plus stat names.
/// Kept narrow: wording like "deals bonus damage to stunned units" must
/// not tag an ability as a stun.
final _patterns = <String, RegExp>{
  // Includes bashes and the disables the game words differently ("disabling
  // it", "cannot move or attack"), which play like stuns.
  'stun': RegExp(r'\bstun(s|ning)?\b(?! (units|enemies|targets))|\bare stunned\b|\bmini-stun|stun duration'
      r'|\bbash(es)?\b|bash duration|\bdisabling (it|them|the target)\b|cannot move,? (or )?attack'
      r'|\btrapping (all )?units|\block .{0,25}in time'),
  'silence': RegExp(r'\bsilenc(e|es|ing)\b(?! (units|enemies|targets))|\b(are|become) silenced\b|silence duration'
      r'|\bfrom casting spells|\bprevents? .{0,40}casting spells'),
  'root': RegExp(r'\broot(s|ing)?\b(?! (units|enemies|targets))|\bare rooted\b|root duration|\bensnare'
      r'|\b(anchoring|traps?|trapping) (them|the target|enemies|it) in place|prohibiting movement'
      r'|preventing (their )?movement|prevent them from moving'),
  'hex': RegExp(r'\bhex(es|ing)?\b|\btransforms? an enemy (unit )?into'),
  'sleep': RegExp(r'\bsleep\b|\bnightmare\b|\bput .{0,30}to sleep'),
  'fear': RegExp(r'\bfear(s|ed)?\b|\bflee\b|fear duration'),
  'taunt': RegExp(r'\btaunt(s|ing)?\b|\bforced to attack\b|\bforcing .{0,40}to attack\b'),
  'disarm': RegExp(r'\bdisarm(s|ed|ing)?\b|disarm duration|disabling their attacks|prohibiting movement and attack'),
  'break': RegExp(r'\bbreak(s)?\b.{0,20}passive|\bdisables? (their |its |the target.s )?passive|passive abilities are disabled|break duration'),
  'mute': RegExp(r'\bmute(s|d)?\b'),
  'slow': RegExp(r'\bslow(s|ing|ed)?\b|movement slow|move slow|attack slow'),
  'knockback': RegExp(r'\bknock(s|ed|ing)? (back|them back|enemies back)|knockback'),
  'pull': RegExp(r'\bpull(s|ing|ed)?\b(?! points)|\bdrag(s|ging)? (them|the target|enemies|it)\b|\bdrag(s|ging)? .{0,30}(toward|towards)'),
  'dispels': RegExp(r'dispel type: (basic|strong) dispel|\bapplies a (basic |strong )?dispel'
      r'|\bdispel(s|ling)? (an|the|them|it|all|enemies|allies|target|positive|negative|debuffs|buffs)|\bpurg(e|es|ing)\b'),
  'strong_dispel': RegExp(r'strong dispel(?!s only)'),
  'heal': RegExp(r'\bheal(s|ing|ed)?\b|\brestores? .{0,20}health|hp regen'),
  'barrier': RegExp(r'\bbarrier\b|\bshield\b'),
  'debuff_immunity': RegExp(r'\b(grants?|gains?|becomes?|making .{0,20}) .{0,30}(debuff|spell|magic) immun|negative effect from enemy spells has no effect'),
  'invisibility': RegExp(r'\binvisib(le|ility)\b'),
  'evasion': RegExp(r'\bevasion\b|\bevade\b'),
  'armor_reduction': RegExp(r'armor reduction|reduc(es|ing|ed)? .{0,25}armor|\bminus armor|\barmor corruption|-\s?\d+ armor'),
  'magic_res_reduction': RegExp(r'magic resistance reduction|reduc(es|ing|ed)? .{0,25}magic resistance|amplif(y|ies|ied) .{0,25}magic(al)? damage|magic(al)? damage .{0,25}amplif'),
  'true_strike': RegExp(r'true strike|cannot miss|can.t miss'),
  'lifesteal': RegExp(r'lifesteal|life steal'),
  'critical': RegExp(r'critical (strike|damage|hit)'),
  'bash': RegExp(r'\bbash(es)?\b|bash duration'),
  'cleave': RegExp(r'\bcleave'),
  'illusions': RegExp(r'\billusions?\b'),
  'summon': RegExp(r'\bsummon(s|ing)?\b(?! dark energies)'),
  'teleport': RegExp(r'\bteleport(s|ing|ation)?\b|\bblink(s)?\b'),
  'global': RegExp(r'\bglobal\b|\banywhere on the map\b|\bon the map\b'),
};

/// The mechanics of an ability.
Set<String> abilityMechanics(AbilityData a) {
  final text = [
    a.description ?? '',
    for (final l in a.attribs) l.label,
  ].join('\n').toLowerCase();
  return {
    ..._fromText(text),
    if (a.piercesSpellImmunity?.startsWith('Yes') ?? false) 'pierces',
    if (a.dispellable == 'No') 'undispellable',
    if (a.damageType?.contains('Pure') ?? false) 'pure',
    if (a.damageType?.contains('Magical') ?? false) 'magical',
    if (a.damageType?.contains('Physical') ?? false) 'physical',
    if (a.behavior.contains('Channeled')) 'channeled',
    if (a.behavior.contains('Passive')) 'passive',
    if (a.behavior.contains('Autocast')) 'autocast',
  };
}

/// The mechanics of an item, from its active and passive effects.
Set<String> itemMechanics(ItemData i) {
  final text = [for (final e in i.effects) '${e.title}\n${e.description}'].join('\n').toLowerCase();
  return _fromText(text);
}

Set<String> _fromText(String text) => {
      for (final e in _patterns.entries)
        if (e.value.hasMatch(text)) e.key,
    };

/// Splits a normalized query into the mechanics it names and the words
/// left over ("lion stun" -> {stun}, "lion"). Longer phrases win
/// ("strong dispel" is one mechanic, not "dispels" plus "strong").
({Set<String> mechanics, String rest}) parseMechanics(String normalizedQuery) {
  final words = normalizedQuery.split(' ').where((w) => w.isNotEmpty).toList();
  final found = <String>{};
  final rest = <String>[];
  var i = 0;
  while (i < words.length) {
    String? id;
    var len = 0;
    for (final m in mechanics) {
      for (final w in m.words) {
        final parts = w.split(' ');
        if (parts.length <= len || i + parts.length > words.length) continue;
        var ok = true;
        for (var j = 0; j < parts.length; j++) {
          if (words[i + j] != parts[j]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          id = m.id;
          len = parts.length;
        }
      }
    }
    if (id != null) {
      found.add(id);
      i += len;
    } else {
      rest.add(words[i++]);
    }
  }
  return (mechanics: found, rest: rest.join(' '));
}
