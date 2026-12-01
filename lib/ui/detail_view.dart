import 'package:material_ui/material_ui.dart';

import '../data/ability_buffs.dart';
import '../data/mechanics.dart';
import '../data/models.dart';
import '../voice/voice_player.dart';
import 'compare_view.dart';
import 'item_slots.dart';
import 'patch_notes_view.dart';
import 'pro_view.dart';
import 'theme.dart';
import 'widgets.dart';

typedef OpenRef = void Function(EntryRef ref);

/// Runs a search, like clicking a mechanic tag does ("stun").
typedef SearchFor = void Function(String query);

/// Plays a voice line for a clicked hero or ability (nothing for items, or
/// when voice lines are off or not imported). Only on clicks: browsing the
/// list with the arrow keys stays quiet.
void playVoiceFor(EntryRef ref) {
  switch (ref.kind) {
    case EntryKind.hero:
      VoicePlayer.instance.playHero(ref.key);
    case EntryKind.ability:
      VoicePlayer.instance.playAbility(ref.key);
    case EntryKind.item:
    case EntryKind.compare:
    case EntryKind.pro:
    case EntryKind.match:
      break;
  }
}

/// Shows the hero, item or ability that [ref] points to.
class DetailView extends StatelessWidget {
  const DetailView({super.key, required this.data, required this.ref, required this.onOpen, this.onSearch});

  final GameData data;
  final EntryRef ref;
  final OpenRef onOpen;
  final SearchFor? onSearch;

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (ref.kind) {
      EntryKind.hero => data.heroes[ref.key] == null
          ? const _Missing()
          : _HeroDetail(hero: data.heroes[ref.key]!, data: data, onOpen: onOpen, onSearch: onSearch),
      EntryKind.item => data.items[ref.key] == null
          ? const _Missing()
          : _ItemDetail(item: data.items[ref.key]!, data: data, onOpen: onOpen, onSearch: onSearch),
      EntryKind.ability => data.abilities[ref.key] == null
          ? const _Missing()
          : _AbilityDetail(ability: data.abilities[ref.key]!, data: data, onOpen: onOpen, onSearch: onSearch),
      EntryKind.compare => switch ((data.heroes[ref.compared.$1], data.heroes[ref.compared.$2])) {
          (final a?, final b?) => HeroCompare(a: a, b: b, data: data, onOpen: onOpen),
          _ => const _Missing(),
        },
      EntryKind.pro => ProOverview(data: data, onOpen: onOpen, leagueId: int.tryParse(ref.key)),
      EntryKind.match => MatchView(
          key: ValueKey(ref.key),
          matchId: int.tryParse(ref.key) ?? 0,
          data: data,
          onOpen: onOpen,
        ),
    };
    return SingleChildScrollView(
      key: PageStorageKey('${ref.kind.name}:${ref.key}'),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: body,
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing();
  @override
  Widget build(BuildContext context) =>
      Text('Not found in the current patch data.', style: Theme.of(context).textTheme.bodySmall);
}

// ------------------------------------------------------------------ Heroes

class _HeroDetail extends StatelessWidget {
  const _HeroDetail({required this.hero, required this.data, required this.onOpen, this.onSearch});

  final HeroData hero;
  final GameData data;
  final OpenRef onOpen;
  final SearchFor? onSearch;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final attrColor = TomeColors.attribute(hero.primaryAttr);
    // Innate abilities first (as in the game's ability bar), then the rest in order.
    final all = hero.abilityKeys.map((k) => data.abilities[k]).whereType<AbilityData>();
    final abilities = [...all.where((a) => a.isInnate), ...all.where((a) => !a.isInnate)];

    String fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Click the portrait to hear the hero.
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => playVoiceFor(EntryRef(EntryKind.hero, hero.key)),
            child: GameImage(hero.img, width: 160, height: 90, radius: 8),
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Flexible(child: Text(hero.name, style: t.headlineSmall)),
              // As on dota2.com: the hero's place in the order heroes
              // were added to Dota 2.
              if (hero.releaseOrder != null) ...[
                const SizedBox(width: 10),
                Tooltip(
                  message: 'Hero #${hero.releaseOrder} added to Dota 2',
                  waitDuration: const Duration(milliseconds: 500),
                  child: Text('#${hero.releaseOrder}',
                      style: t.titleMedium?.copyWith(color: TomeColors.textMuted, fontWeight: FontWeight.w500)),
                ),
              ],
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(hero.primaryAttrName, color: attrColor),
              Pill(hero.attackType),
              if (hero.complexity case final c?)
                Tooltip(
                  message: 'Complexity: $c of 3',
                  waitDuration: const Duration(milliseconds: 500),
                  child: Pill('Complexity', color: TomeColors.gold, trailing: _RoleDots(c, color: TomeColors.gold)),
                ),
              // With levels when known ("Support ●●○"), strongest first.
              if (hero.roleLevels.isEmpty)
                for (final r in hero.roles) Pill(r)
              else
                for (final MapEntry(key: r, value: level) in hero.roleLevels.entries)
                  Tooltip(
                    message: '$r: $level of 3',
                    waitDuration: const Duration(milliseconds: 500),
                    child: Pill(r, trailing: _RoleDots(level)),
                  ),
              // Side by side with another hero ("axe vs sven" in search
              // does the same).
              Pill(
                'Compare',
                color: TomeColors.accent,
                leading: const Icon(Icons.compare_arrows, size: 14, color: TomeColors.accent),
                onTap: () async {
                  final other = await pickHero(context, data, exclude: hero.key);
                  if (other != null) onOpen(EntryRef.compare(hero.key, other));
                },
              ),
            ]),
          ]),
        ),
      ]),
      // Attributes and stats at the level picked on the slider, with the
      // talents picked below.
      ListenableBuilder(
        listenable: Listenable.merge([heroLevel, talentPicks, buffPicks, attributePoints, itemPicks]),
        builder: (context, _) {
          final level = heroLevel.value;
          // The talents the hero has at this level (all of them at 30).
          final picked = talentPicks.counted(hero, level);
          final mods = heroMods(hero, data, level, picked);
          final numbers = hero.numbersAt(level, talents: picked, mods: mods);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 14),
          LevelSlider(level),
          _AttributePointsRow(hero: hero, level: level),
          const SectionTitle('Items'),
          ItemSlots(hero: hero, data: data, onOpen: onOpen),
          const SectionTitle('Attributes'),
          Row(children: [
            for (final (attr, label) in const [('str', 'STR'), ('agi', 'AGI'), ('int', 'INT')])
              Expanded(
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                  decoration: BoxDecoration(
                    color: TomeColors.attribute(attr).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: hero.primaryAttr == attr
                          ? TomeColors.attribute(attr)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(children: [
                    Text(label, style: TextStyle(color: TomeColors.attribute(attr), fontWeight: FontWeight.w700, fontSize: 12)),
                    const Spacer(),
                    // The game shows whole points (it rounds gains down):
                    // white from levelling, green from talents.
                    Text('${(numbers[attr]! - numbers['${attr}_bonus']!).floor()}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (numbers['${attr}_bonus']!.floor() > 0)
                      Text(' +${numbers['${attr}_bonus']!.floor()}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: TomeColors.agility)),
                    Text('  +${fmt(hero.attributes[attr]!.$2)}/lvl', style: t.bodySmall),
                  ]),
                ),
              ),
          ]),
          SectionTitle(_withExtras(hero, data, picked, level)),
          Builder(builder: (context) {
            final stats = hero.statsAt(level, talents: picked, mods: mods);
            return StatGrid(
              [for (final s in stats) (s.label, s.value)],
              bonuses: {for (final s in stats) if (s.bonus != null) s.label: s.bonus!},
            );
          }),
          if (hero.talents.isNotEmpty) ...[
            const SectionTitle('Talents'),
            _TalentTree(hero: hero, data: data, level: level, picked: picked),
          ],
          if (hero.abilityKeys.any(abilityBuffByKey.containsKey)) ...[
            const SectionTitle('Ability effects on stats'),
            _BuffList(hero: hero, data: data, level: level),
          ],
        ]);
        },
      ),
      const SectionTitle('Abilities'),
      // With the talents learned at the slider's level.
      ListenableBuilder(
        listenable: Listenable.merge([heroLevel, talentPicks]),
        builder: (context, _) {
          final learned = talentPicks.counted(hero, heroLevel.value);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final a in abilities)
              _AbilityCard(
                ability: a,
                data: data,
                onTapTitle: () => onOpen(EntryRef(EntryKind.ability, a.key)),
                onSearch: onSearch,
                talents: learned,
              ),
          ]);
        },
      ),
      // Upgrades show inside the card of the ability they change. These are
      // the few whose ability has no card (new abilities missing from the
      // data, like Broodmother's Spinner's Snare).
      if (hero.aghs.any((u) => u.abilityKey == null)) ...[
        const SectionTitle('Aghanim\'s Scepter and Shard'),
        for (final u in hero.aghs.where((u) => u.abilityKey == null))
          InfoCard(child: _AghsNote(upgrade: u, data: data, showSkill: true)),
      ],
      // Abilities the hero's list leaves out: summons', souvenirs, and
      // skills from Aghanim's upgrades (see GameData.fromRaw).
      if (hero.otherAbilityKeys.isNotEmpty) ...[
        const SectionTitle('Other abilities'),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text("Summons', souvenirs and Aghanim's skills.", style: Theme.of(context).textTheme.bodySmall),
        ),
        for (final k in hero.otherAbilityKeys)
          if (data.abilities[k] case final a?)
            _AbilityCard(
              ability: a,
              data: data,
              onTapTitle: () => onOpen(EntryRef(EntryKind.ability, a.key)),
              onSearch: onSearch,
            ),
      ],
      RecentChanges.hero(hero, data, onOpen: onOpen),
    ]);
  }
}

/// "Stats" plus how many picked talents and switched-on abilities are
/// counted, if any.
String _withExtras(HeroData hero, GameData data, List<Talent> picked, int level) {
  final talents =
      picked.where((t) => buffPicks.talentCounts(t, hero, data, level)).length;
  final abilities = buffPicks.activeCount(hero, data, level);
  final points = attributePoints.pointsFor(hero.key, level);
  final items = itemPicks.itemsOf(hero.key, data).length;
  String n(int count, String what) => '$count $what${count == 1 ? '' : 's'}';
  final parts = [
    if (talents > 0) n(talents, 'talent'),
    if (abilities > 0) n(abilities, 'ability'),
    if (points > 0) n(points, 'attribute point'),
    if (items > 0) n(items, 'item'),
  ];
  return parts.isEmpty ? 'Stats' : 'Stats · with ${parts.join(' and ')}'.replaceAll('abilitys', 'abilities');
}

/// One hero's setting for one of its ability buffs. Null fields: the
/// default (passives on, the highest level the hero can have, max stacks).
class BuffSetting {
  bool? on;
  int? level;
  int? stacks;
}

/// Which ability buffs are on, at which level and stacks, per hero.
/// Shared by the hero page and comparisons; kept while Tome runs.
class BuffPicks extends ChangeNotifier {
  final _settings = <String, Map<String, BuffSetting>>{};

  BuffSetting _get(String hero, String ability) =>
      _settings.putIfAbsent(hero, () => {}).putIfAbsent(ability, BuffSetting.new);

  bool isOn(String hero, AbilityBuff b) => _settings[hero]?[b.ability]?.on ?? b.kind == BuffKind.passive;

  void setOn(String hero, AbilityBuff b, bool on) {
    _get(hero, b.ability).on = on;
    notifyListeners();
  }

  /// The ability level used: the one picked, or the highest possible at
  /// [heroLevel] (and never above it).
  int levelFor(String hero, AbilityData a, AbilityBuff b, int heroLevel, {required bool ultimate}) {
    final max = maxBuffLevel(a, b, heroLevel, ultimate: ultimate);
    final picked = _settings[hero]?[b.ability]?.level;
    return picked == null ? max : picked.clamp(0, max);
  }

  void setLevel(String hero, AbilityBuff b, int level) {
    _get(hero, b.ability).level = level;
    notifyListeners();
  }

  /// Stacks used: the ones entered, or the most the data (and picked
  /// talents) allow.
  int stacksFor(String hero, AbilityData a, AbilityBuff b, int level,
      {Iterable<Talent> talents = const [], int heroLevel = 30}) {
    final max = buffMaxStacks(a, b, level, talents: talents, heroLevel: heroLevel) ?? 0;
    final picked = _settings[hero]?[b.ability]?.stacks;
    return (picked ?? max).clamp(0, max);
  }

  void setStacks(String hero, AbilityBuff b, int stacks) {
    _get(hero, b.ability).stacks = stacks;
    notifyListeners();
  }

  void clear(String hero) {
    if (_settings.remove(hero) != null) notifyListeners();
  }

  /// [hero]'s switched-on buffs that can be learned at [heroLevel].
  Iterable<(AbilityData, AbilityBuff, int)> _active(HeroData hero, GameData data, int heroLevel) sync* {
    for (final key in hero.abilityKeys) {
      final b = abilityBuffByKey[key];
      final a = data.abilities[key];
      if (b == null || a == null || !isOn(hero.key, b)) continue;
      final level = levelFor(hero.key, a, b, heroLevel, ultimate: isUltimate(hero, key, data));
      if (level > 0) yield (a, b, level);
    }
  }

  int activeCount(HeroData hero, GameData data, int heroLevel) => _active(hero, data, heroLevel).length;

  /// Whether talent [t] changes [hero]'s stats at [heroLevel]: a stat
  /// talent once reached, or one improving an ability that's ticked and
  /// learnable.
  bool talentCounts(Talent t, HeroData hero, GameData data, int heroLevel) {
    if (t.heroLevel > heroLevel) return false;
    if (t.bonus.isNotEmpty) return true;
    final b = improvedBuff(t, hero, data);
    return b != null && _active(hero, data, heroLevel).any((active) => active.$2 == b);
  }

  /// The stat changes of [hero]'s switched-on buffs, with the [talents]
  /// that improve them.
  List<StatMod> modsFor(HeroData hero, GameData data, int heroLevel, List<Talent> talents) => [
        for (final (a, b, level) in _active(hero, data, heroLevel))
          ...buffMods(a, b,
              level: level,
              stacks: stacksFor(hero.key, a, b, level, talents: talents, heroLevel: heroLevel),
              talents: talents,
              heroLevel: heroLevel),
      ];
}

final buffPicks = BuffPicks();

/// Skill points spent on the Attribute Bonus (+2 to all attributes each,
/// up to 7, from level 2 since patch 7.38), per hero. Not in the game data.
/// The default is the points left after maxing abilities (15 points), so
/// none before 16 and all 7 at 22, matching the ability levels hero pages
/// assume; the page can change it.
class AttributePoints extends ChangeNotifier {
  static const maxPoints = 7;
  static const perPoint = 2;

  /// Points the ability levels leave: abilities take 15 (4 + 4 + 4 + 3).
  static int defaultAt(int level) => (level - 15).clamp(0, maxPoints);

  /// The most a hero can have at [level]: one point per level from 2.
  static int maxAt(int level) => (level - 1).clamp(0, maxPoints);

  final _picked = <String, int>{};

  int pointsFor(String hero, int level) => (_picked[hero] ?? defaultAt(level)).clamp(0, maxAt(level));

  bool isDefault(String hero) => !_picked.containsKey(hero);

  void set(String hero, int points) {
    _picked[hero] = points;
    notifyListeners();
  }

  void reset(String hero) {
    if (_picked.remove(hero) != null) notifyListeners();
  }

  /// The stat change for [hero] at [level]: +2 per point to all attributes.
  List<StatMod> modsFor(String hero, int level) {
    final points = pointsFor(hero, level);
    return points == 0 ? const [] : [StatMod(StatOp.add, points * perPoint, stat: 'all')];
  }
}

final attributePoints = AttributePoints();

/// Everything set for [hero] at [level] that changes its stats besides
/// talents: ability buffs, attribute points and items.
List<StatMod> heroMods(HeroData hero, GameData data, int level, List<Talent> talents) => [
      ...buffPicks.modsFor(hero, data, level, talents),
      ...attributePoints.modsFor(hero.key, level),
      ...itemPicks.modsFor(hero, data),
    ];

/// The hero's abilities that change stats: on/off, level, and stacks.
class _BuffList extends StatelessWidget {
  const _BuffList({required this.hero, required this.data, required this.level});
  final HeroData hero;
  final GameData data;
  final int level;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final rows = <Widget>[];
    for (final key in hero.abilityKeys) {
      final b = abilityBuffByKey[key];
      final a = data.abilities[key];
      if (b == null || a == null) continue;
      final ultimate = isUltimate(hero, key, data);
      final max = maxBuffLevel(a, b, level, ultimate: ultimate);
      final on = buffPicks.isOn(hero.key, b);
      final abilityLevel = buffPicks.levelFor(hero.key, a, b, level, ultimate: ultimate);
      final kind = switch (b.kind) {
        BuffKind.passive => 'Passive',
        BuffKind.active => 'When cast',
        BuffKind.condition => b.condition!,
        BuffKind.stacks => 'Per stack',
      };
      // Levels a hero can learn (Elder Dragon Form's 4th comes from
      // Aghanim's Scepter).
      final levels = buffLevels(a, b).clamp(1, ultimate ? 3 : 4);
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Checkbox(
            key: ValueKey('buff:${b.ability}'),
            value: on && max > 0,
            onChanged: max == 0 ? null : (v) => buffPicks.setOn(hero.key, b, v ?? false),
          ),
          GameImage(a.img, width: 26, height: 26, radius: 4),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              Text(max == 0 ? 'Learnable from level 6' : kind, style: t.bodySmall),
            ]),
          ),
          if (b.kind == BuffKind.stacks && max > 0) ...[
            _Stepper(
              value: buffPicks.stacksFor(hero.key, a, b, abilityLevel,
                  talents: talentPicks.counted(hero, level), heroLevel: level),
              max: buffMaxStacks(a, b, abilityLevel, talents: talentPicks.counted(hero, level), heroLevel: level) ?? 0,
              label: 'stacks',
              onChanged: (v) {
                buffPicks.setStacks(hero.key, b, v);
                if (!on) buffPicks.setOn(hero.key, b, true);
              },
            ),
            const SizedBox(width: 12),
          ],
          // Ability level, when it has more than one.
          if (levels > 1)
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var l = 1; l <= levels; l++)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Tooltip(
                    message: l <= max ? 'Level $l' : 'Not learnable at hero level $level',
                    waitDuration: const Duration(milliseconds: 500),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: l <= max ? () => buffPicks.setLevel(hero.key, b, l) : null,
                      child: Container(
                        width: 24,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: l == abilityLevel && max > 0 ? TomeColors.mana.withValues(alpha: 0.25) : null,
                          border: Border.all(color: l <= max ? TomeColors.border : Colors.transparent),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('$l',
                            style: TextStyle(
                              fontSize: 12,
                              color: l <= max ? TomeColors.text : TomeColors.textMuted.withValues(alpha: 0.5),
                            )),
                      ),
                    ),
                  ),
                ),
            ]),
        ]),
      ));
    }
    return InfoCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ...rows,
        const SizedBox(height: 6),
        Text(
          'Ticked abilities count in the stats above, at the level shown (the highest the hero can have, '
          'or pick a lower one). Values come from the game data.',
          style: t.bodySmall,
        ),
      ]),
    );
  }
}

/// Skill points in the Attribute Bonus, under the level slider.
class _AttributePointsRow extends StatelessWidget {
  const _AttributePointsRow({required this.hero, required this.level});
  final HeroData hero;
  final int level;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final points = attributePoints.pointsFor(hero.key, level);
    final max = AttributePoints.maxAt(level);
    return Tooltip(
      message: 'Skill points spent on +2 to all attributes instead of abilities (up to 7, from level 2). '
          'By default, the points left after maxing abilities.',
      waitDuration: const Duration(milliseconds: 700),
      child: Row(children: [
        Text('ATTRIBUTE BONUS', style: t.labelSmall),
        const SizedBox(width: 8),
        Text(points == 0 ? '' : '+${points * AttributePoints.perPoint} all attributes',
            style: const TextStyle(fontSize: 12.5, color: TomeColors.agility, fontWeight: FontWeight.w600)),
        const Spacer(),
        if (!attributePoints.isDefault(hero.key))
          TextButton(onPressed: () => attributePoints.reset(hero.key), child: const Text('Default')),
        _Stepper(
          value: points,
          max: max,
          label: 'points',
          onChanged: (v) => attributePoints.set(hero.key, v),
        ),
      ]),
    );
  }
}

/// "− 10 / 10 stacks +".
class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.max, required this.label, required this.onChanged});
  final int value;
  final int max;
  final String label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, int to, String tip) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          onPressed: to < 0 || to > max ? null : () => onChanged(to),
          icon: Icon(icon),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      button(Icons.remove, value - 1, 'Fewer'),
      Text('$value / $max $label', style: const TextStyle(fontSize: 12.5)),
      button(Icons.add, value + 1, 'More'),
    ]);
  }
}

/// Talents picked per hero, and which of them a hero has at a level. As in
/// the game: one talent per tier (10, 15, 20, 25); the skill points at 27,
/// 28, 29 and 30 learn the other ones, so at 30 a hero has all eight.
/// Shared by the hero page and comparisons; kept while Tome runs.
class TalentPicks extends ChangeNotifier {
  /// In the order picked: the first of a tier is its main pick.
  final _picks = <String, Set<Talent>>{};

  /// Hero levels whose skill point can learn a second talent of a tier.
  static const extraTalentLevels = [27, 28, 29, 30];

  /// Second talents allowed at [level].
  static int extraTalents(int level) => extraTalentLevels.where((l) => l <= level).length;

  List<Talent> of(String hero) => [...?_picks[hero]];

  bool isPicked(String hero, Talent t) => _picks[hero]?.contains(t) ?? false;

  /// Picks [t], or unpicks it. Below level 27 picking replaces the other
  /// talent of its tier; from 27 both can be picked.
  void toggle(String hero, Talent t, {int level = 1}) {
    final picks = _picks.putIfAbsent(hero, () => {});
    if (!picks.remove(t)) {
      if (extraTalents(level) == 0) picks.removeWhere((p) => p.level == t.level);
      picks.add(t);
    }
    notifyListeners();
  }

  /// The talents [hero] has at [level]: every tier's first pick once
  /// reached, then second picks (lowest tier first) while there are skill
  /// points from 27 on; at 30, all of them.
  List<Talent> counted(HeroData hero, int level) {
    if (level >= HeroData.maxLevel) return hero.talents;
    final picks = _picks[hero.key] ?? const <Talent>{};
    var extra = extraTalents(level);
    final out = <Talent>[];
    for (final tier in [1, 2, 3, 4]) {
      final inTier = picks.where((t) => t.level == tier).toList();
      if (inTier.isEmpty || inTier.first.heroLevel > level) continue;
      out.add(inTier.first);
      if (inTier.length > 1 && extra > 0) {
        out.add(inTier[1]);
        extra--;
      }
    }
    return out;
  }

  void clear(String hero) {
    if (_picks.remove(hero) != null) notifyListeners();
  }
}

final talentPicks = TalentPicks();

/// The level hero pages show stats for. Shared by all heroes, so moving
/// from one hero to another compares them at the same level.
final heroLevel = ValueNotifier<int>(1);

class LevelSlider extends StatelessWidget {
  const LevelSlider(this.level, {super.key});

  final int level;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Tooltip(
      message: 'From levelling, and the talents and abilities you set below; items are not counted',
      waitDuration: const Duration(milliseconds: 700),
      child: Row(children: [
        Text('LEVEL', style: t.labelSmall),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              value: level.toDouble(),
              min: 1,
              max: HeroData.maxLevel.toDouble(),
              divisions: HeroData.maxLevel - 1,
              label: '$level',
              onChanged: (v) => heroLevel.value = v.round(),
            ),
          ),
        ),
        SizedBox(
          width: 28,
          child: Text('$level', textAlign: TextAlign.right, style: t.titleMedium),
        ),
      ]),
    );
  }
}

/// A role's level as three same-size dots, the first [level] filled.
/// (Drawn, not "●○" text: the two glyphs come from different fonts and
/// render at different sizes.)
class _RoleDots extends StatelessWidget {
  const _RoleDots(this.level, {this.color = TomeColors.textMuted});

  final int level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 3; i++)
        Container(
          width: 7,
          height: 7,
          margin: EdgeInsets.only(left: i == 0 ? 0 : 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: i < level ? color : Colors.transparent,
            border: Border.all(color: color, width: 1.2),
          ),
        ),
    ]);
  }
}

const _statMark = WidgetSpan(
  alignment: PlaceholderAlignment.middle,
  child: Icon(Icons.bar_chart, size: 14, color: TomeColors.gold),
);

class _TalentTree extends StatelessWidget {
  const _TalentTree({required this.hero, required this.data, required this.level, required this.picked});
  final HeroData hero;
  final GameData data;
  final int level;
  final List<Talent> picked;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final byLevel = <int, List<Talent>>{};
    for (final tl in hero.talents) {
      byLevel.putIfAbsent(tl.level, () => []).add(tl);
    }
    final levels = byLevel.keys.toList()..sort((a, b) => b.compareTo(a));

    Widget side(Talent? tl, TextAlign align) {
      if (tl == null) return const Expanded(child: SizedBox());
      final isPicked = talentPicks.isPicked(hero.key, tl);
      // Learned at this level: picked and reached, a second pick with a
      // skill point for it (27-30), or anything at 30. [picked] is that list.
      final learned = picked.contains(tl);
      final reached = tl.heroLevel <= level;
      // Stat talents, and talents that improve a ticked ability below.
      final improvesBuff = tl.bonus.isEmpty && talentImprovesBuff(tl, hero, data);
      final counts = tl.bonus.isNotEmpty || improvesBuff;
      final tip = switch ((counts, learned, isPicked)) {
        (false, true, _) => 'Learned. Changes an ability: not counted in the stats above',
        (false, false, _) => 'Changes an ability: not counted in the stats above',
        (true, true, _) when improvesBuff => 'Counted while its ability is ticked below',
        (true, true, _) => 'Counted in the stats above',
        (true, false, true) when !reached => 'Counted from level ${tl.heroLevel}: move the level slider up',
        (true, false, true) => 'Both talents of a tier need the skill points at 27, 28, 29 and 30',
        (true, false, false) => level >= TalentPicks.extraTalentLevels.first
            ? 'Pick to add it to the stats above (from 27, both talents of a tier can be picked)'
            : 'Pick to add it to the stats above',
      };
      return Expanded(
        child: Tooltip(
          message: tip,
          waitDuration: const Duration(milliseconds: 500),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => talentPicks.toggle(hero.key, tl, level: level),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              // Gold when learned; faint gold when picked but not yet.
              decoration: BoxDecoration(
                color: learned
                    ? TomeColors.gold.withValues(alpha: 0.14)
                    : isPicked
                        ? TomeColors.gold.withValues(alpha: 0.06)
                        : null,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: learned
                      ? TomeColors.gold.withValues(alpha: 0.8)
                      : isPicked
                          ? TomeColors.gold.withValues(alpha: 0.35)
                          : Colors.transparent,
                ),
              ),
              child: Text.rich(
                TextSpan(children: [
                  // A chart mark on talents that change the stats, on the
                  // side facing the level.
                  if (counts && align == TextAlign.left) ...[_statMark, const TextSpan(text: ' ')],
                  TextSpan(text: tl.name),
                  if (counts && align == TextAlign.right) ...[const TextSpan(text: ' '), _statMark],
                ]),
                textAlign: align,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isPicked && !learned ? TomeColors.textMuted : TomeColors.text,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return InfoCard(
      child: Column(children: [
        for (final lvl in levels)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              side(byLevel[lvl]!.first, TextAlign.right),
              Container(
                width: 40,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                padding: const EdgeInsets.symmetric(vertical: 3),
                decoration: BoxDecoration(color: TomeColors.surfaceHigh, borderRadius: BorderRadius.circular(12)),
                alignment: Alignment.center,
                child: Text('${5 + lvl * 5}', style: const TextStyle(color: TomeColors.gold, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
              side(byLevel[lvl]!.length > 1 ? byLevel[lvl]![1] : null, TextAlign.left),
            ]),
          ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Text(
              level >= HeroData.maxLevel
                  ? 'At level 30 a hero has all eight talents. Ones marked with a chart add to the stats; '
                      'the rest change abilities.'
                  : 'Click a talent to pick it; from level 27 the other talent of a tier can be picked too, and '
                      'at 30 all count. Ones marked with a chart add to the stats; the rest change abilities.',
              style: t.bodySmall,
            ),
          ),
          if (talentPicks.of(hero.key).isNotEmpty)
            TextButton(
              onPressed: () => talentPicks.clear(hero.key),
              child: const Text('Clear'),
            ),
        ]),
      ]),
    );
  }
}

// --------------------------------------------------------------- Abilities

/// One Aghanim's Scepter or Shard upgrade: the item icon, what it is, and
/// what it does. [showSkill] names the ability, for use outside its card.
class _AghsNote extends StatelessWidget {
  const _AghsNote({required this.upgrade, required this.data, this.showSkill = false});

  final AghsUpgrade upgrade;
  final GameData data;
  final bool showSkill;

  @override
  Widget build(BuildContext context) {
    final u = upgrade;
    final what = u.newSkill ? 'New ability' : 'Upgrade';
    final title = showSkill && u.skillName.isNotEmpty ? '${u.kind.label} · $what: ${u.skillName}' : '${u.kind.label} · $what';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        GameImage(data.items[u.kind.itemKey]?.img, width: 26, height: 19, radius: 3),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: const TextStyle(color: TomeColors.mana, fontWeight: FontWeight.w600, fontSize: 12.5)),
        ),
      ]),
      const SizedBox(height: 6),
      Text(u.description, style: Theme.of(context).textTheme.bodyMedium),
    ]);
  }
}

class _AbilityCard extends StatelessWidget {
  const _AbilityCard({
    required this.ability,
    required this.data,
    this.onTapTitle,
    this.onSearch,
    this.talents = const [],
  });

  final AbilityData ability;
  final GameData data;
  final VoidCallback? onTapTitle;
  final SearchFor? onSearch;

  /// The talents the hero has learned at the slider's level; the ones
  /// about this ability show their change in green.
  final List<Talent> talents;

  @override
  Widget build(BuildContext context) {
    final a = ability;
    final t = Theme.of(context).textTheme;
    // Learned talents about this ability, by what they change.
    final changes = talentChanges(a, talents);
    String? changeOf(String target) {
      final texts = [for (final c in changes) if (c.target == target) c.text];
      return texts.isEmpty ? null : texts.join(' ');
    }

    Widget? green(String? text) => text == null
        ? null
        : Text(text, style: const TextStyle(fontSize: 12, color: TomeColors.agility, fontWeight: FontWeight.w700));
    final shown = {for (final at in a.attribs) at.label.toLowerCase()};
    // Values the card hides (cast range, some durations) appear once a
    // learned talent changes them.
    final hiddenChanged = {
      for (final c in changes)
        if (c.target case final target? when !shown.contains(target) && a.values.containsKey(target)) target,
    };
    String titleCase(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
    final meta = <(String, String)>[
      if (a.behavior.isNotEmpty) ('Ability', a.behavior.join(', ')),
      if (a.targetTeam != null) ('Affects', a.targetTeam!),
      if (a.damageType != null) ('Damage type', a.damageType!),
      if (a.piercesSpellImmunity != null) ('Pierces debuff immunity', a.piercesSpellImmunity!),
      if (a.dispellable != null) ('Dispellable', a.dispellable!),
    ];

    return InfoCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Click the icon to hear the hero use the ability.
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => playVoiceFor(EntryRef(EntryKind.ability, a.key)),
              child: GameImage(a.img, width: 44, height: 44),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              InkWell(
                onTap: onTapTitle == null
                    ? null
                    : () {
                        playVoiceFor(EntryRef(EntryKind.ability, a.key));
                        onTapTitle!();
                      },
                child: Text(a.name, style: t.titleMedium),
              ),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, children: [
                if (a.isInnate) const Pill('Innate', color: TomeColors.gold),
                if (a.cooldown != null)
                  Pill('CD ${a.cooldown}',
                      leading: const Icon(Icons.schedule, size: 13, color: TomeColors.textMuted),
                      trailing: green(changeOf('cooldown'))),
                if (a.manaCost != null)
                  Pill('Mana ${a.manaCost}', color: TomeColors.mana, trailing: green(changeOf('mana'))),
                if (a.healthCost != null) Pill('Health ${a.healthCost}', color: TomeColors.strength),
              ]),
            ]),
          ),
        ]),
        if (a.description != null) ...[
          const SizedBox(height: 10),
          Text(a.description!, style: t.bodyMedium),
        ],
        MechanicTags(abilityMechanics(a), onSearch: onSearch),
        for (final u in a.aghs)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: TomeColors.mana.withValues(alpha: 0.08),
              border: Border.all(color: TomeColors.mana.withValues(alpha: 0.35)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: _AghsNote(upgrade: u, data: data),
          ),
        if (meta.isNotEmpty || a.attribs.isNotEmpty || hiddenChanged.isNotEmpty) ...[
          const SizedBox(height: 10),
          // As in hero stats: the data's value in white, the talent's
          // change in green after it ("60 / 80 / 100 / 120 +40").
          StatGrid(
            [
              ...meta,
              for (final at in a.attribs) (at.label, at.value),
              for (final h in hiddenChanged) (titleCase(h), joinLevels(a.values[h]) ?? ''),
            ],
            bonuses: {
              for (final at in a.attribs) at.label: ?changeOf(at.label.toLowerCase()),
              for (final h in hiddenChanged) titleCase(h): ?changeOf(h),
            },
          ),
        ],
        // Every learned talent about this ability, including ones with no
        // number on the card ("+1 Multishot Arrow Per Wave").
        if (changes.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Talents: ', style: TextStyle(color: TomeColors.textMuted)),
              TextSpan(text: {for (final c in changes) c.talent.name}.join('  ·  ')),
            ]),
            style: const TextStyle(fontSize: 12, color: TomeColors.gold),
          ),
        ],
      ]),
    );
  }
}

class _AbilityDetail extends StatelessWidget {
  const _AbilityDetail({required this.ability, required this.data, required this.onOpen, this.onSearch});

  final AbilityData ability;
  final GameData data;
  final OpenRef onOpen;
  final SearchFor? onSearch;

  @override
  Widget build(BuildContext context) {
    final hero = data.heroes[ability.heroKey];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (hero != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Pill(
            hero.name,
            color: TomeColors.attribute(hero.primaryAttr),
            leading: GameImage(hero.icon, width: 18, height: 18, radius: 9),
            onTap: () {
              playVoiceFor(EntryRef(EntryKind.hero, hero.key));
              onOpen(EntryRef(EntryKind.hero, hero.key));
            },
          ),
        ),
      // With the talents the hero page has learned at its level.
      ListenableBuilder(
        listenable: Listenable.merge([heroLevel, talentPicks]),
        builder: (context, _) => _AbilityCard(
          ability: ability,
          data: data,
          onSearch: onSearch,
          talents: hero == null ? const [] : talentPicks.counted(hero, heroLevel.value),
        ),
      ),
      RecentChanges.ability(ability, data),
      if (ability.lore != null) ...[
        const SectionTitle('Lore'),
        Text(ability.lore!, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
      ],
    ]);
  }
}

// ------------------------------------------------------------------- Items

class _ItemDetail extends StatelessWidget {
  const _ItemDetail({required this.item, required this.data, required this.onOpen, this.onSearch});

  final ItemData item;
  final GameData data;
  final OpenRef onOpen;
  final SearchFor? onSearch;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final components = item.components.map((k) => data.items[k]).whereType<ItemData>().toList();
    final usedIn = item.usedIn.map((k) => data.items[k]).whereType<ItemData>().toList();

    Widget itemPill(ItemData i) => Pill(
          i.cost > 0 ? '${i.name} · ${i.cost}' : i.name,
          color: TomeColors.itemQuality(i.quality),
          leading: GameImage(i.img, width: 26, height: 19, radius: 3),
          onTap: () => onOpen(EntryRef(EntryKind.item, i.key)),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GameImage(item.img, width: 88, height: 64, radius: 8),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name, style: t.headlineSmall?.copyWith(color: TomeColors.itemQuality(item.quality) == TomeColors.textMuted ? TomeColors.text : TomeColors.itemQuality(item.quality))),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              if (item.cost > 0)
                Pill('${item.cost} gold', color: TomeColors.gold, leading: const Icon(Icons.monetization_on, size: 14, color: TomeColors.gold))
              else
                const Pill('Neutral or special item'),
              if (item.cooldown != null)
                Pill('CD ${item.cooldown}', leading: const Icon(Icons.schedule, size: 13, color: TomeColors.textMuted)),
              if (item.manaCost != null) Pill('Mana ${item.manaCost}', color: TomeColors.mana),
              if (item.healthCost != null) Pill('Health ${item.healthCost}', color: TomeColors.strength),
            ]),
          ]),
        ),
      ]),
      MechanicTags(itemMechanics(item), onSearch: onSearch),
      if (item.bonuses.isNotEmpty) ...[
        const SectionTitle('Bonuses'),
        for (final b in item.bonuses)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(b, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
      ],
      if (item.effects.isNotEmpty) ...[
        const SectionTitle('Effects'),
        for (final e in item.effects)
          InfoCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (e.type.isNotEmpty) ...[
                  Pill(e.type[0].toUpperCase() + e.type.substring(1),
                      color: e.type == 'active' ? TomeColors.accent : TomeColors.textMuted),
                  const SizedBox(width: 8),
                ],
                Expanded(child: Text(e.title, style: t.titleMedium)),
              ]),
              if (e.description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(e.description, style: t.bodyMedium),
              ],
            ]),
          ),
      ],
      if (item.notes != null) ...[
        const SectionTitle('Notes'),
        Text(item.notes!, style: t.bodyMedium),
      ],
      if (components.isNotEmpty) ...[
        const SectionTitle('Built from'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final c in components) itemPill(c)]),
      ],
      if (usedIn.isNotEmpty) ...[
        const SectionTitle('Builds into'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final u in usedIn) itemPill(u)]),
      ],
      RecentChanges.item(item, data),
      if (item.lore != null) ...[
        const SectionTitle('Lore'),
        Text(item.lore!, style: t.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
      ],
    ]);
  }
}

/// What an ability or item does, as tags ("Stun", "Pierces debuff
/// immunity"). Clicking one searches for everything else that does it.
/// Damage type and behaviour are left out: the stats already show them.
class MechanicTags extends StatelessWidget {
  const MechanicTags(this.ids, {super.key, this.onSearch});

  final Set<String> ids;
  final SearchFor? onSearch;

  static const _hidden = {'pure', 'magical', 'physical', 'passive', 'autocast', 'channeled'};

  @override
  Widget build(BuildContext context) {
    final shown = [for (final m in mechanics) if (ids.contains(m.id) && !_hidden.contains(m.id)) m];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (final m in shown)
          Tooltip(
            message: 'Find everything with ${m.label.toLowerCase()}',
            waitDuration: const Duration(milliseconds: 500),
            child: Pill(
              m.label,
              color: TomeColors.mana,
              onTap: onSearch == null ? null : () => onSearch!(m.words.first),
            ),
          ),
      ]),
    );
  }
}
