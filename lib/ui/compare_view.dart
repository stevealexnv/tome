// Two heroes side by side at the same level ("axe vs sven" in search, or
// Compare on a hero page). The better value in each row is highlighted.

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../search/search_index.dart' show normalize;
import 'detail_view.dart';
import 'item_slots.dart' show itemPicks;
import 'theme.dart';
import 'widgets.dart';

/// One compared row: which number, how to show it, and which way is better
/// (null: neither, like attack range).
class _Row {
  const _Row(this.label, this.key,
      {this.decimals = 0, this.higherIsBetter = true, this.floor = false, this.suffix = '', this.onlyIfSet = false});

  /// Hidden when both heroes have 0.
  final bool onlyIfSet;
  final String label;
  final String key;
  final int decimals;
  final bool? higherIsBetter;

  /// Shown rounded down, as the game does for attributes and damage.
  final bool floor;
  final String suffix;

  /// The number as shown, without [suffix] (compared to find the better).
  String number(num v) {
    if (floor) return '${v.floor()}';
    if (decimals == 0) return '${v.round()}';
    return v.toStringAsFixed(decimals);
  }
}

const _attributes = [
  _Row('Strength', 'str', floor: true),
  _Row('Agility', 'agi', floor: true),
  _Row('Intelligence', 'int', floor: true),
];

const _rows = [
  _Row('Health', 'health'),
  _Row('Health regen', 'health_regen', decimals: 2),
  _Row('Mana', 'mana'),
  _Row('Mana regen', 'mana_regen', decimals: 2),
  _Row('Armor', 'armor', decimals: 1),
  _Row('Magic resistance', 'magic_resistance', suffix: '%', decimals: 1),
  // Only when an ability gives one of them some.
  _Row('Evasion', 'evasion', suffix: '%', decimals: 1, onlyIfSet: true),
  _Row('Status resistance', 'status_resistance', suffix: '%', decimals: 1, onlyIfSet: true),
  _Row('Lifesteal', 'lifesteal', suffix: '%', onlyIfSet: true),
  _Row('Attack damage (min)', 'damage_min', floor: true),
  _Row('Attack damage (max)', 'damage_max', floor: true),
  _Row('Attack speed', 'attack_speed'),
  _Row('Attacks per second', 'attacks_per_second', decimals: 2),
  _Row('Base attack time', 'bat', decimals: 2, higherIsBetter: false),
  _Row('Attack point', 'attack_point', decimals: 2, higherIsBetter: false),
  _Row('Attack range', 'attack_range', higherIsBetter: null),
  _Row('Move speed', 'move_speed'),
  _Row('Turn rate', 'turn_rate', decimals: 2),
  _Row('Day vision', 'day_vision'),
  _Row('Night vision', 'night_vision'),
];

class HeroCompare extends StatelessWidget {
  const HeroCompare({super.key, required this.a, required this.b, required this.data, required this.onOpen});

  final HeroData a;
  final HeroData b;
  final GameData data;
  final OpenRef onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;

    Future<void> replace({required bool first}) async {
      final picked = await pickHero(context, data, exclude: first ? b.key : a.key);
      if (picked == null) return;
      onOpen(first ? EntryRef.compare(picked, b.key) : EntryRef.compare(a.key, picked));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // In the same columns as the numbers below.
      _Line(
        label: '',
        labelWidget: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => onOpen(EntryRef.compare(b.key, a.key)),
            icon: const Icon(Icons.swap_horiz, size: 18),
            label: const Text('Swap'),
            style: TextButton.styleFrom(foregroundColor: TomeColors.textMuted),
          ),
        ),
        a: _Header(hero: a, onOpen: onOpen, onChange: () => replace(first: true)),
        b: _Header(hero: b, onOpen: onOpen, onChange: () => replace(first: false)),
        divider: false,
      ),
      ListenableBuilder(
        listenable: Listenable.merge([heroLevel, talentPicks, buffPicks, attributePoints, itemPicks]),
        builder: (context, _) {
          final level = heroLevel.value;
          // Talents and abilities set on each hero's page count here too.
          final ta = talentPicks.counted(a, level), tb = talentPicks.counted(b, level);
          final va = a.numbersAt(level, talents: ta, mods: heroMods(a, data, level, ta));
          final vb = b.numbersAt(level, talents: tb, mods: heroMods(b, data, level, tb));
          String counted(HeroData h, List<Talent> picked) {
            final n = buffPicks.activeCount(h, data, level);
            final names = [
              for (final t in picked)
                if (buffPicks.talentCounts(t, h, data, level)) t.name,
              if (n > 0) '$n ${n == 1 ? 'ability' : 'abilities'}',
              if (attributePoints.pointsFor(h.key, level) case final p when p > 0) '+${p * 2} all attributes',
              for (final i in itemPicks.itemsOf(h.key, data)) i.name,
            ];
            return names.isEmpty ? '' : '${h.name}: ${names.join(', ')}';
          }

          final talentNote = [counted(a, ta), counted(b, tb)].where((s) => s.isNotEmpty).join('   ·   ');
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 14),
            LevelSlider(level),
            const SectionTitle('Attributes'),
            for (final r in _attributes) _CompareRow(row: r, a: va[r.key], b: vb[r.key]),
            const SectionTitle('Stats'),
            if (talentNote.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('Counting $talentNote', style: t.bodySmall?.copyWith(color: TomeColors.gold)),
              ),
            for (final r in _rows)
              if ((va.containsKey(r.key) || vb.containsKey(r.key)) &&
                  !(r.onlyIfSet && (va[r.key] ?? 0) == 0 && (vb[r.key] ?? 0) == 0))
                _CompareRow(row: r, a: va[r.key], b: vb[r.key]),
            const SectionTitle('Roles'),
            _TextRow('Primary attribute', a.primaryAttrName, b.primaryAttrName),
            _TextRow('Attack type', a.attackType, b.attackType),
            if (a.complexity != null || b.complexity != null)
              _TextRow('Complexity', '${a.complexity ?? '?'} of 3', '${b.complexity ?? '?'} of 3'),
            for (final role in {...a.roleLevels.keys, ...b.roleLevels.keys})
              _TextRow(role, _level(a.roleLevels[role]), _level(b.roleLevels[role])),
            const SizedBox(height: 10),
            Text(
                'From levelling, and the talents and abilities set on each hero\'s page; items are not counted.',
                style: t.bodySmall),
          ]);
        },
      ),
    ]);
  }

  static String _level(int? l) => l == null ? '–' : '$l of 3';
}

class _Header extends StatelessWidget {
  const _Header({required this.hero, required this.onOpen, required this.onChange});

  final HeroData hero;
  final OpenRef onOpen;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () {
            playVoiceFor(EntryRef(EntryKind.hero, hero.key));
            onOpen(EntryRef(EntryKind.hero, hero.key));
          },
          child: GameImage(hero.img, width: 128, height: 72, radius: 8),
        ),
      ),
      const SizedBox(height: 8),
      Text(hero.name, style: t.titleMedium, overflow: TextOverflow.ellipsis),
      const SizedBox(height: 6),
      Wrap(alignment: WrapAlignment.end, spacing: 6, runSpacing: 6, children: [
        Pill(hero.primaryAttrName, color: TomeColors.attribute(hero.primaryAttr)),
        Pill('Change', leading: const Icon(Icons.edit, size: 13, color: TomeColors.textMuted), onTap: onChange),
      ]),
    ]);
  }
}

class _CompareRow extends StatelessWidget {
  const _CompareRow({required this.row, required this.a, required this.b});

  final _Row row;
  final num? a;
  final num? b;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    // Compare what's shown, so 2.0 vs 2.04 shown as "2.0" each isn't "better".
    final sa = a == null ? null : row.number(a!), sb = b == null ? null : row.number(b!);
    var better = 0; // -1: a, 1: b
    if (row.higherIsBetter != null && sa != null && sb != null && sa != sb) {
      final aWins = (num.parse(sa) > num.parse(sb)) == row.higherIsBetter;
      better = aWins ? -1 : 1;
    }
    TextStyle style(bool wins) => wins
        ? const TextStyle(fontWeight: FontWeight.w700, color: TomeColors.agility)
        : const TextStyle(color: TomeColors.text);
    return _Line(
      label: row.label,
      a: Text(sa == null ? '–' : '$sa${row.suffix}', style: style(better < 0)),
      b: Text(sb == null ? '–' : '$sb${row.suffix}', style: style(better > 0)),
      labelStyle: t.bodySmall,
    );
  }
}

class _TextRow extends StatelessWidget {
  const _TextRow(this.label, this.a, this.b);
  final String label;
  final String a;
  final String b;

  @override
  Widget build(BuildContext context) => _Line(
        label: label,
        a: Text(a),
        b: Text(b),
        labelStyle: Theme.of(context).textTheme.bodySmall,
      );
}

/// Label on the left, the two heroes' values in columns lined up with
/// their headers.
class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.a,
    required this.b,
    this.labelStyle,
    this.labelWidget,
    this.divider = true,
  });
  final String label;
  final Widget a;
  final Widget b;
  final TextStyle? labelStyle;
  final Widget? labelWidget;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: divider
          ? const BoxDecoration(border: Border(bottom: BorderSide(color: TomeColors.border, width: 0.5)))
          : null,
      child: Row(children: [
        Expanded(flex: 4, child: labelWidget ?? Text(label, style: labelStyle)),
        Expanded(flex: 3, child: Align(alignment: Alignment.centerRight, child: a)),
        const SizedBox(width: 24),
        Expanded(flex: 3, child: Align(alignment: Alignment.centerRight, child: b)),
        const SizedBox(width: 12),
      ]),
    );
  }
}

/// Asks for a hero: type to filter, Enter or click to pick. Returns the
/// hero key, or null if cancelled.
Future<String?> pickHero(BuildContext context, GameData data, {String? exclude}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _HeroPicker(data: data, exclude: exclude),
  );
}

class _HeroPicker extends StatefulWidget {
  const _HeroPicker({required this.data, this.exclude});
  final GameData data;
  final String? exclude;

  @override
  State<_HeroPicker> createState() => _HeroPickerState();
}

class _HeroPickerState extends State<_HeroPicker> {
  String _query = '';

  List<HeroData> get _matches {
    final q = normalize(_query);
    final heroes = widget.data.heroes.values.where((h) => h.key != widget.exclude).toList();
    int rank(HeroData h) {
      final names = [h.name, ...h.aliases].map(normalize);
      if (q.isEmpty) return 1;
      if (names.any((n) => n == q)) return 3;
      if (names.any((n) => n.startsWith(q) || n.split(' ').any((w) => w.startsWith(q)))) return 2;
      if (names.any((n) => n.replaceAll(' ', '').contains(q.replaceAll(' ', '')))) return 1;
      return 0;
    }

    final ranked = [
      for (final h in heroes)
        if (rank(h) > 0) (h, rank(h)),
    ]..sort((x, y) => y.$2 != x.$2 ? y.$2.compareTo(x.$2) : x.$1.name.compareTo(y.$1.name));
    return [for (final (h, _) in ranked) h];
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    return Dialog(
      backgroundColor: TomeColors.surface,
      child: SizedBox(
        width: 360,
        height: 440,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Compare with…', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => _query = v),
              // The matches for what's typed now: Enter can come before the
              // list redraws.
              onSubmitted: (v) {
                _query = v;
                final now = _matches;
                if (now.isNotEmpty) Navigator.of(context).pop(now.first.key);
              },
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: matches.length,
              itemBuilder: (context, i) {
                final h = matches[i];
                return ListTile(
                  dense: true,
                  leading: GameImage(h.icon, width: 28, height: 28, radius: 4),
                  title: Text(h.name),
                  onTap: () => Navigator.of(context).pop(h.key),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
