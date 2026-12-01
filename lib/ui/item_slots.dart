import 'package:material_ui/material_ui.dart';

import '../data/item_bonuses.dart';
import '../data/models.dart';
import '../search/search_index.dart' show itemAliases, normalize;
import 'theme.dart';
import 'widgets.dart';

/// The items given to each hero on its page: six slots and a neutral one,
/// and which attribute Power Treads is on. Counted in the hero's stats at
/// every level, and in comparisons.
class ItemPicks extends ChangeNotifier {
  static const neutralSlot = inventorySlots; // the seventh

  final _slots = <String, List<String?>>{};
  final _treads = <String, String>{};

  List<String?> slotsOf(String hero) => _slots[hero] ?? List.filled(inventorySlots + 1, null);

  /// The items in [hero]'s slots that are in [data].
  List<ItemData> itemsOf(String hero, GameData data) => [
        for (final k in slotsOf(hero))
          if (k != null && data.items[k] != null) data.items[k]!,
      ];

  void set(String hero, int slot, String? item) {
    final slots = List.of(slotsOf(hero));
    slots[slot] = item;
    if (slots.every((s) => s == null)) {
      _slots.remove(hero);
    } else {
      _slots[hero] = slots;
    }
    notifyListeners();
  }

  void clear(String hero) {
    if (_slots.remove(hero) != null) notifyListeners();
  }

  /// Power Treads' attribute: the hero's primary until changed (Strength
  /// for Universal heroes).
  String treadsOf(HeroData hero) => _treads[hero.key] ?? (hero.primaryAttr == 'all' ? 'str' : hero.primaryAttr);

  void setTreads(String hero, String attr) {
    _treads[hero] = attr;
    notifyListeners();
  }

  List<StatMod> modsFor(HeroData hero, GameData data) =>
      itemMods(hero, itemsOf(hero.key, data), treads: treadsOf(hero));
}

final itemPicks = ItemPicks();

/// The hero page's inventory: click an empty slot to add an item, a full
/// one to change, open or remove it.
class ItemSlots extends StatelessWidget {
  const ItemSlots({super.key, required this.hero, required this.data, required this.onOpen});

  final HeroData hero;
  final GameData data;
  final void Function(EntryRef ref) onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final slots = itemPicks.slotsOf(hero.key);
    final items = itemPicks.itemsOf(hero.key, data);
    final uncounted = [
      for (final i in items)
        for (final line in uncountedLines(i, hero)) '$line (${i.name})',
    ];
    final hasTreads = items.any((i) => choiceItems.contains(i.key));

    Widget slot(int i) {
      final neutral = i == ItemPicks.neutralSlot;
      final item = slots[i] == null ? null : data.items[slots[i]];
      Future<void> choose() async {
        final picked = await pickItem(context, data, neutral: neutral);
        if (picked != null) itemPicks.set(hero.key, i, picked);
      }

      final size = neutral ? const Size(40, 40) : const Size(54, 40);
      final radius = BorderRadius.circular(neutral ? 20 : 6);
      if (item == null) {
        return Tooltip(
          message: neutral ? 'Add a neutral item' : 'Add an item',
          child: InkWell(
            borderRadius: radius,
            onTap: choose,
            child: Container(
              width: size.width,
              height: size.height,
              decoration: BoxDecoration(
                color: TomeColors.surfaceHigh.withValues(alpha: 0.5),
                borderRadius: radius,
                border: Border.all(color: TomeColors.border),
              ),
              child: const Icon(Icons.add, size: 16, color: TomeColors.textMuted),
            ),
          ),
        );
      }
      return PopupMenuButton<String>(
        tooltip: item.name,
        onSelected: (v) => switch (v) {
          'change' => choose(),
          'open' => onOpen(EntryRef(EntryKind.item, item.key)),
          _ => itemPicks.set(hero.key, i, null),
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'change', child: Text('Change')),
          PopupMenuItem(value: 'open', child: Text('Open item page')),
          PopupMenuItem(value: 'remove', child: Text('Remove')),
        ],
        child: ClipRRect(
          borderRadius: radius,
          child: GameImage(item.img, width: size.width, height: size.height, radius: 0),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (var i = 0; i < inventorySlots; i++) slot(i),
        const SizedBox(width: 8),
        slot(ItemPicks.neutralSlot),
        if (items.isNotEmpty)
          TextButton(onPressed: () => itemPicks.clear(hero.key), child: const Text('Clear')),
      ]),
      if (hasTreads)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Text('Power Treads on  ', style: t.bodySmall),
            for (final (attr, label) in const [('str', 'Strength'), ('agi', 'Agility'), ('int', 'Intelligence')])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Pill(
                  label,
                  color: itemPicks.treadsOf(hero) == attr ? TomeColors.attribute(attr) : null,
                  onTap: () => itemPicks.setTreads(hero.key, attr),
                ),
              ),
          ]),
        ),
      if (uncounted.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Not in the stats: ${uncounted.join(', ')}', style: t.bodySmall),
        ),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text("Items' stat bonuses count in the stats above. Actives and auras don't.",
              style: t.bodySmall),
        ),
    ]);
  }
}

/// Asks for an item with stat bonuses (a neutral one for the neutral
/// slot): type to filter, Enter or click to pick. Returns the item key.
Future<String?> pickItem(BuildContext context, GameData data, {bool neutral = false}) => showDialog<String>(
      context: context,
      builder: (_) => _ItemPicker(data: data, neutral: neutral),
    );

class _ItemPicker extends StatefulWidget {
  const _ItemPicker({required this.data, required this.neutral});
  final GameData data;
  final bool neutral;

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  String _query = '';

  late final List<ItemData> _items = [
    for (final i in widget.data.items.values)
      if (canPickItem(i) && isNeutralItem(i) == widget.neutral) i,
  ]..sort((a, b) => a.name.compareTo(b.name));

  List<ItemData> get _matches {
    final q = normalize(_query);
    if (q.isEmpty) return _items;
    int rank(ItemData i) {
      final names = [i.name, ...?itemAliases[i.key]].map(normalize);
      if (names.any((n) => n == q)) return 3;
      if (names.any((n) => n.startsWith(q) || n.split(' ').any((w) => w.startsWith(q)))) return 2;
      if (names.any((n) => n.replaceAll(' ', '').contains(q.replaceAll(' ', '')))) return 1;
      return 0;
    }

    final ranked = [
      for (final i in _items)
        if (rank(i) > 0) (i, rank(i)),
    ]..sort((x, y) => y.$2.compareTo(x.$2));
    return [for (final (i, _) in ranked) i];
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    return Dialog(
      backgroundColor: TomeColors.surface,
      child: SizedBox(
        width: 420,
        height: 480,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: widget.neutral ? 'Neutral item…' : 'Item…',
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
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
                final item = matches[i];
                return ListTile(
                  dense: true,
                  leading: GameImage(item.img, width: 38, height: 28, radius: 4),
                  title: Text(item.name),
                  subtitle: Text(
                    [if (item.cost > 0) '${item.cost} gold', ...item.bonuses.take(3)].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.of(context).pop(item.key),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
