import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/pro_matches.dart';
import '../search/search_index.dart';
import 'detail_view.dart';
import 'theme.dart';
import 'widgets.dart';

/// Search on the left, details on the right. On narrow screens (phones)
/// the results take the whole width and details open as a new page.
class TomeHome extends StatefulWidget {
  const TomeHome({
    super.key,
    required this.data,
    required this.index,
    this.onEscape,
    this.footer,
    this.onOpenSettings,
  });

  final GameData data;
  final SearchIndex index;

  /// Called when Esc is pressed with nothing left to clear (hides the popup).
  final VoidCallback? onEscape;
  final String? footer;

  /// Shows the gear button in the footer when set.
  final VoidCallback? onOpenSettings;

  @override
  State<TomeHome> createState() => TomeHomeState();
}

class TomeHomeState extends State<TomeHome> {
  static const _rowHeight = 56.0;
  static const _wideBreakpoint = 720.0;

  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  List<SearchEntry> _results = const [];
  int _selected = 0;

  /// Pages opened from links inside the detail pane (wide layout only).
  final List<EntryRef> _stack = [];

  @override
  void initState() {
    super.initState();
    _results = _browseList();
  }

  @override
  void didUpdateWidget(covariant TomeHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    // New patch data arrived: rerun the query but keep the same entry
    // selected and keep any detail pages that were open.
    final selectedRef = _results.isEmpty ? null : _results[_selected].ref;
    final stack = List.of(_stack);
    _results = _queryResults(_controller.text);
    final i = selectedRef == null ? -1 : _results.indexWhere((e) => e.ref == selectedRef);
    _selected = i < 0 ? 0 : i;
    _stack
      ..clear()
      ..addAll(stack);
  }

  List<SearchEntry> _queryResults(String q) {
    if (q.trim().isEmpty) return _browseList();
    final results = widget.index.search(q);
    // Tournament names from the last pro matches load.
    final leagues = ProFeed.instance.current?.leagues ?? const [];
    final tournaments = SearchIndex.searchTournaments(q, [
      for (final l in leagues) (id: l.id, name: l.name, games: l.gameCount),
    ]);
    if (tournaments.isEmpty) return [for (final r in results) r.entry];
    final all = [...results, ...tournaments]..sort((a, b) => b.score.compareTo(a.score));
    return [for (final r in all) r.entry];
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Cursor position saved when the popup hides.
  TextSelection? _savedSelection;

  /// Called just before the popup hides.
  void saveState() {
    _savedSelection = _controller.selection;
  }

  /// Called each time the popup is shown: picks up exactly where you left
  /// off (same query, results, selected entry, open detail page, and the
  /// cursor where it was).
  void resume() {
    // If Settings is open on top, leave the focus there.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final sel = _savedSelection;
      final len = _controller.text.length;
      _controller.selection = (sel != null && sel.isValid && sel.end <= len)
          ? sel
          : TextSelection.collapsed(offset: len);
      _ensureVisible();
    });
  }

  List<SearchEntry> _browseList() {
    final heroes = widget.index.entries.where((e) => e.ref.kind == EntryKind.hero).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return [SearchIndex.proMatchesEntry, ...heroes];
  }

  void _runQuery(String q) {
    setState(() {
      _results = _queryResults(q);
      _selected = 0;
      _stack.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _move(int delta) {
    if (_results.isEmpty) return;
    setState(() {
      _selected = (_selected + delta).clamp(0, _results.length - 1);
      _stack.clear();
    });
    _ensureVisible();
  }

  void _ensureVisible() {
    if (!_scroll.hasClients) return;
    final top = _selected * _rowHeight;
    final view = _scroll.position.viewportDimension;
    final offset = _scroll.offset;
    if (top < offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > offset + view) {
      _scroll.jumpTo(top + _rowHeight - view);
    }
  }

  bool get _isWide => MediaQuery.sizeOf(context).width >= _wideBreakpoint;

  EntryRef? get _current {
    if (_stack.isNotEmpty) return _stack.last;
    if (_results.isEmpty) return null;
    return _results[_selected].ref;
  }

  void _open(EntryRef ref) {
    if (_isWide) {
      setState(() => _stack.add(ref));
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _DetailPage(data: widget.data, ref: ref, onOpen: _open, onSearch: searchFor),
      ));
    }
  }

  /// Puts [query] in the search box and runs it (a mechanic tag was
  /// clicked). On a phone, goes back to the list first.
  void searchFor(String query) {
    if (!_isWide) Navigator.of(context).popUntil((r) => r.isFirst);
    _controller.value = TextEditingValue(text: query, selection: TextSelection.collapsed(offset: query.length));
    _runQuery(query);
    _focus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      _move(8);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _move(-8);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Esc, from anywhere in the page: back out of a detail page, then clear
  /// the search, then hide the popup.
  KeyEventResult _onPageKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (_stack.isNotEmpty) {
      setState(_stack.removeLast);
    } else if (_controller.text.isNotEmpty) {
      _controller.clear();
      _runQuery('');
    } else {
      widget.onEscape?.call();
    }
    _focus.requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // Sees key events from whatever has focus inside the page, not just
    // the search box. Never takes focus itself.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onPageKey,
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    final search = _buildSearchColumn(context);
    if (!_isWide) return Scaffold(body: SafeArea(child: search));

    final current = _current;
    return Scaffold(
      body: Row(children: [
        SizedBox(width: 340, child: search),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(children: [
            if (_stack.isNotEmpty)
              Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.centerLeft,
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: TomeColors.border))),
                child: TextButton.icon(
                  onPressed: () => setState(_stack.removeLast),
                  icon: const Icon(Icons.arrow_back, size: 16),
                  label: const Text('Back  (Esc)'),
                ),
              ),
            Expanded(
              child: current == null
                  ? const _EmptyState()
                  : DetailView(data: widget.data, ref: current, onOpen: _open, onSearch: searchFor),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _buildSearchColumn(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Focus(
          onKeyEvent: _onKey,
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            // Clicking elsewhere in the popup keeps the search focused, like
            // a launcher: typing always searches, and Esc always works.
            onTapOutside: (_) {},
            onChanged: _runQuery,
            onSubmitted: (_) {
              final c = _current;
              if (c != null && !_isWide) _open(c);
              _focus.requestFocus();
            },
            style: const TextStyle(fontSize: 16),
            decoration: const InputDecoration(
              hintText: 'Search heroes, items, abilities…',
              prefixIcon: Icon(Icons.search, size: 20),
              filled: true,
              fillColor: TomeColors.surfaceHigh,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(10)),
                borderSide: BorderSide.none,
              ),
              contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
          ),
        ),
      ),
      Expanded(
        child: _results.isEmpty
            ? Center(child: Text('No matches', style: t.bodySmall))
            : ListView.builder(
                controller: _scroll,
                itemExtent: _rowHeight,
                itemCount: _results.length,
                itemBuilder: (context, i) => _ResultRow(
                  entry: _results[i],
                  selected: _isWide && i == _selected && _stack.isEmpty,
                  onTap: () {
                    playVoiceFor(_results[i].ref);
                    if (_isWide) {
                      setState(() {
                        _selected = i;
                        _stack.clear();
                      });
                      _focus.requestFocus();
                    } else {
                      _open(_results[i].ref);
                    }
                  },
                ),
              ),
      ),
      if (widget.footer != null || widget.onOpenSettings != null)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 2, 4, 2),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: TomeColors.border))),
          child: Row(children: [
            Expanded(
              child: Text(widget.footer ?? '', style: t.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (widget.onOpenSettings != null)
              IconButton(
                onPressed: widget.onOpenSettings,
                tooltip: 'Settings',
                iconSize: 18,
                color: TomeColors.textMuted,
                icon: const Icon(Icons.settings_outlined),
              ),
          ]),
        ),
    ]);
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.entry, required this.selected, required this.onTap});

  final SearchEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isItem = entry.ref.kind == EntryKind.item;
    final isPro = entry.ref.kind == EntryKind.pro || entry.ref.kind == EntryKind.match;
    return Material(
      color: selected ? TomeColors.surfaceHigh : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: selected ? TomeColors.accent : Colors.transparent, width: 3)),
          ),
          child: Row(children: [
            if (isPro)
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: TomeColors.surfaceHigh, borderRadius: BorderRadius.circular(5)),
                child: const Icon(Icons.emoji_events_outlined, size: 18, color: TomeColors.gold),
              )
            else
              GameImage(entry.icon, width: isItem ? 44 : 32, height: 32, radius: 5),
            SizedBox(width: isItem ? 10 : 22),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(entry.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => Center(
        child: Text('Type to search', style: Theme.of(context).textTheme.bodySmall),
      );
}

class _DetailPage extends StatelessWidget {
  const _DetailPage({required this.data, required this.ref, required this.onOpen, this.onSearch});

  final GameData data;
  final EntryRef ref;
  final OpenRef onOpen;
  final SearchFor? onSearch;

  @override
  Widget build(BuildContext context) {
    final title = switch (ref.kind) {
      EntryKind.hero => data.heroes[ref.key]?.name,
      EntryKind.item => data.items[ref.key]?.name,
      EntryKind.ability => data.abilities[ref.key]?.name,
      EntryKind.compare => 'Compare heroes',
      EntryKind.pro => 'Pro matches',
      EntryKind.match => 'Match',
    };
    // Narrow layout: Esc goes back, like it does in the wide detail pane.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(title: Text(title ?? '')),
          body: DetailView(data: data, ref: ref, onOpen: onOpen, onSearch: onSearch),
        ),
      ),
    );
  }
}
