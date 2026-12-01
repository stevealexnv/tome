import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'theme.dart';
import 'widgets.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _date(DateTime d) {
  final l = d.toLocal();
  return '${l.day} ${_months[l.month - 1]} ${l.year}';
}

/// "Recent changes": what Valve's last few patches changed for a hero,
/// item or ability, newest patch first.
class RecentChanges extends StatelessWidget {
  const RecentChanges._({required this.data, this.hero, this.notes, this.onOpen});

  /// A hero's own notes, talents and abilities (each ability under its name).
  factory RecentChanges.hero(HeroData hero, GameData data, {required void Function(EntryRef) onOpen}) =>
      RecentChanges._(data: data, hero: hero, onOpen: onOpen);

  factory RecentChanges.item(ItemData item, GameData data) =>
      RecentChanges._(data: data, notes: data.itemChanges(item));

  factory RecentChanges.ability(AbilityData ability, GameData data) =>
      RecentChanges._(data: data, notes: data.abilityChanges(ability));

  final GameData data;
  final HeroData? hero;
  final List<(PatchNotes, List<PatchNote>)>? notes;
  final void Function(EntryRef)? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    // Nothing downloaded yet (the first update check fetches them).
    if (data.patchNotes.isEmpty) return const SizedBox.shrink();
    final patches = data.patchNotes.map((p) => p.patch).join(', ');

    final blocks = <Widget>[];
    if (hero case final h?) {
      for (final (p, c) in data.heroChanges(h)) {
        blocks.add(_PatchBlock(p, children: [
          ..._notes(c.hero),
          if (c.talents.isNotEmpty) ...[
            _Sub('Talents'),
            ..._notes(c.talents),
          ],
          for (final a in c.abilities) ...[
            _AbilityHeader(a, data, onOpen),
            ..._notes(a.notes),
          ],
        ]));
      }
    } else {
      for (final (p, n) in notes ?? const <(PatchNotes, List<PatchNote>)>[]) {
        blocks.add(_PatchBlock(p, children: _notes(n)));
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionTitle('Recent changes'),
      if (blocks.isEmpty)
        Text('No changes in $patches.', style: t.bodySmall)
      else
        ...blocks,
    ]);
  }

  static List<Widget> _notes(List<PatchNote> notes) => [for (final n in notes) _NoteLine(n)];
}

class _PatchBlock extends StatelessWidget {
  const _PatchBlock(this.patch, {required this.children});
  final PatchNotes patch;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => InfoCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(patch.patch, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: TomeColors.gold)),
            const SizedBox(width: 8),
            Text(_date(patch.released), style: Theme.of(context).textTheme.bodySmall),
          ]),
          const SizedBox(height: 6),
          ...children,
        ]),
      );
}

class _Sub extends StatelessWidget {
  const _Sub(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 2),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      );
}

class _AbilityHeader extends StatelessWidget {
  const _AbilityHeader(this.changes, this.data, this.onOpen);
  final AbilityChanges changes;
  final GameData data;
  final void Function(EntryRef)? onOpen;

  @override
  Widget build(BuildContext context) {
    final a = data.abilities[changes.abilityKey];
    final name = a?.name ?? _guessName(changes.abilityKey) ?? 'Ability';
    final label = Row(mainAxisSize: MainAxisSize.min, children: [
      if (a != null) ...[GameImage(a.img, width: 20, height: 20, radius: 3), const SizedBox(width: 6)],
      Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
    ]);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: a == null || onOpen == null
          ? label
          : InkWell(onTap: () => onOpen!(EntryRef(EntryKind.ability, a.key)), child: label),
    );
  }

  /// "axe_counter_helix" -> "Counter Helix", for abilities Tome doesn't
  /// show (removed ones, or hidden parts of an ability).
  static String? _guessName(String? key) {
    if (key == null) return null;
    final words = key.split('_');
    final rest = words.length > 1 ? words.skip(1) : words;
    return rest.map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
  }
}

class _NoteLine extends StatelessWidget {
  const _NoteLine(this.note);
  final PatchNote note;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final aghs = switch (note.aghanims) {
      'scepter' => "Aghanim's Scepter: ",
      'shard' => "Aghanim's Shard: ",
      _ => null,
    };
    return Padding(
      padding: EdgeInsets.only(left: 14.0 * (note.indent - 1), top: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(note.indent > 1 ? '–  ' : '•  ', style: t.bodySmall),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              if (aghs != null)
                TextSpan(text: aghs, style: const TextStyle(color: TomeColors.mana, fontWeight: FontWeight.w600)),
              TextSpan(text: note.text),
            ]), style: const TextStyle(fontSize: 13)),
            if (note.info != null) Text(note.info!, style: t.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
          ]),
        ),
      ]),
    );
  }
}
