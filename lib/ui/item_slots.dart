import 'package:material_ui/material_ui.dart';

import '../data/item_bonuses.dart';
import '../data/models.dart';
import '../search/search_index.dart' show itemAliases, normalize;
import 'theme.dart';
import 'widgets.dart';

/// The items given to each hero on its page: six slots, a neutral item and
/// its enchantment, each slot's level (enchantment tier, artifact level),
/// and which attribute Power Treads is on. Counted in the hero's stats at
/// every level, and in comparisons.
class ItemPicks extends ChangeNotifier {
  static const neutralSlot = inventorySlots; // the seventh
  static const enchantmentSlot = inventorySlots + 1; // the eighth
  static const slotCount = inventorySlots + 2;

  final _slots = <String, List<String?>>{};
  final _levels = <String, List<int?>>{};
  final _treads = <String, String>{};

  List<String?> slotsOf(String hero) => _slots[hero] ?? List.filled(slotCount, null);

  /// The items in [hero]'s slots that are in [data].
  List<ItemData> itemsOf(String hero, GameData data) => [for (final i in itemsAtLevel(hero, data)) i.item];

  /// The same, with the level each counts at.
  List<ItemAtLevel> itemsAtLevel(String hero, GameData data) {
    final slots = slotsOf(hero);
    return [
      for (var i = 0; i < slots.length; i++)
        if (data.items[slots[i]] case final item?) (item: item, level: levelOf(item, levelAt(hero, i))),
    ];
  }

  /// The level chosen for [slot], or null for the default (1).
  int? levelAt(String hero, int slot) => _levels[hero]?[slot];

  void setLevel(String hero, int slot, int level) {
    (_levels[hero] ??= List.filled(slotCount, null))[slot] = level;
    notifyListeners();
  }

  void set(String hero, int slot, String? item) {
    final slots = List.of(slotsOf(hero));
    slots[slot] = item;
    _levels[hero]?[slot] = null; // a new item starts at level 1
    if (slots.every((s) => s == null)) {
      _slots.remove(hero);
    } else {
      _slots[hero] = slots;
    }
    notifyListeners();
  }

  void clear(String hero) {
    _levels.remove(hero);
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
      itemMods(hero, itemsAtLevel(hero.key, data), treads: treadsOf(hero));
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
      final kind = switch (i) {
        ItemPicks.neutralSlot => ItemSlotKind.neutral,
        ItemPicks.enchantmentSlot => ItemSlotKind.enchantment,
        _ => ItemSlotKind.inventory,
      };
      final round = kind != ItemSlotKind.inventory;
      final item = slots[i] == null ? null : data.items[slots[i]];
      Future<void> choose() async {
        final picked = await pickItem(context, data, kind: kind);
        if (picked != null) itemPicks.set(hero.key, i, picked);
      }

      final size = round ? const Size(40, 40) : const Size(54, 40);
      final radius = BorderRadius.circular(round ? 20 : 6);
      if (item == null) {
        return Tooltip(
          message: switch (kind) {
            ItemSlotKind.neutral => 'Add a neutral item',
            ItemSlotKind.enchantment => 'Add an enchantment',
            ItemSlotKind.inventory => 'Add an item',
          },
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
      final level = levelOf(item, itemPicks.levelAt(hero.key, i));
      final levelWord = kind == ItemSlotKind.enchantment ? 'Tier' : 'Level';
      return PopupMenuButton<String>(
        tooltip: hasLevelChoice(item) ? '${item.name} · $levelWord $level' : item.name,
        onSelected: (v) {
          if (v.startsWith('level')) {
            itemPicks.setLevel(hero.key, i, int.parse(v.substring(5)));
          } else if (v == 'change') {
            choose();
          } else if (v == 'open') {
            onOpen(EntryRef(EntryKind.item, item.key));
          } else {
            itemPicks.set(hero.key, i, null);
          }
        },
        itemBuilder: (_) => [
          if (hasLevelChoice(item))
            for (var l = 1; l <= item.levels; l++)
              CheckedPopupMenuItem(value: 'level$l', checked: l == level, child: Text('$levelWord $l')),
          if (hasLevelChoice(item)) const PopupMenuDivider(),
          const PopupMenuItem(value: 'change', child: Text('Change')),
          const PopupMenuItem(value: 'open', child: Text('Open item page')),
          const PopupMenuItem(value: 'remove', child: Text('Remove')),
        ],
        child: Stack(children: [
          ClipRRect(
            borderRadius: radius,
            child: GameImage(item.img, width: size.width, height: size.height, radius: 0),
          ),
          if (hasLevelChoice(item))
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(color: TomeColors.background.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(4)),
                child: Text('$level', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: TomeColors.gold)),
              ),
            ),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (var i = 0; i < inventorySlots; i++) slot(i),
        const SizedBox(width: 8),
        slot(ItemPicks.neutralSlot),
        slot(ItemPicks.enchantmentSlot),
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
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text("Items' stat bonuses count in the stats above. Actives and auras don't (Assault Cuirass's armor aura, "
              "Black King Bar's active).",
              style: t.bodySmall),
        ),
    ]);
  }
}

/// Which kind of item a slot takes.
enum ItemSlotKind { inventory, neutral, enchantment }

/// Asks for an item with stat bonuses that fits the slot: shop items,
/// neutral artifacts or enchantments. Type to filter, Enter or click to
/// pick. Returns the item key.
Future<String?> pickItem(BuildContext context, GameData data, {ItemSlotKind kind = ItemSlotKind.inventory}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _ItemPicker(data: data, kind: kind),
    );

class _ItemPicker extends StatefulWidget {
  const _ItemPicker({required this.data, required this.kind});
  final GameData data;
  final ItemSlotKind kind;

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  String _query = '';

  late final List<ItemData> _items = [
    for (final i in widget.data.items.values)
      if (canPickItem(i) &&
          switch (widget.kind) {
            ItemSlotKind.enchantment => isEnchantment(i),
            ItemSlotKind.neutral => isNeutralItem(i),
            ItemSlotKind.inventory => !isNeutralItem(i) && !isEnchantment(i),
          })
        i,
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
                hintText: switch (widget.kind) {
                  ItemSlotKind.neutral => 'Neutral item…',
                  ItemSlotKind.enchantment => 'Enchantment…',
                  ItemSlotKind.inventory => 'Item…',
                },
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
