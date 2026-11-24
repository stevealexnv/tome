import 'package:material_ui/material_ui.dart';

import '../data/mechanics.dart';
import '../data/models.dart';
import '../voice/voice_player.dart';
import 'compare_view.dart';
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
    final abilities = hero.abilityKeys.map((k) => data.abilities[k]).whereType<AbilityData>().toList();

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
      // Attributes and stats at the level picked on the slider.
      ValueListenableBuilder<int>(
        valueListenable: heroLevel,
        builder: (context, level, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 14),
          LevelSlider(level),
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
                    // The game shows whole points (it rounds gains down).
                    Text('${hero.attributeAt(attr, level).floor()}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('  +${fmt(hero.attributes[attr]!.$2)}', style: t.bodySmall),
                  ]),
                ),
              ),
          ]),
          const SectionTitle('Stats'),
          StatGrid([for (final s in hero.statsAt(level)) (s.label, s.value)]),
        ]),
      ),
      const SectionTitle('Abilities'),
      for (final a in abilities)
        _AbilityCard(
          ability: a,
          data: data,
          onTapTitle: () => onOpen(EntryRef(EntryKind.ability, a.key)),
          onSearch: onSearch,
        ),
      // Upgrades show inside the card of the ability they change. These are
      // the few whose ability has no card (new abilities missing from the
      // data, like Broodmother's Spinner's Snare).
      if (hero.aghs.any((u) => u.abilityKey == null)) ...[
        const SectionTitle('Aghanim\'s Scepter and Shard'),
        for (final u in hero.aghs.where((u) => u.abilityKey == null))
          InfoCard(child: _AghsNote(upgrade: u, data: data, showSkill: true)),
      ],
      if (hero.talents.isNotEmpty) ...[
        const SectionTitle('Talents'),
        _TalentTree(talents: hero.talents),
      ],
    ]);
  }
}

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
      message: 'From levelling alone: talents, items and abilities are not counted',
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

class _TalentTree extends StatelessWidget {
  const _TalentTree({required this.talents});
  final List<Talent> talents;

  @override
  Widget build(BuildContext context) {
    final byLevel = <int, List<Talent>>{};
    for (final tl in talents) {
      byLevel.putIfAbsent(tl.level, () => []).add(tl);
    }
    final levels = byLevel.keys.toList()..sort((a, b) => b.compareTo(a));
    return InfoCard(
      child: Column(children: [
        for (final lvl in levels)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Expanded(child: Text(byLevel[lvl]!.first.name, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
              Container(
                width: 40,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                padding: const EdgeInsets.symmetric(vertical: 3),
                decoration: BoxDecoration(color: TomeColors.surfaceHigh, borderRadius: BorderRadius.circular(12)),
                alignment: Alignment.center,
                child: Text('${5 + lvl * 5}', style: const TextStyle(color: TomeColors.gold, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
              Expanded(
                child: Text(byLevel[lvl]!.length > 1 ? byLevel[lvl]![1].name : '', style: const TextStyle(fontSize: 12.5)),
              ),
            ]),
          ),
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
  const _AbilityCard({required this.ability, required this.data, this.onTapTitle, this.onSearch});

  final AbilityData ability;
  final GameData data;
  final VoidCallback? onTapTitle;
  final SearchFor? onSearch;

  @override
  Widget build(BuildContext context) {
    final a = ability;
    final t = Theme.of(context).textTheme;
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
                  Pill('CD ${a.cooldown}', leading: const Icon(Icons.schedule, size: 13, color: TomeColors.textMuted)),
                if (a.manaCost != null)
                  Pill('Mana ${a.manaCost}', color: TomeColors.mana),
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
        if (meta.isNotEmpty || a.attribs.isNotEmpty) ...[
          const SizedBox(height: 10),
          StatGrid([...meta, for (final at in a.attribs) (at.label, at.value)]),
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
      _AbilityCard(ability: ability, data: data, onSearch: onSearch),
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
